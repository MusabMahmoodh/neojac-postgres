impl Here.data_dir -> str {
    return sys.argv[2];
}

impl Here.upgraded(what: str) {}

impl Here.secret(s: Secret) -> str {
    return os.environ.get(s.variable, "");
}

impl opened -> dyn Files {
    f: dyn Files = LocalFiles()
        if sys.argv[1] == "local"
        else PgFiles(schema=sys.argv[2], tls="off", piece_kib=64);
    f.open(Here());
    return f;
}

impl made(n: int, seed: str) -> bytes {
    out = bytearray();
    k = 0;
    while len(out) < n {
        out.extend(hashlib.sha256((seed + str(k)).encode("utf-8")).digest());
        k += 1;
    }
    return bytes(out[0:n]);
}

impl size_of(n: int) -> str {
    return str(n // step[0]) + "S+" + str(n % step[0]);
}

impl kept_line(k: Kept | None) -> str {
    if k is None {
        return "none";
    }
    return f"{k.id} {size_of(k.size)} {k.ctype} whole={k.whole}";
}

impl tried(what: str, work: Callable[[], str]) {
    try {
        print(what + ": " + work());
    } except ValueError as e {
        print(what + ": ValueError " + str(e));
    } except LookupError as e {
        print(what + ": LookupError " + str(e));
    }
}

impl sequence(f: dyn Files) {
    s = step[0];
    tried(
        "empty",
        lambda -> str {
            f.begin("a", "text/plain");
            return kept_line(f.finish("a"));
        },
    );
    tried("empty read", lambda -> str { return str(len(f.read("a", 0, 10))); });
    one = made(1, "one");
    tried(
        "one byte",
        lambda -> str {
            f.begin("b", "x/y");
            return size_of(f.append("b", 0, one));
        },
    );
    tried("one byte whole", lambda -> str { return kept_line(f.finish("b")); });
    tried("one byte read", lambda -> str { return str(f.read("b", 0, 1) == one); });
    whole = made(s + 1, "c");
    tried(
        "a piece",
        lambda -> str {
            f.begin("c", "x/y");
            return size_of(f.append("c", 0, whole[0:s]));
        },
    );
    tried("the piece again", lambda -> str { return size_of(f.append("c", 0, whole[0:s])); });
    tried("a wrong offset", lambda -> str { return size_of(f.append("c", 5, whole[0:5])); });
    tried("an empty piece", lambda -> str { return size_of(f.append("c", s, b"")); });
    tried("one more byte", lambda -> str { return size_of(f.append("c", s, whole[s:])); });
    tried("unfinished read", lambda -> str { return str(len(f.read("c", 0, 1))); });
    tried("unfinished stat", lambda -> str { return kept_line(f.stat("c")); });
    tried("finished", lambda -> str { return kept_line(f.finish("c")); });
    tried("finished again", lambda -> str { return kept_line(f.finish("c")); });
    tried(
        "across the edge",
        lambda -> str { return str(f.read("c", s - 2, 4) == whole[s - 2:s + 2]); },
    );
    tried("past the end", lambda -> str { return str(len(f.read("c", s + 1, 10))); });
    tried("the whole", lambda -> str { return str(f.read("c", 0, 10 * s) == whole); });
    tried("nothing asked", lambda -> str { return str(len(f.read("c", 0, 0))); });
    tried(
        "begun twice",
        lambda -> str {
            f.begin("c", "x/y");
            return "began";
        },
    );
    tried("appended when whole", lambda -> str { return size_of(f.append("c", s + 1, b"z")); });
    tried("no such stat", lambda -> str { return kept_line(f.stat("zz")); });
    tried("no such read", lambda -> str { return str(len(f.read("zz", 0, 1))); });
    tried("no such append", lambda -> str { return size_of(f.append("zz", 0, b"z")); });
    tried("no such finish", lambda -> str { return kept_line(f.finish("zz")); });
    big = made(3 * s + 5, "big");
    def put_big -> str {
        f.begin("d", "application/octet-stream");
        at = 0;
        while at < len(big) {
            at = f.append("d", at, big[at:at + s]);
        }
        f.finish("d");
        got = bytearray();
        while len(got) < len(big) {
            piece = f.read("d", len(got), s);
            if len(piece) == 0 {
                break;
            }
            got.extend(piece);
        }
        return size_of(len(got)) + " " + str(bytes(got) == big);
    }
    tried("three pieces and five bytes", put_big);
    tried(
        "every",
        lambda -> str { return ",".join(sorted([k.id + ":" + str(k.whole) for k in f.every()])); },
    );
    tried(
        "drop",
        lambda -> str {
            f.drop(["a", "b", "zz"]);
            return "dropped";
        },
    );
    tried("every after", lambda -> str { return ",".join(sorted([k.id for k in f.every()])); });
    tried("dropped read", lambda -> str { return str(len(f.read("a", 0, 1))); });
}

impl split(f: dyn Files, part: str) {
    s = step[0];
    data = made(2 * s + 7, "split");
    if part == "one" {
        f.begin("e", "x/y");
        print("one: " + size_of(f.append("e", 0, data[0:s])));
    } elif part == "two" {
        k = f.stat("e");
        at = k.size if k is not None else -1;
        at = f.append("e", at, data[at:at + s]);
        at = f.append("e", at, data[at:at + s]);
        print("two: " + size_of(at) + " " + kept_line(f.finish("e")));
    } else {
        print("three: " + str(f.read("e", 0, 3 * s) == data));
    }
}
