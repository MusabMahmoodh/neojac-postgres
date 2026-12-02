def why_not(url: str, tls: str = "verify") -> str {
    try {
        parse_address(url, tls);
    } except Refused as e {
        return str(e);
    }
    return "";
}

test "an address is read whole" {
    for (url, host, port, user, password, database) in [
        ("postgresql://u:p@h/d", "h", 5432, "u", "p", "d"),
        ("postgres://u:p@h:6432", "h", 6432, "u", "p", "u"),
        ("postgres://u@h/", "h", 5432, "u", "", "u"),
        ("postgres://a%40b:p%3A%2F%3F%23%25@h/d%20e", "h", 5432, "a@b", "p:/?#%", "d e"),
        ("postgres://u:a:b@h/caf%C3%A9", "h", 5432, "u", "a:b", "caf\u00e9"),
        ("postgres://u:p@[::1]:5433/d", "::1", 5433, "u", "p", "d"),
        ("postgres://u:p@[2001:db8::2]/d", "2001:db8::2", 5432, "u", "p", "d"),
    ] {
        a = parse_address(url, "verify");
        assert (a.host, a.port, a.user) == (host, port, user), url;
        assert (a.password, a.database) == (password, database), url;
        assert a.encrypted, url;
    }
}

test "an address that can't be used is refused, and no part of it is shown" {
    for url in [
        "",
        "mysql://u:s3cretpw@h/d",
        "postgres://h/d",
        "postgres://:s3cretpw@h/d",
        "postgres://u:s3cretpw@/d",
        "postgres://u:s3cretpw@h1,h2/d",
        "postgres://u:s3cretpw@%2Ftmp/d",
        "postgres://u:s3cretpw@h:/d",
        "postgres://u:s3cretpw@h:0/d",
        "postgres://u:s3cretpw@h:65536/d",
        "postgres://u:s3cretpw@h:+1/d",
        "postgres://u:s3cretpw@[::1/d",
        "postgres://u:s3cretpw@[::1]x/d",
        "postgres://u:s3cretpw@[h]/d",
        "postgres://u:s3cretpw%4@h/d",
        "postgres://u:s3cretpw%zz@h/d",
        "postgres://u:s3cretpw%ff@h/d",
        "postgres://u:s3cretpw%00@h/d",
        "postgres://u:s3cretpw#x@h/d",
        "postgres://u:s3cretpw@h/d%0aFAKE",
        "postgres://u%1b:s3cretpw@h/d",
        "postgres://u:s3cretpw@h/d%E2%80%A8",
        "postgres://u:s3cretpw @h/d",
        "postgres://u:x@s3cretpw@h/d",
        "postgres://u:x/s3cretpw@h/d",
        "postgres://u:x?s3cretpw@h/d",
        "postgres://u:x@h/d/s3cretpw",
        "postgres://u:x@h/d?s3cretpw=1",
        "postgres://u:x@h/d?sslmode=s3cretpw",
        "postgres://u:x@h/d?password=s3cretpw",
    ] {
        why = why_not(url);
        assert why != "", url;
        assert "s3cretpw" not in why, f"{url}: {why}";
    }
    assert "channel_binding" in why_not("postgres://u:p@h/d?channel_binding=sometimes");
    assert "channel_binding" in why_not("postgres://u:p@h/d?channel_binding=require", "off");
    for (end, binding) in [
        ("", "prefer"),
        ("?channel_binding=require", "require"),
        ("?sslmode=require&channel_binding=require", "require"),
        ("?channel_binding=disable", "disable"),
    ] {
        assert parse_address("postgres://u:p@h/d" + end, "verify").binding == binding, end;
    }
    assert "s3cretpw" not in f"{parse_address('postgres://u:s3cretpw@h/d', 'verify')!r}";
}

test "pgbouncer=true says a transaction pooler is in the way" {
    for (end, pooled) in [
        ("", False),
        ("?pgbouncer=true", True),
        ("?pgbouncer=false", False),
        ("?sslmode=require&pgbouncer=true", True),
    ] {
        assert parse_address("postgres://u:p@h/d" + end, "verify").pooled == pooled, end;
    }
    for end in ["?pgbouncer=yes", "?pgbouncer=", "?pgbouncer=true&pgbouncer=true"] {
        assert "pgbouncer" in why_not("postgres://u:p@h/d" + end), end;
    }
}

test "TLS is never less than the address or the setting asks for" {
    for (mode, tls, encrypted) in [
        ("", "verify", True),
        ("require", "verify", True),
        ("verify-ca", "verify", True),
        ("verify-full", "verify", True),
        ("", "off", False),
        ("disable", "off", False),
    ] {
        end = "?sslmode=" + mode if mode != "" else "";
        assert parse_address("postgres://u:p@h/d" + end, tls).encrypted
            == encrypted, f"{mode} {tls}";
    }
    for (end, tls) in [
        ("?sslmode=disable", "verify"),
        ("?sslmode=require", "off"),
        ("?sslmode=verify-full", "off"),
        ("?sslmode=prefer", "verify"),
        ("?sslmode=allow", "off"),
        ("?sslmode=", "off"),
        ("?sslmode=disable&sslmode=disable", "off"),
        ("?channel_binding=prefer&channel_binding=prefer", "verify"),
        ("?channel_binding=", "verify"),
        ("", "on"),
    ] {
        assert why_not("postgres://u:p@h/d" + end, tls) != "", f"{end} {tls}";
    }
}
