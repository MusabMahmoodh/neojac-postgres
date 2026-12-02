impl place_build(w: Work, name: str, place: str) -> str {
    there = w.at(name);
    shutil.copytree("place_app", there);
    write_file(os.path.join(there, "jac.toml"), "[project]\nname = \"placeapp\"\n");
    args = [w.neojac, "build", "web"] + (["--place", place] if place != "" else []);
    got = run(args, cwd=there, limit=900.0);
    if got.code != 0 {
        raise RuntimeError("the place app did not build: " + (got.out + got.err)[-1500:]);
    }
    for found in sorted(os.listdir(os.path.join(there, "dist"))) {
        if found.startswith("web") {
            return os.path.join(there, "dist", found);
        }
    }
    raise RuntimeError("neojac build made no web");
}

impl call(s: Server, function: str, args: dict[str, any], token: str = "") -> str {
    return s.ask("POST", "/__jac/call/web/api/" + function, {"args": args}, token);
}

impl data_of(reply: str) -> any {
    try {
        got: dict[str, any] = json.loads(reply[reply.index(" ") + 1:]);
        return got.get("data", None);
    } except Exception {
        return None;
    }
}

impl place_story(a: Server, b: Server) -> list[str] {
    out: list[str] = [];
    signed = a.ask(
        "POST",
        "/__jac/auth/register",
        {"username": "alice", "email": "", "password": "correct horse"},
    );
    out.append(signed);
    got: any = data_of(signed);
    token = str(got.get("token", "")) if isinstance(got, dict) else "";
    out.append(call(a, "add_note", {"text": "one"}, token));
    out.append(call(b, "add_note", {"text": "two"}, token));
    out.append(call(a, "my_notes", {}, token));
    kept = call(a, "keep_file", {"text": "hello file"}, token);
    out.append(kept);
    url = str(data_of(kept));
    out.append(b.ask("GET", url, None, token) if url.startswith("/") else "no url: " + kept);
    for s in [a, b, a, b] {
        out.append(call(s, "ping", {}).split(" ")[0]);
    }
    return [re.sub("[0-9a-f]{64}", "<id>", line) for line in out];
}

impl timed(s: Server, token: str, count: int) -> str {
    took: list[float] = [];
    for _ in range(count) {
        began = time.perf_counter();
        call(s, "my_notes", {}, token);
        took.append((time.perf_counter() - began) * 1000.0);
    }
    took.sort();
    rss = "?";
    try {
        with open(f"/proc/{s.proc.pid}/status") as f {
            for line in f.read().split("\n") {
                if line.startswith("VmRSS:") {
                    rss = str(int(line.split()[1]) // 1024) + " MB";
                }
            }
        }
    } except OSError {}
    return f"p50 {took[count // 2]:.2f} ms, p99 {took[(count * 99) // 100]:.2f} ms, RSS {rss}";
}

impl place_tests(w: Work, checks: Checks, port: int) {
    standard = place_build(w, "place_std", "");
    placed = place_build(w, "place_pg", os.path.join(w.repo, "place"));
    pg = Postgres(w=w, port=port);
    pg.make();
    off: dict[str, str] = {"DATABASE_URL": pg.url()};
    for kind in ["STORE", "AUTH", "LIMITS", "SCHEDULE", "FILES"] {
        off["JAC_" + kind + "_TLS"] = "off";
    }
    try {
        one = Server(program=standard, port=port + 1, env={});
        began = time.time();
        one.start(w.at("place_std_data"));
        mine = place_story(one, one);
        time.sleep(max(0.0, 17.0 - (time.time() - began)));
        alone = data_of(call(one, "ticks", {}));
        signed: any = data_of(
            one.ask("POST", "/__jac/auth/login", {"username": "alice", "password": "correct horse"})
        );
        print(
            "speed: standard plugins, one instance, my_notes x300: "
                + timed(one, str(signed.get("token", "")) if isinstance(signed, dict) else "", 300),
        );
        one.stop();
        a = Server(program=placed, port=port + 2, env=off);
        b = Server(program=placed, port=port + 3, env=off);
        began = time.time();
        a.start(w.at("place_a"));
        b.start(w.at("place_b"));
        theirs = place_story(a, b);
        diff = [
            f"{mine[k][:140]} | {theirs[k][:140]}"
            for k in range(len(mine))
            if mine[k] != theirs[k]
        ];
        checks.note(
            len(diff) == 0 and len(mine) == len(theirs) and len(mine) == 10,
            "the place: two instances answer as one instance on the standard plugins, call by call",
            "; ".join(diff)[:1500],
        );
        checks.note(
            mine[5].endswith("hello file") and mine[9] == "429",
            "the place: a file made on one instance is read on the other, and a limit of 3 is "
            "counted across both",
            str(theirs[5:]),
        );
        time.sleep(max(0.0, 17.0 - (time.time() - began)));
        shared = data_of(call(a, "ticks", {}));
        signed2: any = data_of(
            a.ask("POST", "/__jac/auth/login", {"username": "alice", "password": "correct horse"})
        );
        print(
            "speed: the place, Postgres on this machine, TLS off, my_notes x300: "
                + timed(a, str(signed2.get("token", "")) if isinstance(signed2, dict) else "", 300),
        );
        checks.note(
            isinstance(alone, int)
                and isinstance(shared, int)
                and 3 <= shared
                and shared <= 6
                and abs(shared - alone) <= 1,
            "the place: a scheduled function runs once a turn across two instances, as on one",
            f"one instance: {alone}, two on the place: {shared}",
        );
        a.stop();
        b.stop();
        a.start(w.at("place_a2"));
        again = a.ask(
            "POST", "/__jac/auth/login", {"username": "alice", "password": "correct horse"}
        );
        got: any = data_of(again);
        token = str(got.get("token", "")) if isinstance(got, dict) else "";
        notes = data_of(call(a, "my_notes", {}, token));
        a.stop();
        checks.note(
            notes == ["one", "two"],
            "the place: the account and its notes are kept after every instance restarts",
            str(notes),
        );
    } finally {
        pg.stop();
    }
}
