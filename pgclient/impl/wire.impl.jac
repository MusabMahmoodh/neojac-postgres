impl Incoming.add(more: bytes) {
    self.held = self.held[self.at:] + more if self.at < len(self.held) else more;
    self.at = 0;
}

impl Incoming.wanted -> int {
    have = len(self.held) - self.at;
    if have < 5 {
        return 5 - have;
    }
    if self.held[self.at] > 127 {
        raise Lost(why="the server sent a message of no known kind");
    }
    size: int = struct.unpack_from("!I", self.held, self.at + 1)[0];
    most = MOST_LOGIN if self.login else (MOST if self.held[self.at] == ord("D") else MOST_OTHER);
    if size < 4 or size > most {
        raise Lost(why="the server sent a message of a size that can't be");
    }
    return 1 + size - have;
}

impl Incoming.take -> tuple[str, bytes] | None {
    if self.wanted() > 0 {
        return None;
    }
    size: int = struct.unpack_from("!I", self.held, self.at + 1)[0];
    end = self.at + 1 + size;
    kind = chr(self.held[self.at]);
    body = self.held[self.at + 5:end];
    self.at = end;
    return (kind, body);
}

impl packed(layout: str, n: int) -> bytes {
    return struct.pack(layout, n);
}

impl cstring(s: str) -> bytes {
    if "\x00" in s {
        raise ValueError("text with a zero byte can't be sent to Postgres");
    }
    return s.encode("utf-8") + b"\x00";
}

impl message(kind: bytes, body: bytes) -> bytes {
    if len(body) + 4 > MOST {
        raise ValueError("a message to Postgres would be over 1 GB");
    }
    return kind + struct.pack("!I", len(body) + 4) + body;
}

impl ssl_request -> bytes {
    return struct.pack("!II", 8, SSL_REQUEST);
}

impl startup(user: str, database: str) -> bytes {
    body = struct.pack("!I", PROTOCOL);
    for s in ["user", user, "database", database, "client_encoding", "UTF8"] {
        body += cstring(s);
    }
    return message(b"", body + b"\x00");
}

impl text(s: str) -> Param {
    return Param(type_id=TEXT, value=cstring(s)[:-1]);
}

impl bigint(n: int) -> Param {
    return Param(type_id=BIGINT, value=struct.pack("!q", n));
}

impl bytea(data: bytes) -> Param {
    return Param(type_id=BYTEA, value=data);
}

impl unhexed(said: str) -> bytes {
    if not said.startswith("\\x") {
        raise ValueError("a bytea value is read as hex, and this one is not");
    }
    return bytes.fromhex(said[2:]);
}

impl array(type_id: int, of: int, items: list[bytes]) -> Param {
    if len(items) == 0 {
        return Param(type_id=type_id, value=struct.pack("!iiI", 0, 0, of));
    }
    parts: list[bytes] = [struct.pack("!iiIii", 1, 0, of, len(items), 1)];
    for item in items {
        parts.append(struct.pack("!i", len(item)));
        parts.append(item);
    }
    return Param(type_id=type_id, value=b"".join(parts));
}

impl texts(items: list[str]) -> Param {
    return array(TEXTS, TEXT, [cstring(s)[:-1] for s in items]);
}

impl bigints(items: list[int]) -> Param {
    return array(BIGINTS, BIGINT, [packed("!q", n) for n in items]);
}

impl encode(s: Statement) -> bytes {
    n = len(s.params);
    types = b"".join([packed("!I", p.type_id) for p in s.params]);
    parts: list[bytes] = [message(b"P", b"\x00" + cstring(s.sql) + struct.pack("!H", n) + types)];
    bound: list[bytes] = [b"\x00\x00", struct.pack("!HHH", 1, 1, n)];
    for p in s.params {
        bound.append(struct.pack("!i", len(p.value)));
        bound.append(p.value);
    }
    bound.append(struct.pack("!H", 0));
    parts.append(message(b"B", b"".join(bound)));
    parts.append(message(b"E", b"\x00" + struct.pack("!I", 0)));
    parts.append(message(b"S", b""));
    return b"".join(parts);
}

impl row(body: bytes) -> list[str] {
    out: list[str] = [];
    try {
        count: int = struct.unpack_from("!H", body, 0)[0];
        at = 2;
        for _ in range(count) {
            size: int = struct.unpack_from("!i", body, at)[0];
            at += 4;
            if size < 0 or at + size > len(body) {
                raise Lost(why="the server sent a row that can't be read");
            }
            out.append(body[at:at + size].decode("utf-8"));
            at += size;
        }
        if at != len(body) {
            raise Lost(why="the server sent a row that can't be read");
        }
    } except struct.error {
        raise Lost(why="the server sent a row that can't be read");
    } except UnicodeDecodeError {
        raise Lost(why="the server sent text that is not UTF-8");
    }
    return out;
}

impl fields(body: bytes) -> dict[str, str] {
    out: dict[str, str] = {};
    for part in body.split(b"\x00") {
        if len(part) > 0 and part[0] < 128 {
            out[chr(part[0])] = part[1:].decode("utf-8", "replace");
        }
    }
    return out;
}

impl readable(text: str) -> str {
    return "".join([c if c.isprintable() else "?" for c in text[:200]]);
}

impl status(body: bytes) -> tuple[str, str] {
    parts = body.split(b"\x00");
    if len(parts) != 3 {
        raise Lost(why="the server sent a setting that can't be read");
    }
    return (parts[0].decode("utf-8", "replace"), parts[1].decode("utf-8", "replace"));
}
