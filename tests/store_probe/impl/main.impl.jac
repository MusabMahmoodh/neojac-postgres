impl Here.data_dir -> str {
    return ".";
}

impl Here.upgraded(what: str) {}

impl Here.secret(s: Secret) -> str {
    return os.environ.get(s.variable, "");
}

impl opened -> dyn Store {
    s: dyn Store = SqliteStore(path=sys.argv[2])
        if sys.argv[1] == "sqlite"
        else PgStore(
            schema=sys.argv[2],
            ca_file=os.environ.get("PROBE_CA", ""),
            tls=os.environ.get("PROBE_TLS", "verify"),
        );
    s.open(Here());
    return s;
}

impl nd(id: str, version: int = 0, data: str = "{}", kind: str = "T") -> Row {
    return Row(id=id, kind="n", type_name=kind, data=data, version=version);
}

impl ed(id: str, src: str, dst: str, version: int = 0, place: int = -1) -> Row {
    return Row(
        id=id, kind="e", type_name="E", data="{}", src=src, dst=dst, ord=place, version=version
    );
}

impl shown(r: Row) -> str {
    data = r.data if len(r.data) < 200 else f"{len(r.data)} characters";
    return f"{r.id}/{r.kind}/{r.type_name}/{data!r}/{r.src}/{r.dst}/{r.ord}/{r.version}";
}

impl say(what: str, rows: list[Row], sort: bool = True) {
    lines = [shown(r) for r in rows];
    print(what, sorted(lines) if sort else lines);
}

impl wrote(s: dyn Store, what: str, w: Writing) {
    try {
        print(what, "mark", s.write(w), "then", s.mark());
    } except StoreConflict as e {
        print(what, "conflict", e.ids, "then", s.mark());
    }
}

impl changes(s: dyn Store, what: str, mark: int) {
    c = s.since(mark);
    if c is None {
        print(what, "None");
    } else {
        say(what, c.rows);
        print(what, "gone", sorted(c.gone));
    }
}

