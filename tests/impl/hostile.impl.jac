impl Hostile.postinit {
    self.listener = None;
}

impl Hostile.start {
    self.listener = socket.create_server(("127.0.0.1", self.port));
    threading.Thread(target=self.serve, daemon=True).start();
}

impl Hostile.stop {
    try {
        self.listener.shutdown(socket.SHUT_RDWR);
    } except OSError {}
    self.listener.close();
}

impl Hostile.serve {
    try {
        (c, _where) = self.listener.accept();
        self.answer(c);
        time.sleep(1.0);
        c.close();
    } except OSError {}
}

impl Hostile.need(c: any, n: int) -> bytes {
    data = b"";
    while len(data) < n {
        more: bytes = c.recv(n - len(data));
        if len(more) == 0 {
            raise ConnectionResetError("the client left");
        }
        data += more;
    }
    return data;
}

impl Hostile.said(c: any) -> bytes {
    head = self.need(c, 5);
    size: int = struct.unpack("!I", head[1:])[0];
    return self.need(c, size - 4);
}

impl Hostile.auth(c: any, code: int, body: bytes = b"") {
    c.sendall(b"R" + struct.pack("!II", len(body) + 8, code) + body);
}

impl Hostile.ready(c: any) {
    c.sendall(b"S" + struct.pack("!I", len(SETTING) + 4) + SETTING + b"Z\x00\x00\x00\x05I");
}

impl Hostile.error(c: any, body: bytes) {
    c.sendall(b"E" + struct.pack("!I", len(body) + 4) + body);
}

impl Hostile.done(c: any, rows: bytes = b"") {
    c.sendall(b"1\x00\x00\x00\x042\x00\x00\x00\x04" + rows + COMPLETE);
}

impl Hostile.answer(c: any) {
    size: int = struct.unpack("!I", self.need(c, 4))[0];
    self.need(c, size - 4);
    if self.mode == "inject" {
        c.sendall(b"SR\x00\x00\x00\x08\x00\x00\x00\x00Z\x00\x00\x00\x05I");
        return;
    }
    if self.mode in ["tls-silent", "tls-drip"] {
        c.sendall(b"S");
        c.recv(4096);
        if self.mode == "tls-silent" {
            time.sleep(10.0);
        }
        c.sendall(b"\x16\x03\x03\x40\x00");
        for _ in range(20) {
            c.sendall(b"\x02");
            time.sleep(0.5);
        }
        return;
    }
    if self.mode == "large-login" {
        c.sendall(b"R\x00\xff\xff\xff" + b"x" * 1000);
        return;
    }
    if self.mode == "noisy" {
        self.error(
            c, b"SFATAL\x00VFATAL\x00CX\nY\x1b\x00M\x1b[2J\nfake line" + b"!" * 5000 + b"\x00\x00"
        );
        return;
    }
    if self.mode == "silent" {
        time.sleep(10.0);
    } elif self.mode == "drip" {
        for b in b"R" + struct.pack("!I", 4000) + b"x" * 40 {
            c.sendall(bytes([b]));
            time.sleep(0.5);
        }
    } elif self.mode == "not-a-server" {
        c.sendall(b"HTTP/1.1 400 Bad Request\r\n\r\n");
    } elif self.mode == "huge" {
        c.sendall(b"R\xff\xff\xff\xff");
    } elif self.mode == "md5" {
        self.auth(c, 5, b"salt");
    } elif self.mode == "cleartext" {
        self.auth(c, 3);
    } elif self.mode == "no-password" {
        self.auth(c, 0);
        self.ready(c);
    } else {
        self.scram(c);
        self.auth(c, 0);
        self.ready(c);
        if self.mode == "rollback" {
            for (tag, state) in [(b"BEGIN", b"T"), (b"INSERT 0 1", b"T"), (b"ROLLBACK", b"I")] {
                self.statement(c);
                done = struct.pack("!I", len(tag) + 5) + tag;
                c.sendall(
                    b"1\x00\x00\x00\x042\x00\x00\x00\x04C" + done + b"\x00Z\x00\x00\x00\x05" + state
                );
            }
            time.sleep(1.0);
        }
        if self.mode in ["extra", "early", "twice", "more"] {
            self.said(c);
            c.recv(4096);
            if self.mode == "early" {
                c.sendall(b"Z\x00\x00\x00\x05I");
            } elif self.mode == "twice" {
                self.done(c, COMPLETE[:-6]);
            } elif self.mode == "more" {
                c.sendall(b"1\x00\x00\x00\x042\x00\x00\x00\x04" + COMPLETE + b"1\x00\x00\x00\x04");
            } else {
                self.done(c);
                c.sendall(COMPLETE);
            }
            time.sleep(1.0);
        }
    }
}

impl Hostile.statement(c: any) {
    kind = b"";
    while kind != b"S" {
        head = self.need(c, 5);
        size: int = struct.unpack("!I", head[1:])[0];
        self.need(c, size - 4);
        kind = head[:1];
    }
}

impl Hostile.scram(c: any) {
    self.auth(c, 10, b"SCRAM-SHA-256\x00\x00");
    bare = self.said(c).split(b"\x00", 1)[1][4:].decode("ascii")[3:];
    nonce = bare.split("r=")[1];
    salt = secrets.token_bytes(16);
    rounds = {"rounds": 500000000, "few-rounds": 1}.get(self.mode, 4096);
    theirs = "other" if self.mode == "nonce" else nonce + "more";
    first = f"r={theirs},s={base64.b64encode(salt).decode('ascii')},i={rounds}";
    self.auth(c, 11, first.encode("ascii"));
    last = self.said(c).decode("ascii").split(",p=")[0];
    if self.mode != "no-final" {
        salted = hashlib.pbkdf2_hmac("sha256", self.password.encode("ascii"), salt, rounds);
        key = hmac.digest(salted, b"Server Key", "sha256");
        right = hmac.digest(key, f"{bare},{first},{last}".encode("ascii"), "sha256");
        wrong = bytes([right[0] ^ 1]) + right[1:];
        self.auth(c, 12, b"v=" + base64.b64encode(wrong if self.mode == "signature" else right));
    }
}
