/*
 * guest-bridge: the guest's side of the bridge to the Android app's Termux:API, Termux:GUI and
 * Termux:X11 (GuestBridge.java in the app). One program, several names:
 *
 *   am broadcast ...     what termux-api and Termux:GUI clients run to wake their plugin
 *   termux-x11 [:N]      starts the X server in the app and serves /tmp/.X11-unix/XN
 *
 * The plugins talk over Unix sockets, which do not cross gvx's sandbox. The app listens on its
 * loopback; the guest reaches that as $GUEST_BRIDGE_HOST:$GUEST_BRIDGE_PORT and proves itself
 * with $GUEST_BRIDGE_TOKEN. See GuestBridge.java for the wire protocol.
 */
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <libgen.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <pthread.h>
#include <signal.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

static const char *env_or_die(const char *name)
{
    const char *value = getenv(name);
    if (!value || !*value) {
        fprintf(stderr, "%s is not set: this program only works in the app's guest\n", name);
        exit(1);
    }
    return value;
}

static int write_all(int fd, const void *buffer, size_t length)
{
    const char *p = buffer;
    while (length > 0) {
        ssize_t n = write(fd, p, length);
        if (n < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        p += n;
        length -= (size_t)n;
    }
    return 0;
}

/* Reads one line (without the newline) a byte at a time, so that nothing past it is consumed. */
static int read_line(int fd, char *line, size_t size)
{
    size_t length = 0;
    for (;;) {
        char c;
        ssize_t n = read(fd, &c, 1);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) return -1;
        if (c == '\n') break;
        if (length + 1 < size) line[length++] = c;
    }
    line[length] = 0;
    return 0;
}

/* Connects to the app and sends the first line of a request: "BRIDGE1 <token> <verb> <rest>". */
static int bridge_connect(const char *verb, const char *rest)
{
    const char *host = env_or_die("GUEST_BRIDGE_HOST");
    int port = atoi(env_or_die("GUEST_BRIDGE_PORT"));
    const char *token = env_or_die("GUEST_BRIDGE_TOKEN");

    struct sockaddr_in address = { .sin_family = AF_INET, .sin_port = htons((uint16_t)port) };
    if (inet_pton(AF_INET, host, &address.sin_addr) != 1) {
        fprintf(stderr, "bad GUEST_BRIDGE_HOST %s\n", host);
        return -1;
    }
    int fd = socket(AF_INET, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd < 0) return -1;
    if (connect(fd, (struct sockaddr *)&address, sizeof address) < 0) {
        perror("connecting to the app");
        close(fd);
        return -1;
    }
    int one = 1;
    setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);

    char header[512];
    int n = snprintf(header, sizeof header, "BRIDGE1 %s %s%s%s\n", token, verb, rest && *rest ? " " : "",
                     rest ? rest : "");
    if (n < 0 || (size_t)n >= sizeof header || write_all(fd, header, (size_t)n) < 0) {
        close(fd);
        return -1;
    }
    return fd;
}

/* ---------------------------------------------------------------- splicing */

struct pump {
    int from, to;
};

static void *pump_thread(void *argument)
{
    struct pump *p = argument;
    char buffer[1 << 16];
    for (;;) {
        ssize_t n = read(p->from, buffer, sizeof buffer);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) break;
        if (write_all(p->to, buffer, (size_t)n) < 0) break;
    }
    /* End of this direction: tell the other side, keep the reverse direction open. */
    shutdown(p->to, SHUT_WR);
    shutdown(p->from, SHUT_RD);
    return NULL;
}

/* Copies both ways until both directions ended; closes both descriptors. */
static void splice_fds(int a, int b)
{
    struct pump forward = { a, b }, backward = { b, a };
    pthread_t thread;
    if (pthread_create(&thread, NULL, pump_thread, &backward) != 0) {
        close(a);
        close(b);
        return;
    }
    pump_thread(&forward);
    pthread_join(thread, NULL);
    close(a);
    close(b);
}

struct splice_pair {
    int a, b;
};

static void *splice_thread(void *argument)
{
    struct splice_pair *pair = argument;
    splice_fds(pair->a, pair->b);
    free(pair);
    return NULL;
}

static void splice_detached(int a, int b)
{
    struct splice_pair *pair = malloc(sizeof *pair);
    pthread_t thread;
    if (!pair) {
        close(a);
        close(b);
        return;
    }
    pair->a = a;
    pair->b = b;
    if (pthread_create(&thread, NULL, splice_thread, pair) != 0) {
        free(pair);
        close(a);
        close(b);
        return;
    }
    pthread_detach(thread);
}

