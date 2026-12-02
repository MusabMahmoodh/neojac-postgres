impl Address.__str__ -> str {
    host = f"[{self.host}]" if ":" in self.host else self.host;
    return f"{host}:{self.port}/{self.database}";
}

impl Address.__repr__ -> str {
    return f"Address({self})";
}

impl plain(part: str, what: str) -> str {
    i = part.find("%");
    while i >= 0 {
        two = part[i + 1:i + 3];
        if len(two) != 2 or two[0] not in HEX or two[1] not in HEX {
            raise Refused(
                why=f"the address's {what} has a % that is not followed by two hex digits"
            );
        }
        i = part.find("%", i + 3);
    }
    out = "";
    try {
        out = unquote_to_bytes(part).decode("utf-8");
    } except UnicodeDecodeError {
        raise Refused(why=f"the address's {what} is not UTF-8");
    }
    if not out.isprintable() {
        raise Refused(why=f"the address's {what} has a character that can't be printed");
    }
    return out;
}

impl host_port(text: str) -> tuple[str, int] {
    host = text;
    port = "";
    if text.startswith("[") {
        (inside, closed, after) = text[1:].partition("]");
        if closed == "" or (after != "" and not after.startswith(":")) {
            raise Refused(why="the address's host has a [ that is not closed as [IPv6]:port");
        }
        if ":" not in inside or not all([c in HEX + ":." for c in inside]) {
            raise Refused(why="the address's host in [] is not an IPv6 address");
        }
        host = inside;
        port = after[1:];
        if after == ":" {
            raise Refused(why="the address's port is empty");
        }
    } else {
        (host, colon, port) = text.partition(":");
        if colon != "" and port == "" {
            raise Refused(why="the address's port is empty");
        }
        if host == "" or not all([c in HOST_CHARS for c in host]) {
            raise Refused(
                why="the address needs one host: a name, an IPv4 address or an [IPv6] one"
            );
        }
    }
    if port == "" {
        return (host, 5432);
    }
    if not all([c in "0123456789" for c in port]) or len(port) > 5 or not 0 < int(port) < 65536 {
        raise Refused(why="the address's port is not a number from 1 to 65535");
    }
    return (host, int(port));
}

impl asked(query: str) -> dict[str, str] {
    out: dict[str, str] = {};
    for part in query.split("&") if query != "" else [] {
        (name, _eq, value) = part.partition("=");
        if name not in ["sslmode", "channel_binding", "pgbouncer"] {
            said = f"the parameter {name}" if name in KNOWN else "a parameter";
            raise Refused(why=f"the address has {said}, which pgstore does not support");
        }
        if name in out {
            raise Refused(why=f"the address has {name} twice");
        }
        if value == "" {
            raise Refused(why=f"the address's {name} is empty");
        }
        out[name] = value;
    }
    return out;
}

impl ssl_wanted(mode: str, tls: str) -> bool {
    if mode not in ["", "disable", "require", "verify-ca", "verify-full"] {
        raise Refused(
            why="the address's sslmode must be verify-full, verify-ca, require or disable"
        );
    }
    if tls not in ["verify", "off"] {
        raise Refused(why="the setting tls must be verify or off");
    }
    if tls == "verify" and mode == "disable" {
        raise Refused(
            why="the address says sslmode=disable: a connection without TLS also needs tls = "
                "\"off\"",
        );
    }
    if tls == "off" and mode not in ["", "disable"] {
        raise Refused(why="the setting tls is off, and the address's sslmode asks for TLS");
    }
    return tls == "verify";
}

impl binding_wanted(mode: str, encrypted: bool) -> str {
    if mode not in ["", "disable", "prefer", "require"] {
        raise Refused(why="the address's channel_binding must be require, prefer or disable");
    }
    if mode == "require" and not encrypted {
        raise Refused(why="the address's channel_binding=require needs TLS");
    }
    return mode if mode != "" else "prefer";
}

impl parse_address(url: str, tls: str) -> Address {
    rest = "";
    for scheme in ["postgresql://", "postgres://"] {
        if url.startswith(scheme) {
            rest = url[len(scheme):];
        }
    }
    if rest == "" {
        raise Refused(why="the address must start with postgresql:// or postgres://");
    }
    if "#" in rest or not all([" " < c and c != "\x7f" for c in rest]) {
        raise Refused(why="the address has a space, a control character or a #: write it as %XX");
    }
    (before, _q, query) = rest.partition("?");
    (authority, _slash, path) = before.partition("/");
    (login, at, where) = authority.rpartition("@");
    if at == "" or "@" in login {
        raise Refused(why="the address needs one user@host: write an @ in a password as %40");
    }
    (user, _colon, password) = login.partition(":");
    if user == "" {
        raise Refused(why="the address has no user");
    }
    if "/" in path or "@" in path or "@" in query {
        raise Refused(
            why="the address has a / or an @ where none can be: in a password, write %2F or %40"
        );
    }
    (host, port) = host_port(where);
    rules = asked(query);
    pooled = rules.get("pgbouncer", "false");
    if pooled not in ["true", "false"] {
        raise Refused(why="the address's pgbouncer must be true or false");
    }
    encrypted = ssl_wanted(rules.get("sslmode", ""), tls);
    name = plain(user, "user");
    database = plain(path, "database");
    return Address(
        host=host,
        port=port,
        user=name,
        password=plain(password, "password"),
        database=database if database != "" else name,
        encrypted=encrypted,
        binding=binding_wanted(rules.get("channel_binding", ""), encrypted),
        pooled=pooled == "true",
    );
}
