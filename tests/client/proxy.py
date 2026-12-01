"""Forwards one connection to a real server, unchanged, and cuts it at COMMIT. Without TLS, so that it can see COMMIT.

usage: proxy.py <port> <server port> <before | part | reply>
before: no byte of COMMIT is forwarded.  part: only its first 7 bytes are.
reply: all of it is, and the connection is cut after the server has had time to commit, without its answer.
"""
import socket, sys, threading, time

port, server_port, mode = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
listener = socket.create_server(("127.0.0.1", port))
print("ready", flush=True)
client, _ = listener.accept()
server = socket.create_connection(("127.0.0.1", server_port))
cutting = threading.Event()


def back():
    try:
        while True:
            data = server.recv(65536)
            if not data or cutting.is_set():
                break
            client.sendall(data)
    except OSError:
        pass


threading.Thread(target=back, daemon=True).start()
while True:
    data = client.recv(65536)
    if not data:
        break
    at = data.find(b"\0commit\0")
    if at < 0:
        server.sendall(data)
        continue
    start = at - 5
    cutting.set()
    server.sendall({"before": data[:start], "part": data[:start + 7], "reply": data}[mode])
    time.sleep(0.5)
    for s in (client, server):
        try:
            s.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass
    break
