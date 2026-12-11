impl look_up(host: str, port: int, until: float) -> list[any] {
    found: list[any] = [];
    why: list[str] = [];
    def ask {
        try {
            for one in socket.getaddrinfo(host, port, 0, socket.SOCK_STREAM) {
                found.append(one);
            }
        } except OSError {
            why.append("the server's host name was not found");
        } except ValueError {
            why.append("the server's host name is not one that can be looked up");
        }
    }
    asking = threading.Thread(target=ask, daemon=True);
    asking.start();
    asking.join(max(0.0, until - time.monotonic()));
    if asking.is_alive() {
        raise Lost(why="looking up the server's host name took too long");
    }
    if len(found) == 0 {
        raise Lost(why=why[0] if len(why) > 0 else "the server's host name was not found");
    }
    return found;
}

impl keep_alive(s: any) {
    try {
        s.setsockopt(socket.SOL_SOCKET, socket.SO_KEEPALIVE, 1);
        comptime if target().os == "linux" {
            s.setsockopt(socket.IPPROTO_TCP, socket.TCP_KEEPIDLE, 30);
            s.setsockopt(socket.IPPROTO_TCP, socket.TCP_KEEPINTVL, 10);
            s.setsockopt(socket.IPPROTO_TCP, socket.TCP_KEEPCNT, 3);
        }
    } except OSError {}
}

impl failed(body: bytes) -> SqlError {
    got = fields(body);
    code = got.get("C", "");
    known = len(code) == 5 and all([c in "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ" for c in code]);
    return SqlError(
        code=code if known else "no code", said=readable(got.get("M", "the server gave no message"))
    );
}

impl Connection.postinit {
    self.sock = None;
    self.incoming = Incoming();
    self.encoding = "";
    self.certificate = b"";
    self.state = "";
    self.commit_sent = False;
    self.patience = 0.0;
    self.used_at = time.monotonic();
}

impl Connection.close {
    s = self.sock;
    self.sock = None;
    self.state = "";
    if s is not None {
        try {
            s.close();
        } except OSError {}
    }
}

impl Connection.allow(until: float) {
    left = min(max(self.silence, self.patience), until - time.monotonic());
    if left <= 0.0 or self.sock is None {
        raise TimeoutError("timed out");
    }
    self.sock.settimeout(left);
}

impl Connection.reach(until: float) {
    last = "the server could not be reached";
    found = look_up(self.address.host, self.address.port, until);
    for (i, (family, kind, proto, _name, where)) in enumerate(found) {
        left = (until - time.monotonic()) / float(len(found) - i);
        if left <= 0.0 {
            raise Lost(why="connecting to the server took too long");
        }
        s = socket.socket(family, kind, proto);
        try {
            s.settimeout(left);
            s.connect(where);
            s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1);
            keep_alive(s);
            self.sock = s;
            return;
        } except TimeoutError {
            s.close();
            last = "connecting to the server took too long";
        } except OSError {
            s.close();
        }
    }
    raise Lost(why=last);
}

impl Connection.encrypt(until: float) {
    ctx: any = None;
    try {
        ctx = ssl.create_default_context(cafile=self.ca_file)
            if self.ca_file != ""
            else ssl.create_default_context();
    } except OSError {
        raise Refused(why="the CA file could not be read");
    }
    self.allow(until);
    self.sock.sendall(ssl_request());
    self.allow(until);
    reply: bytes = self.sock.recv(1);
    if reply == b"" {
        raise Lost(why="the server closed the connection");
    }
    if reply != b"S" {
        raise Refused(why="the server does not offer TLS");
    }
    self.allow(until);
    try {
        self.sock = ctx.wrap_socket(self.sock, server_hostname=self.address.host);
    } except ssl.SSLCertVerificationError as e {
        raise Refused(why=f"the server's certificate was refused: {e.verify_message}");
    }
    der: any = self.sock.getpeercert(True);
    self.certificate = der if der is not None else b"";
}

impl Connection.send(data: bytes, until: float) {
    at = 0;
    while at < len(data) {
        self.allow(until);
        self.sock.sendall(data[at:at + CHUNK]);
        at += CHUNK;
    }
}

impl Connection.next(until: float) -> tuple[str, bytes] {
    forever {
        got = self.incoming.take();
        if got is not None {
            return got;
        }
        wanted = self.incoming.wanted();
        parts: list[bytes] = [];
        while wanted > 0 {
            self.allow(until);
            more: bytes = self.sock.recv(CHUNK);
            if len(more) == 0 {
                raise Lost(why="the server closed the connection");
            }
            parts.append(more);
            wanted -= len(more);
        }
        self.incoming.add(b"".join(parts));
    }
}

impl Connection.mechanism(offered: list[bytes], scram: Scram) -> str {
    plus = PLUS.encode("ascii") in offered;
    bound = end_point_hash(self.certificate) if self.address.encrypted else None;
    if plus and bound is not None and self.address.binding != "disable" {
        scram.header = "p=tls-server-end-point,,";
        scram.binding = bound;
        return PLUS;
    }
    if self.address.binding == "require" {
        raise Refused(
            why="the address asks for channel binding, and the server or its certificate does not "
                "offer it",
        );
    }
    if MECHANISM.encode("ascii") not in offered {
        raise Refused(why="the server does not offer SCRAM-SHA-256");
    }
    scram.header = "y,,"
        if self.address.encrypted and bound is not None and self.address.binding != "disable"
        else "n,,";
    return MECHANISM;
}

