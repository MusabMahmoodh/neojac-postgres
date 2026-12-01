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

impl failed(body: bytes) -> SqlError {
    got = fields(body);
    return SqlError(code=got.get("C", ""), said=got.get("M", "the server gave no message"));
}

impl Connection.postinit {
    self.sock = None;
    self.incoming = Incoming();
    self.settings = {};
    self.state = "";
    self.commit_sent = False;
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
    left = min(self.silence, until - time.monotonic());
    if left <= 0.0 or self.sock is None {
        raise TimeoutError("timed out");
    }
    self.sock.settimeout(left);
}

impl Connection.reach(until: float) {
    last = "the server could not be reached";
    for (family, kind, proto, _name, where) in look_up(
        self.address.host, self.address.port, until
    ) {
        left = until - time.monotonic();
        if left <= 0.0 {
            raise Lost(why="connecting to the server took too long");
        }
        s = socket.socket(family, kind, proto);
        try {
            s.settimeout(left);
            s.connect(where);
            s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1);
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
                if MECHANISM.encode("ascii") not in body[4:].split(b"\x00") {
                    raise Refused(why="the server does not offer SCRAM-SHA-256");
                }
                first = scram.first();
                self.send(
                    message(b"p", cstring(MECHANISM) + struct.pack("!I", len(first)) + first), until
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
        } elif kind == "S" {
            (name, value) = status(body);
            self.settings[name] = value;
        } elif kind == "Z" {
            if not scram.checked or step != -2 or body != b"I" {
                raise Refused(why="the server ended the login early");
            }
            if self.settings.get("client_encoding", "") != "UTF8" {
                raise Refused(why="the server does not use UTF8 with this connection");
            }
            self.state = "I";
            return;
        } elif kind not in ["K", "N", "v"] {
            raise Lost(why="the server sent a message that does not belong in a login");
        }
    }
}

impl Connection.open(until: float) {
    self.close();
    self.incoming = Incoming();
    self.settings = {};
    self.commit_sent = False;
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

impl Connection.replies(until: float) -> Result {
    out = Result();
    forever {
        (kind, body) = self.next(until);
        if kind == "D" {
            out.rows.append(row(body));
        } elif kind == "C" {
            out.tag = body[:-1].decode("ascii", "replace");
        } elif kind == "E" {
            e = failed(body);
            if fields(body).get("V", "") in ["FATAL", "PANIC"] {
                raise Lost(why=f"the server ended the connection: {e.said}", code=e.code);
            }
            out.error = e;
        } elif kind == "S" {
            (name, value) = status(body);
            self.settings[name] = value;
        } elif kind == "Z" {
            if body not in [b"I", b"T", b"E"] {
                raise Lost(why="the server sent a state that can't be");
            }
            self.state = body.decode("ascii");
            return out;
        } elif kind not in ["1", "2", "I", "N", "A"] {
            raise Lost(why="the server sent a message that does not belong in a reply");
        }
    }
}

impl Connection.run(statements: list[Statement], until: float) -> list[Result] {
    data = b"".join([encode(s) for s in statements]);
    if self.sock is None {
        raise Lost(why="there is no connection");
    }
    done = False;
    try {
        self.send(data, until);
        out = [self.replies(until) for _ in statements];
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
