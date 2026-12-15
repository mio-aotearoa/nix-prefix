"""Runs guest-bridge and the real termux-api client against a fake app.

usage: test.py <guest-bridge bin dir> <termux-api libexec dir>

The fake app speaks the protocol of GuestBridge.java: it answers `am` with two
channels and splices them to the test, which plays the plugin.
"""
import os
import socket
import subprocess
import sys
import threading
import time

BIN, LIBEXEC = sys.argv[1], sys.argv[2]
TOKEN = "secret"

server = socket.socket()
server.bind(("127.0.0.1", 0))
server.listen(16)
port = server.getsockname()[1]
am_requests = []
channels = {}
x11_started = threading.Event()
x11_client_said = []


def read_line(conn):
    data = b""
    while True:
        byte = conn.recv(1)
        if not byte or byte == b"\n":
            return data.decode()
        data += byte


def read_exactly(conn, count):
    data = b""
    while len(data) < count:
        chunk = conn.recv(count - len(data))
        assert chunk, "short read"
        data += chunk
    return data


def handle(conn):
    header = read_line(conn).split()
    assert header[0] == "BRIDGE1" and header[1] == TOKEN, header
    verb = header[2]
    if verb == "AM":
        args = []
        for _ in range(int(header[3])):
            args.append(read_exactly(conn, int(read_line(conn))).decode())
        am_requests.append(args)
        conn.sendall(b"OK\nCHAN socket_input aaaa\nCHAN socket_output bbbb\nEND\n")
        conn.close()
    elif verb == "CHAN":
        channels[header[3]] = conn
    elif verb == "X11START":
        x11_started.set()
        conn.sendall(b"OK\n")
        conn.close()
    elif verb == "X11":
        conn.sendall(b"OK\nxserver-hello")
        x11_client_said.append(conn.recv(100))
        conn.close()
    else:
        raise AssertionError(verb)


def serve():
    while True:
        conn, _ = server.accept()
        threading.Thread(target=handle, args=(conn,), daemon=True).start()


threading.Thread(target=serve, daemon=True).start()
env = dict(
    os.environ,
    GUEST_BRIDGE_HOST="127.0.0.1",
    GUEST_BRIDGE_PORT=str(port),
    GUEST_BRIDGE_TOKEN=TOKEN,
)


def wait_for(condition, what):
    for _ in range(100):
        if condition():
            return
        time.sleep(0.1)
    raise AssertionError("timed out waiting for " + what)


# 1. `am broadcast` as termux-api runs it, with sockets the program listens on.
def listen(name):
    s = socket.socket(socket.AF_UNIX)
    s.bind("\0" + name)
    s.listen(1)
    return s


input_socket, output_socket = listen("test-in"), listen("test-out")
done = subprocess.run(
    [BIN + "/am", "broadcast", "--user", "0", "-n", "com.termux.api/.TermuxApiReceiver",
     "--es", "socket_input", "test-out", "--es", "socket_output", "test-in",
     "--es", "api_method", "BatteryStatus"],
    env=env, timeout=10)
assert done.returncode == 0
assert am_requests[0][:1] == ["broadcast"] and "BatteryStatus" in am_requests[0], am_requests
wait_for(lambda: len(channels) == 2, "both channels")
from_app, _ = output_socket.accept()  # the program's end of socket_input
to_app, _ = input_socket.accept()
channels["aaaa"].sendall(b"to-program")
assert from_app.recv(100) == b"to-program"
to_app.sendall(b"to-app")
assert channels["bbbb"].recv(100) == b"to-app"
from_app.shutdown(socket.SHUT_WR)
assert channels["aaaa"].recv(10) == b"", "end of stream is passed on"
channels.clear()

# 2. The real termux-api client, which finds `am` through its prefix.
client = subprocess.Popen([LIBEXEC + "/termux-api", "BatteryStatus"], env=env, stdout=subprocess.PIPE)
wait_for(lambda: len(channels) == 2 and len(am_requests) == 2, "termux-api's channels")
assert "api_method" in am_requests[1] and "BatteryStatus" in am_requests[1], am_requests[1]
channels["bbbb"].sendall(b'{"percentage": 55}\n')
channels["bbbb"].shutdown(socket.SHUT_WR)
channels["aaaa"].shutdown(socket.SHUT_WR)
out, _ = client.communicate(timeout=10)
assert out == b'{"percentage": 55}\n', out

# 3. termux-x11 starts the server and serves the display socket.
subprocess.run([BIN + "/termux-x11", ":7"], env=env, timeout=10, check=True)
assert x11_started.wait(5)
x = socket.socket(socket.AF_UNIX)
x.connect("\0/tmp/.X11-unix/X7")
assert x.recv(100) == b"xserver-hello"
x.sendall(b"client-hello")
wait_for(lambda: x11_client_said, "the X client's bytes")
assert x11_client_said[0] == b"client-hello"
print("guest-bridge: ok")