impl Connection.login(until: float) {
    self.send(startup(self.address.user, self.address.database), until);
    scram = Scram(
        password=self.address.password,
        nonce=base64.b64encode(secrets.token_bytes(18)).decode("ascii"),
    );
    step = 10;
    forever {
        (kind, body) = self.next(until);
        if kind == "E" {
            e = failed(body);
            if e.code[:2] in ["08", "53", "57"] {
                raise Lost(why=f"the server refused the connection: {e.said}", code=e.code);
            }
            raise Refused(why=f"the server refused the login: {e}");
        } elif kind == "R" {
            asked: int = struct.unpack("!I", body[:4])[0] if len(body) >= 4 else -1;
            if asked in [2, 3, 5, 7, 9] or (asked == 0 and step == 10) {
                raise Refused(why="the server does not ask for a SCRAM-SHA-256 password");
            }
            if asked != step {
                raise Refused(why="the server's login steps are out of order");
            }
            if asked == 10 {
                offered = body[4:].split(b"\x00");
                chosen = self.mechanism(offered, scram);
                first = scram.first();
                self.send(
                    message(b"p", cstring(chosen) + struct.pack("!I", len(first)) + first), until
                );
                step = 11;
            } elif asked == 11 {
                self.send(message(b"p", scram.answer(body[4:])), until);
                step = 12;
            } elif asked == 12 {
                scram.check(body[4:]);
                step = 0;
            } else {
                step = -2;
            }
        } elif kind == "Z" {
            if not scram.checked or step != -2 or body != b"I" {
                raise Refused(why="the server ended the login early");
            }
            if self.encoding != "UTF8" {
                raise Refused(why="the server does not use UTF8 with this connection");
            }
            self.incoming.login = False;
            self.state = "I";
            return;
        } elif not self.noted(kind, body) and kind not in ["K", "v"] {
            raise Lost(why="the server sent a message that does not belong in a login");
        }
    }
}

impl Connection.open(until: float) {
    self.close();
    self.incoming = Incoming();
    self.encoding = "";
    self.certificate = b"";
    self.commit_sent = False;
    self.patience = 0.0;
    self.used_at = time.monotonic();
    done = False;
    try {
        self.reach(until);
        if self.address.encrypted {
            self.encrypt(until);
        }
        self.login(until);
        done = True;
    } except TimeoutError {
        raise Lost(why="connecting to the server took too long");
    } except OSError {
        raise Lost(why="the connection to the server failed");
    } finally {
        if not done {
            self.close();
        }
    }
}

impl Connection.noted(kind: str, body: bytes) -> bool {
    if kind == "S" {
        (name, value) = status(body);
        if name == "client_encoding" {
            self.encoding = value;
        }
    }
    return kind in ["S", "N", "A"];
}

impl Connection.caught_up {
    got = self.incoming.take();
    while got is not None {
        if not self.noted(got[0], got[1]) {
            raise Lost(why="the server sent more than was asked");
        }
        got = self.incoming.take();
    }
}

impl Connection.replies(until: float) -> Result {
    out = Result();
    ended = False;
    begun = "";
    forever {
        (kind, body) = self.next(until);
        if kind in ["D", "C"] and (ended or begun != "12") {
            raise Lost(why="the server sent an answer that is not this statement's");
        }
        if kind == "D" {
            out.rows.append(row(body));
        } elif kind == "C" {
            ended = True;
            out.tag = readable(body[:-1].decode("ascii", "replace"));
        } elif kind == "E" {
            e = failed(body);
            got = fields(body);
            if got.get("V", got.get("S", "")) in ["FATAL", "PANIC"] {
                raise Lost(why=f"the server ended the connection: {e.said}", code=e.code);
            }
            ended = True;
            out.error = e;
        } elif kind == "Z" {
            if not ended or body not in [b"I", b"T", b"E"] {
                raise Lost(why="the server sent a state where none can be");
            }
            self.state = body.decode("ascii");
            return out;
        } elif kind in ["1", "2"] {
            begun += kind;
        } elif not self.noted(kind, body) {
            raise Lost(why="the server sent a message that does not belong in a reply");
        }
    }
}

impl Connection.run(
    statements: list[Statement], until: float, patience: float = 0.0
) -> list[Result] {
    self.patience = patience;
    encoded = [encode(s) for s in statements];
    if self.sock is None {
        raise Lost(why="there is no connection");
    }
    done = False;
    try {
        self.caught_up();
        out: list[Result] = [];
        at = 0;
        while at < len(encoded) {
            take = len(encoded) - at;
            if self.address.pooled and self.state not in ["T", "E"] {
                take = 1;
            }
            self.send(b"".join(encoded[at:at + take]), until);
            out.extend([self.replies(until) for _ in range(take)]);
            at += take;
        }
        self.caught_up();
        if self.encoding != "UTF8" {
            raise Lost(why="the server no longer uses UTF8 with this connection");
        }
        self.used_at = time.monotonic();
        done = True;
        return out;
    } except TimeoutError {
        raise Lost(why="the server took too long to answer");
    } except OSError {
        raise Lost(why="the connection to the server failed");
    } finally {
        if not done {
            self.close();
        }
    }
}

impl Connection.commit(until: float) {
    if self.sock is None {
        raise Lost(why="there is no connection");
    }
    if self.state != "T" {
        raise SqlError(code="25P01", said="there is no open transaction to commit");
    }
    self.commit_sent = True;
    got = self.run([Statement(sql="commit")], until)[0];
    self.commit_sent = False;
    e = got.error;
    if e is not None {
        raise e;
    }
    if got.tag != "COMMIT" {
        raise SqlError(code="40000", said=f"the server answered {got.tag} to COMMIT");
    }
}