/* Becomes a daemon: the caller (termux-api's helper process) must be able to exit. */
static int daemonize(void)
{
    pid_t pid = fork();
    if (pid < 0) return -1;
    if (pid > 0) return 1; /* the parent */
    setsid();
    int null = open("/dev/null", O_RDWR);
    if (null >= 0) {
        dup2(null, 0);
        dup2(null, 1);
        dup2(null, 2);
        if (null > 2) close(null);
    }
    signal(SIGPIPE, SIG_IGN);
    return 0;
}

static int unix_connect(const char *name, int abstract_namespace)
{
    struct sockaddr_un address = { .sun_family = AF_UNIX };
    size_t length = strlen(name);
    if (length + 2 > sizeof address.sun_path) return -1;
    int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd < 0) return -1;
    socklen_t size;
    if (abstract_namespace) {
        memcpy(address.sun_path + 1, name, length);
        size = (socklen_t)(offsetof(struct sockaddr_un, sun_path) + 1 + length);
    } else {
        memcpy(address.sun_path, name, length);
        size = (socklen_t)(offsetof(struct sockaddr_un, sun_path) + length + 1);
    }
    if (connect(fd, (struct sockaddr *)&address, size) < 0) {
        close(fd);
        return -1;
    }
    return fd;
}

/* ---------------------------------------------------------------- am broadcast */

/* Sends "am broadcast ..." to the app; for every socket the app took over (a socket extra whose
 * name the guest program listens on), connects that socket to the app's replacement. */
static int run_am(int argc, char **argv)
{
    char rest[32];
    snprintf(rest, sizeof rest, "%d", argc);
    int control = bridge_connect("AM", rest);
    if (control < 0) return 1;

    /* Arguments (argv[0] is "broadcast") are sent as "<length>\n<bytes>". */
    char length[32];
    for (int i = 0; i < argc; i++) {
        int n = snprintf(length, sizeof length, "%zu\n", strlen(argv[i]));
        if (write_all(control, length, (size_t)n) < 0 || write_all(control, argv[i], strlen(argv[i])) < 0) {
            fprintf(stderr, "am: connection to the app lost\n");
            return 1;
        }
    }

    char line[512];
    if (read_line(control, line, sizeof line) < 0) {
        fprintf(stderr, "am: no answer from the app\n");
        return 1;
    }
    if (strcmp(line, "OK") != 0) {
        fprintf(stderr, "am: %s\n", line);
        return 1;
    }

    /* "CHAN <extra> <id>" lines up to END. */
    struct {
        int guest;
        char id[64];
    } channels[8];
    int count = 0;
    for (;;) {
        if (read_line(control, line, sizeof line) < 0) {
            fprintf(stderr, "am: truncated answer from the app\n");
            return 1;
        }
        if (strcmp(line, "END") == 0) break;
        char extra[64], id[64];
        if (sscanf(line, "CHAN %63s %63s", extra, id) != 2 || count >= 8) continue;
        /* The extra's value is the abstract socket name the program listens on. */
        const char *name = NULL;
        for (int i = 1; i + 2 < argc; i++)
            if ((!strcmp(argv[i], "--es") || !strcmp(argv[i], "-e")) && !strcmp(argv[i + 1], extra)) name = argv[i + 2];
        if (!name) continue;
        int guest = unix_connect(name, 1);
        if (guest < 0) {
            fprintf(stderr, "am: cannot reach the program's socket %s: %s\n", extra, strerror(errno));
            return 1;
        }
        channels[count].guest = guest;
        snprintf(channels[count].id, sizeof channels[count].id, "%s", id);
        count++;
    }
    close(control);

    /* The program is done with `am` once the broadcast went out; the data keeps flowing in a
     * background process. */
    int role = daemonize();
    if (role != 0) return role < 0 ? 1 : 0;

    for (int i = 0; i < count; i++) {
        int host = bridge_connect("CHAN", channels[i].id);
        if (host < 0) {
            close(channels[i].guest);
            continue;
        }
        splice_detached(channels[i].guest, host);
    }
    /* The splices are detached threads; wait until they are all done. */
    pthread_exit(NULL);
}

/* ---------------------------------------------------------------- termux-x11 */