impl contract(s: dyn Store) {
    print("empty", s.mark(), s.types(), s.shapes(), s.roots(), [s.root_of("u")], [s.shared_root()]);
    say("empty", s.rows([]) + s.rows(["x"]) + s.edges("x") + s.of_type("T") + list(s.every()));
    changes(s, "empty", 0);
    wrote(s, "nothing", Writing());
    texts = [
        "{\"b\": 1,  \"a\": 2}",
        "{\"z\": \"\\u0000\\ud83d\\udc18\"}",
        "{\"q\": \"caf\u00e9 \U0001f418 '; drop table rows; -- $1 \\\\ \\n\"}",
        "{\"tab\": \"\t\", \"line\": \"\n\"}",
        "",
        "{\"big\": \"" + "\u00e9x" * 400000 + "\"}",
    ];
    wrote(
        s,
        "texts",
        Writing(
            rows=[nd(f"t{i}", data=t) for (i, t) in enumerate(texts)], shapes={"T": "s1", "'": "\""}
        ),
    );
    got = {r.id: r.data for r in s.rows([f"t{i}" for i in range(len(texts))])};
    print("exact", [got[f"t{i}"] == t for (i, t) in enumerate(texts)]);
    wrote(
        s,
        "graph",
        Writing(
            rows=[
                nd("a"),
                ed("e1", "a", "a"),
                nd("b", kind="U"),
                ed("e3", "b", "a"),
                ed("e2", "a", "b"),
                ed("e4", "a", "b", place=77),
            ],
            roots={"u": "a", "o'\"\u00e9": "b"},
            shared="a",
            shapes={"T": "s2"},
        ),
    );
    say("edges of a, in order", s.edges("a"), sort=False);
    say("edges of b, in order", s.edges("b"), sort=False);
    print("roots", sorted(s.roots()), s.root_of("u"), s.root_of("o'\"\u00e9"), s.shared_root());
    print(sorted(s.types().items()), sorted(s.shapes().items()));
    changes(s, "since 2", 2);
    wrote(s, "update", Writing(rows=[nd("a", 1, "{\"v\": 2}")]));
    for (what, w) in [
        ("old version", Writing(rows=[nd("new1"), nd("a", 1), nd("b", 1)])),
        ("id taken", Writing(rows=[nd("b"), nd("new2"), nd("a")])),
        ("not there", Writing(rows=[nd("nope", 3)])),
        ("gone at another version", Writing(gone=[nd("b", 9), nd("e", 1), nd("a", 1)])),
        ("roots", Writing(rows=[nd("z", 5), nd("new3")], roots={"u": "b", "v": "b"}, shared="b")),
        ("same new id twice", Writing(rows=[nd("new4"), nd("new4"), nd("new4")])),
        ("same version twice", Writing(rows=[nd("b", 1), nd("b", 1)])),
        ("both lost twice", Writing(gone=[nd("b", 9), nd("b", 9)])),
    ] {
        wrote(s, what, w);
        say(what, s.rows(["new1", "new2", "new3", "new4", "a", "b"]));
    }
    wrote(
        s,
        "new, then changed",
        Writing(rows=[nd("c"), nd("c", 1, "{\"c\": 2}"), ed("e5", "c", "c")]),
    );
    wrote(s, "new, then gone", Writing(rows=[nd("d")], gone=[nd("d", 1)]));
    wrote(s, "gone twice", Writing(gone=[nd("c", 2), nd("c", 2)]));
    wrote(s, "already gone", Writing(gone=[nd("c", 2), nd("never", 1)]));
    say("after", s.rows(["c", "d", "e5"]));
    changes(s, "since 4", 4);
    wrote(s, "back again", Writing(rows=[nd("c", data="{\"back\": true}")]));
    changes(s, "since 8", 8);
    print(sorted(s.types().items()));
    wrote(
        s,
        "large",
        Writing(
            rows=[
                nd(f"n{i}", data="{\"i\": " + str(i) + "}", kind=f"K{i % 3}")
                for i in range(12000)
            ] + [ed(f"m{i}", f"n{i}", f"n{i + 1}") for i in range(3000)],
        ),
    );
    many = s.rows([f"n{i}" for i in range(12000)] + ["missing"]);
    print("large", len(many), sum([r.version for r in many]), len(list(s.every())));
    print(sorted(s.types().items()), [r.ord for r in s.edges("n2999")], len(s.of_type("K1")));
    wrote(
        s,
        "large change and removal",
        Writing(
            rows=[nd(f"n{i}", 1, "{}", f"K{i % 3}") for i in range(5000)],
            gone=[nd(f"n{i}", 1) for i in range(5000, 12000)],
        ),
    );
    wrote(
        s,
        "large conflict",
        Writing(rows=[nd(f"n{i}", 1 if i % 1000 == 7 else 2) for i in range(5000)]),
    );
    print(sorted(s.types().items()), len(list(s.every())));
    c = s.since(s.mark() - 1);
    print("since the last", -1 if c is None else len(c.rows), -1 if c is None else len(c.gone));
    say("every", [r for r in s.every() if r.id in ["a", "e1", "e4"]]);
    at = s.mark();
    for i in range(4097) {
        s.write(Writing(rows=[nd("a", 2 + i)]));
    }
    print("marks", s.mark() - at);
    changes(s, "just known", s.mark() - 4096);
    changes(s, "too far back", s.mark() - 4097);
}

impl quick -> dyn Store {
    s: dyn Store = PgStore(
        schema=sys.argv[2],
        tls="off",
        connect_seconds=1.0,
        silence_seconds=1.2,
        lock_seconds=0.4,
        statement_seconds=1.0,
        idle_seconds=1.0,
        transaction_seconds=1.5,
        write_seconds=4.0,
    );
    s.open(Here());
    return s;
}

impl attempt(what: str, work: Callable[[], int]) {
    began = time.monotonic();
    try {
        print(f"{what}: {work()}");
    } except StoreConflict as e {
        print(f"{what}: CONFLICT {e.ids}");
    } except Exception as other {
        print(f"{what}: {other}");
    }
    took = time.monotonic() - began;
    sys.stderr.write(f"{what} took {took:.1f} s\n");
    if took > 7.0 {
        print("TOO LATE");
    }
}

impl saves(s: dyn Store) {
    attempt("first", lambda -> int { return s.write(Writing(rows=[nd("first")])); });
    if len(sys.argv) > 3 {
        time.sleep(float(sys.argv[3]));
    }
    attempt("mark", lambda -> int { return s.mark(); });
    attempt("second", lambda -> int { return s.write(Writing(rows=[nd("second")])); });
}

impl add(s: dyn Store, name: str, count: int) {
    for i in range(count) {
        tries = 0;
        forever {
            try {
                print("mark", s.write(Writing(rows=[nd(f"{name}-{i}")])));
                break;
            } except DataError as e {
                tries += 1;
                if tries == 5 or not str(e).startswith("nothing was saved") {
                    raise e;
                }
            }
        }
    }
}

