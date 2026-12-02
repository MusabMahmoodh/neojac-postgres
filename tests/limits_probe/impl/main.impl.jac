impl Here.data_dir -> str {
    return ".";
}

impl Here.upgraded(what: str) {}

impl Here.secret(s: Secret) -> str {
    return os.environ.get(s.variable, "");
}

impl opened -> dyn Limits {
    l: dyn Limits = MemoryLimits()
        if sys.argv[1] == "memory"
        else PgLimits(
            schema=sys.argv[2],
            tls="off",
            when_down=os.environ.get("PROBE_WHEN_DOWN", "refuse"),
            call_seconds=2.0,
            connect_seconds=1.0,
            silence_seconds=2.0,
        );
    l.open(Here());
    return l;
}

impl shown(waited: int, seconds: int) -> str {
    if waited == 0 {
        return "0";
    }
    return "W" if 1 <= waited and waited <= seconds + 1 else "bad:" + str(waited);
}

impl sequence(l: dyn Limits) {
    said: list[str] = [];
    for _ in range(5) {
        said.append(shown(l.consume("login", "alice", 3, 2), 2));
    }
    said.append(shown(l.consume("login", "bob", 3, 2), 2));
    said.append(shown(l.consume("other", "alice", 3, 2), 2));
    time.sleep(2.2);
    said.append(shown(l.consume("login", "alice", 3, 2), 2));
    print("sequence " + " ".join(said));
    if sys.argv[1] == "pg" {
        print("no uses " + shown(l.consume("none", "alice", 0, 2), 2));
    }
}

impl many(l: dyn Limits, count: int, limit: int, key: str) {
    allowed = 0;
    for _ in range(count) {
        if l.consume("shared", key, limit, 120) == 0 {
            allowed += 1;
        }
    }
    print("allowed " + str(allowed));
}

impl await_file(path: str) {
    while not os.path.exists(path) {
        time.sleep(0.05);
    }
}

impl outage(l: dyn Limits) {
    print("before " + str(l.consume("o", "a", 100, 60)));
    sys.stdout.flush();
    with open(sys.argv[4] + ".ready", "w") as f {
        f.write("1");
    }
    await_file(sys.argv[4] + ".down");
    began = time.monotonic();
    print(
        "down "
            + str(l.consume("o", "a", 100, 60))
            + " in "
            + str(int(time.monotonic() - began))
            + " s",
    );
    sys.stdout.flush();
    with open(sys.argv[4] + ".asked", "w") as f {
        f.write("1");
    }
    await_file(sys.argv[4] + ".up");
    print("after " + str(l.consume("o", "a", 100, 60)));
}