static void *x11_client_thread(void *argument)
{
    struct { int client; int display; } *job = argument;
    char rest[32];
    snprintf(rest, sizeof rest, "%d", job->display);
    int host = bridge_connect("X11", rest);
    char line[256];
    if (host < 0 || read_line(host, line, sizeof line) < 0 || strcmp(line, "OK") != 0) {
        if (host >= 0) close(host);
        close(job->client);
    } else {
        splice_fds(job->client, host);
    }
    free(job);
    return NULL;
}

static int listen_on(const char *name, int abstract_namespace)
{
    struct sockaddr_un address = { .sun_family = AF_UNIX };
    size_t length = strlen(name);
    if (length + 2 > sizeof address.sun_path) return -1;
    int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd < 0) return -1;
    socklen_t size;
    if (abstract_namespace) {
        memcpy(address.sun_path + 1, name, length);
        size = (socklen_t)(offsetof(struct sockaddr_un, sun_path) + 1 + length);
    } else {
        memcpy(address.sun_path, name, length);
        size = (socklen_t)(offsetof(struct sockaddr_un, sun_path) + length + 1);
        unlink(name);
    }
    if (bind(fd, (struct sockaddr *)&address, size) < 0 || listen(fd, 64) < 0) {
        close(fd);
        return -1;
    }
    return fd;
}

struct x11_listener {
    int fd, display;
};

static void *x11_accept_thread(void *argument)
{
    struct x11_listener *listener = argument;
    for (;;) {
        int client = accept4(listener->fd, NULL, NULL, SOCK_CLOEXEC);
        if (client < 0) {
            if (errno == EINTR) continue;
            break;
        }
        struct { int client; int display; } *job = malloc(sizeof *job);
        pthread_t thread;
        if (!job) {
            close(client);
            continue;
        }
        job->client = client;
        job->display = listener->display;
        if (pthread_create(&thread, NULL, x11_client_thread, job) != 0) {
            close(client);
            free(job);
            continue;
        }
        pthread_detach(thread);
    }
    return NULL;
}

static int run_x11(int argc, char **argv)
{
    int display = 0;
    for (int i = 1; i < argc; i++) {
        if (argv[i][0] == ':') display = atoi(argv[i] + 1);
        else {
            fprintf(stderr, "usage: termux-x11 [:display]\n");
            return 2;
        }
    }

    char socket_path[128];
    snprintf(socket_path, sizeof socket_path, "/tmp/.X11-unix/X%d", display);

    /* Already served by an earlier run? */
    int probe = unix_connect(socket_path, 0);
    if (probe >= 0) {
        close(probe);
        fprintf(stderr, "termux-x11: :%d is already running\n", display);
        return 0;
    }

    char rest[32];
    snprintf(rest, sizeof rest, "%d", display);
    int control = bridge_connect("X11START", rest);
    char line[512];
    if (control < 0 || read_line(control, line, sizeof line) < 0) {
        fprintf(stderr, "termux-x11: no answer from the app\n");
        return 1;
    }
    close(control);
    if (strcmp(line, "OK") != 0) {
        fprintf(stderr, "termux-x11: %s\n", line);
        return 1;
    }

    mkdir("/tmp/.X11-unix", 01777);
    chmod("/tmp/.X11-unix", 01777);
    /* Clients try the abstract name first, then the file. */
    char abstract_name[160];
    snprintf(abstract_name, sizeof abstract_name, "%s", socket_path);
    struct x11_listener file = { listen_on(socket_path, 0), display };
    struct x11_listener abstract_listener = { listen_on(abstract_name, 1), display };
    if (file.fd < 0 && abstract_listener.fd < 0) {
        perror("termux-x11: cannot listen");
        return 1;
    }
    chmod(socket_path, 0777);

    int role = daemonize();
    if (role != 0) return role < 0 ? 1 : 0;

    pthread_t thread;
    if (abstract_listener.fd >= 0) pthread_create(&thread, NULL, x11_accept_thread, &abstract_listener);
    if (file.fd >= 0) x11_accept_thread(&file);
    pthread_exit(NULL);
}

int main(int argc, char **argv)
{
    char *self = strdup(argv[0]);
    const char *name = basename(self);
    if (!strcmp(name, "am")) {
        if (argc < 2 || strcmp(argv[1], "broadcast") != 0) {
            fprintf(stderr, "am: only \"am broadcast\" is supported in the guest\n");
            return 1;
        }
        return run_am(argc - 1, argv + 1);
    }
    if (!strcmp(name, "termux-x11")) return run_x11(argc, argv);
    fprintf(stderr, "guest-bridge: run it as am or termux-x11\n");
    return 2;
}