impl bump(s: dyn Store, count: int) {
    try {
        s.write(Writing(rows=[nd("one")]));
    } except StoreConflict {}
    won = 0;
    for _ in range(count) {
        at = s.rows(["one"])[0].version;
        try {
            s.write(Writing(rows=[nd("one", at)]));
            won += 1;
        } except StoreConflict {}
    }
    print(f"won {won} of {count}");
}

impl follow(s: dyn Store, count: int, seconds: float) {
    seen: dict[str, bool] = {};
    at = 0;
    until = time.monotonic() + seconds;
    while len(seen) < count and time.monotonic() < until {
        now = s.mark();
        if now != at {
            c = s.since(at);
            for r in c.rows if c is not None else [] {
                seen[r.id] = True;
            }
            at = now;
        }
        time.sleep(0.01);
    }
    print("saw", ",".join(sorted(seen.keys())));
}

impl swap(s: dyn Store, seconds: float) {
    s.write(Writing(rows=[nd("A"), nd("B0")]));
    until = time.monotonic() + seconds;
    j = 0;
    while time.monotonic() < until {
        j += 1;
        s.write(Writing(rows=[nd("A", j), nd(f"B{j}")], gone=[nd(f"B{j - 1}", 1)]));
    }
    print(f"{j} writes");
}

impl torn(s: dyn Store, kind: str, seconds: float) {
    checks = 0;
    wrong = 0;
    fill = [f"X{i}" for i in range(6000)];
    until = time.monotonic() + seconds;
    while time.monotonic() < until {
        m = s.mark();
        if m < 2 {
            continue;
        }
        if kind == "since" {
            c = s.since(max(0, m - 50));
            if c is None {
                continue;
            }
            a = [r.version for r in c.rows if r.id == "A"];
            gone = [int(g[1:]) for g in c.gone];
            if len(a) > 0 and len(gone) > 0 {
                checks += 1;
                wrong += 1 if a[0] < max(gone) + 2 else 0;
            }
        } else {
            got = s.rows(["A"] + fill + [f"B{x}" for x in range(max(0, m - 20), m + 1000)]);
            a = [r.version for r in got if r.id == "A"];
            b = [int(r.id[1:]) for r in got if r.id.startswith("B")];
            if len(a) > 0 {
                checks += 1;
                wrong += 1 if b != [a[0] - 1] else 0;
            }
        }
    }
    print(f"torn {wrong} of {checks}");
}

impl live(s: dyn Store, seconds: float) {
    until = time.monotonic() + seconds;
    longest = 0.0;
    well = 0;
    i = 0;
    while time.monotonic() < until {
        i += 1;
        id = f"n{i}";
        began = time.monotonic();
        try {
            s.mark();
            s.write(Writing(rows=[nd(id)]));
            print("saved", id);
            well += 1;
        } except DataError as e {
            well = 0;
            said = str(e);
            if "may or may not" in said {
                print("unknown", id, said);
            } elif "restart this instance" in said {
                print("stopped", id);
            } else {
                print("unsaved", id, said);
            }
        }
        longest = max(longest, time.monotonic() - began);
        time.sleep(0.05);
    }
    print(f"longest {longest:.1f}");
    print("recovered" if well > 3 else "NOT recovered");
}

impl large(s: dyn Store, count: int) {
    began = time.monotonic();
    ids = [f"n{i}" for i in range(count)];
    print(
        "saved", s.write(Writing(rows=[nd(i, data="{\"v\": \"" + "x" * 100 + "\"}") for i in ids]))
    );
    sys.stderr.write(f"saved in {time.monotonic() - began:.1f} s; ");
    s.write(Writing(gone=[nd("n0", 1)]));
    for j in range(4096) {
        s.write(Writing(rows=[nd("other", j)]));
    }
    print("behind", s.since(1));
    began = time.monotonic();
    print("held", len(s.rows(ids)));
    sys.stderr.write(f"read by id in {time.monotonic() - began:.1f} s; ");
    began = time.monotonic();
    every = [r for r in s.every() if r.id != "other"];
    sys.stderr.write(f"every row in {time.monotonic() - began:.1f} s; ");
    began = time.monotonic();
    print("removed", s.write(Writing(gone=every)));
    sys.stderr.write(f"removed in {time.monotonic() - began:.1f} s");
    print("left", len(list(s.every())));
}

