"""Forwards connections to a real server, unchanged, and breaks the first save that passes. Without TLS, to see it.

usage: proxy.py <port> <server port> <mode> [seconds]
begun: cut as the save's first statement arrives, before any of it is forwarded.
hold:  forward that batch but for its last Sync, drop the client, and keep the server's side open and silent.
before, part, reply: none of COMMIT, its first 7 bytes, or all of it is forwarded, and then the connection is cut.
With seconds, every new connection is closed at once for that long after the cut.
"""
import socket, sys, threading, time

port, server_port, mode = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
dark = float(sys.argv[4]) if len(sys.argv) > 4 else 0.0
lock = threading.Lock()
broken = []
kept = []


def end(*ends):
    for s in ends:
        try:
            s.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass


def back(server, client, cut):
    try:
        while True:
            data = server.recv(65536)
            if data and cut.is_set():
                print("dropped" if b"COMMIT\0" in data else "dropped another answer", flush=True)
            if not data or cut.is_set():
                break
            client.sendall(data)
    except OSError:
        pass
    end(client)


def serve(client):
    server = socket.create_connection(("127.0.0.1", server_port))
    cut = threading.Event()
    threading.Thread(target=back, args=(server, client, cut), daemon=True).start()
    try:
        while True:
            data = client.recv(1 << 20)
            if not data:
                break
            mark = b"set mark = mark + 1" if mode in ("begun", "hold") else b"\0commit\0"
            at = data.find(mark)
            with lock:
                mine = at >= 0 and not broken
                if mine:
                    broken.append(time.monotonic())
            if not mine:
                server.sendall(data)
                continue
            cut.set()
            if mode == "hold":
                assert data.endswith(b"S\0\0\0\x04")
                server.sendall(data[:-5])
                kept.append(server)
                print("held", flush=True)
                end(client)
                return
            start = at - 5
            server.sendall({"begun": b"", "before": b"", "part": data[start:start + 7], "reply": data}[mode])
            print("cut", flush=True)
            time.sleep(0.4)
            end(client, server)
            return
    except OSError:
        pass
    end(client, server)


listener = socket.create_server(("127.0.0.1", port))
print("ready", flush=True)
while True:
    c, _ = listener.accept()
    if broken and time.monotonic() - broken[0] < dark:
        c.close()
        continue
    threading.Thread(target=serve, args=(c,), daemon=True).start()
