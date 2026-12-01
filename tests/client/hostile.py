"""A server that misbehaves on purpose during the login, without TLS, for one connection.

usage: hostile.py <port> <mode> <password>
modes: good, signature, nonce, rounds, no-final, md5, cleartext, no-password, huge, silent, drip, not-a-server
"""
import base64, hashlib, hmac, os, socket, struct, sys, time

port, mode, password = int(sys.argv[1]), sys.argv[2], sys.argv[3]
listener = socket.create_server(("127.0.0.1", port))
print("ready", flush=True)
c, _ = listener.accept()


def need(n):
    data = b""
    while len(data) < n:
        more = c.recv(n - len(data))
        if not more:
            sys.exit(0)
        data += more
    return data


def said():
    head = need(5)
    return need(struct.unpack("!I", head[1:])[0] - 4)


def auth(code, body=b""):
    c.sendall(b"R" + struct.pack("!II", len(body) + 8, code) + body)


SETTING = b"client_encoding\0UTF8\0"
READY = b"S" + struct.pack("!I", len(SETTING) + 4) + SETTING + b"Z\0\0\0\x05I"
try:
    need(struct.unpack("!I", need(4))[0] - 4)
    if mode == "silent":
        time.sleep(10)
    elif mode == "drip":
        for b in b"R" + struct.pack("!I", 4000) + b"x" * 40:
            c.sendall(bytes([b]))
            time.sleep(0.5)
    elif mode == "not-a-server":
        c.sendall(b"HTTP/1.1 400 Bad Request\r\n\r\n")
    elif mode == "huge":
        c.sendall(b"R\xff\xff\xff\xff")
    elif mode == "md5":
        auth(5, b"salt")
    elif mode == "cleartext":
        auth(3)
    elif mode == "no-password":
        auth(0)
        c.sendall(READY)
    else:
        auth(10, b"SCRAM-SHA-256\0\0")
        first = said().split(b"\0", 1)[1][4:].decode()
        bare = first[3:]
        nonce = bare.split("r=")[1]
        salt, rounds = os.urandom(16), 500000000 if mode == "rounds" else 4096
        answer = "r=%s,s=%s,i=%d" % (
            "other" if mode == "nonce" else nonce + "more", base64.b64encode(salt).decode(), rounds)
        auth(11, answer.encode())
        final = said().decode().split(",p=")[0]
        if mode != "no-final":
            salted = hashlib.pbkdf2_hmac("sha256", password.encode(), salt, rounds)
            key = hmac.digest(salted, b"Server Key", "sha256")
            right = hmac.digest(key, f"{bare},{answer},{final}".encode(), "sha256")
            wrong = bytes([right[0] ^ 1]) + right[1:]
            auth(12, b"v=" + base64.b64encode(right if mode == "good" else wrong))
        auth(0)
        c.sendall(READY)
    time.sleep(1)
except OSError:
    pass