impl timed(what: str, count: int, work: Callable[[], any]) {
    began = time.perf_counter();
    for _ in range(count) {
        work();
    }
    print(f"{what}={(time.perf_counter() - began) * 1000.0 / float(count):.4f}");
}

impl bench(s: dyn Store) {
    timed("mark", 500, lambda { s.mark() });
    n = [0];
    def save(size: int) {
        n[0] += 1;
        s.write(Writing(rows=[nd(f"s{n[0]}-{i}", data="{\"v\": 1}") for i in range(size)]));
    }
    timed("save of 1", 200, lambda { save(1) });
    timed("save of 100", 20, lambda { save(100) });
    timed("save of 10,000", 2, lambda { save(10000) });
    s.write(
        Writing(
            rows=[nd(f"c{i}") for i in range(101)]
                + [ed(f"ce{i}", f"c{i}", f"c{i + 1}") for i in range(100)]
                + [ed(f"we{i}", "c0", f"c{i + 1}") for i in range(100)],
        ),
    );
    def chain {
        for i in range(1, 101) {
            s.edges(f"c{i}");
            s.rows([f"c{i}"]);
        }
    }
    def wide {
        s.edges("c0");
        s.rows([f"c{i}" for i in range(1, 101)]);
    }
    timed("chain of 100 nodes", 2, chain);
    timed("one node and its 100 neighbours", 5, wide);
    timed("every row of 20,000", 2, lambda { len(list(s.every())) });
}

impl idle(schema: str, after: float) {
    s = PgStore(
        schema=schema,
        tls="off",
        connect_seconds=1.0,
        silence_seconds=1.2,
        lock_seconds=0.4,
        statement_seconds=1.0,
        idle_seconds=1.0,
        transaction_seconds=1.5,
        write_seconds=4.0,
        reconnect_after_idle_seconds=after,
    );
    s.open(Here());
    s.write(Writing(rows=[nd("a")]));
    time.sleep(4.0);
    began = time.monotonic();
    print("mark", s.mark());
    sys.stderr.write(f"after 4 s idle, a call took {time.monotonic() - began:.2f} s\n");
    print("quick" if time.monotonic() - began < 0.8 else "slow");
}

impl scale(schema: str) {
    def peak -> str {
        with open("/proc/self/status") as f {
            for line in f {
                if line.startswith("VmHWM") {
                    return str(int(line.split()[1]) // 1024) + " MB";
                }
            }
        }
        return "?";
    }
    s = PgStore(schema=schema, tls="off", read_seconds=120.0, silence_seconds=60.0);
    began = time.monotonic();
    s.open(Here());
    kinds = s.types();
    print(f"open and types: {time.monotonic() - began:.1f} s {sorted(kinds.items())}");
    began = time.monotonic();
    hub = s.edges("hub");
    print(
        f"edges of a node with {len(hub)} edges: {time.monotonic() - began:.1f} s, peak {peak()}"
    );
    began = time.monotonic();
    one = s.of_type("Node");
    print(f"of_type of {len(one)} rows: {time.monotonic() - began:.1f} s, peak {peak()}");
    one = [];
    began = time.monotonic();
    count = 0;
    for r in s.every() {
        count += 1;
    }
    print(f"every row, {count}: {time.monotonic() - began:.1f} s, peak {peak()}");
    began = time.monotonic();
    c = s.since(s.mark() - 1);
    print(
        f"since the last save: {time.monotonic() - began:.2f} s, "
        f"{len(c.rows) if c is not None else -1} rows",
    );
    began = time.monotonic();
    got = s.rows([f"n{i}" for i in range(0, 1000000, 100)]);
    print(f"rows of 10,000 ids: {time.monotonic() - began:.2f} s, {len(got)} rows");
}

impl adds(schema: str, name: str, seconds: float) {
    s = PgStore(
        schema=schema,
        tls=os.environ.get("PROBE_TLS", "off"),
        ca_file=os.environ.get("PROBE_CA", ""),
    );
    s.open(Here());
    until = time.monotonic() + seconds;
    saved: list[str] = [];
    failed = 0;
    i = 0;
    while time.monotonic() < until {
        i += 1;
        try {
            s.write(Writing(rows=[nd(f"{name}-{i}")]));
            saved.append(f"{name}-{i}");
        } except DataError {
            failed += 1;
        }
    }
    print(f"saves {len(saved)} failed {failed}");
    if os.environ.get("PROBE_LIST", "") != "" {
        print("saved", ",".join(saved));
    }
}
