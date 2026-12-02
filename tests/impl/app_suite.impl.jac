impl Instance.postinit {
    self.process = None;
}

impl Instance.start -> bool {
    whole: dict[str, str] = dict(os.environ);
    for (name, value) in self.env.items() {
        whole[name] = value;
    }
    with open(self.log, "w") as out {
        self.process = subprocess.Popen(
            [self.program], env=whole, stdout=out, stderr=out, stdin=subprocess.DEVNULL
        );
    }
    for _ in range(100) {
        if "listening on" in self.said() {
            return True;
        }
        if self.process.poll() is not None {
            return False;
        }
        time.sleep(0.2);
    }
    return False;
}

impl Instance.said -> str {
    with open(self.log) as f {
        return f.read();
    }
}

impl Instance.stop {
    if self.process is not None {
        self.process.terminate();
        self.process.wait(20);
        self.process = None;
    }
}

impl Instance.call(function: str, args: dict[str, any] = {}, token: str = "") -> Reply {
    heads: dict[str, str] = {"Content-Type": "application/json"};
    if token != "" {
        heads["Authorization"] = "Bearer " + token;
    }
    request = urllib.request.Request(
        f"http://127.0.0.1:{self.port}/__jac/call/web/api/{function}",
        data=json.dumps({"args": args}).encode("utf-8"),
        headers=heads,
    );
    try {
        with urllib.request.urlopen(request, timeout=60.0) as got {
            whole: dict[str, any] = json.loads(got.read().decode("utf-8"));
            return Reply(status=200, data=whole["data"]);
        }
    } except urllib.error.HTTPError as e {
        return Reply(status=e.code, data=e.read().decode("utf-8", "replace")[:200]);
    } except OSError as gone {
        return Reply(status=-1, data=f"no reply: {type(gone).__name__}");
    }
}

impl Instance.auth(action: str, body: dict[str, any]) -> Reply {
    request = urllib.request.Request(
        f"http://127.0.0.1:{self.port}/__jac/auth/{action}",
        data=json.dumps(body).encode("utf-8"),
        headers={"Content-Type": "application/json"},
    );
    try {
        with urllib.request.urlopen(request, timeout=30.0) as got {
            whole: dict[str, any] = json.loads(got.read().decode("utf-8"));
            return Reply(status=200, data=whole.get("data", whole));
        }
    } except urllib.error.HTTPError as e {
        return Reply(status=e.code, data=e.read().decode("utf-8", "replace")[:200]);
    }
}

impl Tally.note(function: str, name: str, got: Reply) {
    with self.turn {
        key = f"{function} {got.status}";
        self.replies[key] = self.replies.get(key, 0) + 1;
        if function == "add" {
            (self.names if got.status == 200 else self.refused).append(name);
        }
        if got.status == 200 and function == "hit" {
            self.hits += 1;
        }
    }
}

impl work(one: Instance, k: int, tally: Tally) {
    for i in range(10) {
        name = f"w{k}-{i}";
        tally.note("add", name, one.call("add", {"name": name}));
        tally.note("hit", name, one.call("hit"));
    }
}

impl holds(both: list[Instance], tally: Tally, checks: Checks, when: str) {
    for one in both {
        got = one.call("names");
        names: list[str] = got.data if got.status == 200 else [];
        extra = [n for n in names if n not in tally.names];
        checks.note(
            got.status == 200
                and len({n: True for n in names}) == len(names)
                and all([n in names for n in tally.names])
                and all([n in tally.refused for n in extra]),
            f"{when}: every add that succeeded is there once, and no other but one answered 409",
            f"{len(names)} there, {len(tally.names)} succeeded, {len(extra)} answered 409 and there",
        );
        hits = one.call("hits");
        checks.note(
            hits.status == 200 and len(hits.data) == 1 and int(hits.data[0]) >= tally.hits,
            f"{when}: there is one counter, and no count was lost",
            f"{hits.data} of {tally.hits}",
        );
    }
}

impl write_both(both: list[Instance], tally: Tally, checks: Checks) {
    first = both[0].call("add", {"name": "first"});
    checks.note(first.status == 200 and first.data == 1, "one instance adds", str(first.data));
    seen = both[1].call("names");
    checks.note(seen.status == 200 and seen.data == ["first"], "the other sees it", str(seen.data));
    hit = both[1].call("hit");
    checks.note(hit.status == 200 and hit.data == 1, "and counts", str(hit.data));
    threads = [threading.Thread(target=work, args=(both[k % 2], k, tally)) for k in range(6)];
    for t in threads {
        t.start();
    }
    for t in threads {
        t.join();
    }
    checks.note(
        sum(list(tally.replies.values())) == 120
            and all([key.endswith(" 200") or key.endswith(" 409") for key in tally.replies]),
        "each call was answered with 200 or 409",
        str(sorted(tally.replies.items())),
    );
}

impl installed(w: Work, checks: Checks, host: str, git: str, rev: str) -> str {
    project = w.at("app_" + host);
    shutil.copytree("app_project", project);
    for (name, old, new) in [("archwire.jac", "space web: native", f"space web: {host}")] {
        with open(os.path.join(project, name)) as f {
            text = f.read();
        }
        with open(os.path.join(project, name), "w") as f {
            f.write(text.replace(old, new));
        }
    }
    with open(os.path.join(project, "jac.toml"), "w") as f {
        f.write(
            "[project]\nname = \"apptest\"\n\n[packages]\n"
            f"pgstore = {{ git = \"{git}\", rev = \"{rev}\" }}\n\n[store]\nplugin = \"pgstore\"\n\n"
            "[store.pgstore]\ntls = \"off\"\nconnect_seconds = 3\n\n[store.sqlite]\n",
        );
    }
    got = run([w.neojac, "install"], cwd=project);
    checks.note(got.code == 0, f"{host}: install", got.err.strip()[:300]);
    shutil.move(os.path.join(project, "eco"), w.at("eco_first_" + host));
    got = run([w.neojac, "install", "--frozen"], cwd=project);
    checks.note(got.code == 0, f"{host}: install --frozen", got.err.strip()[:300]);
    got = run([w.neojac, "check"], cwd=project);
    checks.note(got.code == 0, f"{host}: check", got.err.strip()[:600]);
    return w.build(project, "web");
}

impl instance(w: Work, program: str, port: int, name: str, env: dict[str, str]) -> Instance {
    whole: dict[str, str] = {
        "JAC_WEB_DATA": w.at("data_" + name),
        "JAC_WEB_LISTEN": f"127.0.0.1:{port}",
    };
    for (variable, value) in env.items() {
        whole[variable] = value;
    }
    return Instance(program=program, port=port, env=whole, log=w.at(name + ".log"));
}

impl same_app(w: Work, checks: Checks, pg: Postgres, host: str, program: str) {
    replies: list[str] = [];
    for store in ["sqlite", "pgstore"] {
        one = instance(
            w,
            program,
            pg.port + 3,
            f"same_{host}_{store}",
            {"JAC_STORE": store, "JAC_STORE_SCHEMA": f"same_{host}", "DATABASE_URL": pg.url()},
        );
        said: list[str] = [];
        try {
            for calls in [
                [
                    ("add", {"name": "a \u0000 \U0001f418 '; --"}),
                    ("add", {"name": "b"}),
                    ("add", {"name": "c"}),
                    ("tie", {"a": "c", "b": "b"}),
                    ("tie", {"a": "c", "b": "c"}),
                    ("tie", {"a": "b", "b": "c"}),
                    ("twice", {"name": "d"}),
                    ("hit", {}),
                    ("hit", {}),
                ],
                [
                    ("names", {}),
                    ("ties", {"name": "c"}),
                    ("drop", {"name": "b"}),
                    ("ties", {"name": "c"}),
                    ("ties", {"name": "none"}),
                    ("swept", {}),
                    ("add", {"name": "e"}),
                ],
                [("names", {}), ("ties", {"name": "c"}), ("hits", {}), ("swept", {})],
            ] {
                if not one.start() {
                    said.append("did not start: " + shown(one.said()[-400:], pg.password));
                    break;
                }
                for (function, args) in calls {
                    got = one.call(function, args);
                    said.append(f"{function} {got.status} {json.dumps(got.data)}");
                }
                one.stop();
            }
        } finally {
            one.stop();
        }
        replies.append("\n".join(said));
    }
    checks.note(
        replies[0] == replies[1] and replies[0].count(" 200 ") == 19,
        f"{host}: one app gives the same replies on sqlite and on pgstore, restarts included",
        "" if replies[0] == replies[1] else f"{replies[0]}\n---\n{replies[1]}",
    );
    if replies[0].count(" 200 ") != 19 {
        print(replies[0]);
    }
}

impl unknown_save(w: Work, checks: Checks, pg: Postgres, host: str, program: str) {
    proxy = Proxy(port=pg.port + 4, server_port=pg.port, mode="reply", dark=9.0, armed=False);
    proxy.start();
    one = instance(
        w,
        program,
        pg.port + 3,
        "unknown_" + host,
        {
            "JAC_STORE_SCHEMA": "unknown_" + host,
            "JAC_STORE_CONNECT_SECONDS": "1",
            "JAC_STORE_SILENCE_SECONDS": "1.2",
            "JAC_STORE_LOCK_SECONDS": "0.4",
            "JAC_STORE_STATEMENT_SECONDS": "1",
            "JAC_STORE_IDLE_SECONDS": "1",
            "JAC_STORE_TRANSACTION_SECONDS": "1.5",
            "JAC_STORE_WRITE_SECONDS": "4",
            "DATABASE_URL": pg.url("127.0.0.1", pg.port + 4),
        },
    );
    try {
        started = one.start();
        before = one.call("add", {"name": "before"});
        proxy.armed = True;
        lost = one.call("add", {"name": "lost"});
        time.sleep(6.0);
        refused = [one.call("names").status, one.call("add", {"name": "x"}).status];
        why = "restart this instance" in one.said();
        one.stop();
        again = one.start();
        after = one.call("names");
        checks.note(
            started
                and before.status == 200
                and lost.status == 500
                and refused == [500, 500]
                and why
                and "dropped" in proxy.log
                and again
                and after.status == 200
                and after.data == ["before", "lost"],
            f"{host}: after an unknown save that was kept, calls are refused, and a restart shows "
            f"it once",
            f"{before.status} {lost.status} {refused} reason shown: {why} {after.data} {proxy.log}",
        );
    } finally {
        one.stop();
        proxy.stop();
    }
}

impl load(one: Instance, clients: int, seconds: float) -> list[float] {
    times: list[float] = [];
    turn = threading.Lock();
    until = time.monotonic() + seconds;
    def client {
        mine: list[float] = [];
        while time.monotonic() < until {
            began = time.perf_counter();
            if one.call("names").status == 200 {
                mine.append((time.perf_counter() - began) * 1000.0);
            }
        }
        with turn {
            for ms in mine {
                times.append(ms);
            }
        }
    }
    threads = [threading.Thread(target=client) for _ in range(clients)];
    for t in threads {
        t.start();
    }
    for t in threads {
        t.join();
    }
    return sorted(times);
}

impl bench_app(w: Work, pg: Postgres, host: str, program: str) {
    print(
        f"{host} app, a call that reads 20 nodes: calls a second, p50 ms, p99 ms, each the least / "
        f"middle / most of 3",
    );
    results: dict[str, list[list[float]]] = {};
    for again in range(3) {
        for (k, store) in enumerate(["sqlite", "pgstore direct", "pgstore 1 ms", "pgstore 5 ms"]) {
            proxy = Proxy(
                port=pg.port + 4,
                server_port=pg.port,
                mode="none",
                armed=False,
                delay=float([0, 0, 1, 5][k]) / 1000.0,
            );
            proxy.start();
            one = instance(
                w,
                program,
                pg.port + 3,
                f"bench_{host}_{again}_{k}",
                {
                    "JAC_STORE": store.split(" ")[0],
                    "JAC_STORE_SCHEMA": f"bench_{host}_{again}_{k}",
                    "DATABASE_URL": pg.url("127.0.0.1", pg.port if k < 2 else pg.port + 4),
                },
            );
            try {
                if not one.start() {
                    print("did not start:", shown(one.said()[-300:], pg.password));
                    continue;
                }
                for i in range(20) {
                    one.call("add", {"name": f"n{i}"});
                }
                for clients in [1, 10, 50] {
                    times = load(one, clients, 3.0);
                    if len(times) > 0 {
                        results.setdefault(f"{store} | {clients} clients", []).append([
                            float(len(times)) / 3.0,
                            times[len(times) // 2],
                            times[min(len(times) - 1, len(times) * 99 // 100)],
                        ]);
                    }
                }
                with open(f"/proc/{one.process.pid}/status") as f {
                    for line in f {
                        if line.startswith("VmHWM") {
                            kb = float(line.split()[1]);
                            results.setdefault(f"{store} | memory MB", []).append([kb / 1024.0]);
                        }
                    }
                }
            } finally {
                one.stop();
                proxy.stop();
            }
        }
    }
    for (what, rounds) in results.items() {
        print(
            f"{host} | {what} | "
                + " | ".join([middle([r[k] for r in rounds]) for k in range(len(rounds[0]))]),
        );
    }
    size = os.path.getsize(program) // 1048576;
    print(f"{host} | size of the program file, MB | {size}");
}

impl sign_up(one: Instance, user: str, password: str) -> str {
    got = one.auth("register", {"username": user, "password": password});
    if got.status != 200 {
        return "";
    }
    data: dict[str, any] = got.data;
    return str(data.get("token", ""));
}

impl restored(w: Work, checks: Checks, pg: Postgres, host: str, program: str) {
    schema = "restore_" + host;
    one = instance(
        w, program, pg.port + 3, schema, {"JAC_STORE_SCHEMA": schema, "DATABASE_URL": pg.url()}
    );
    dump = w.at(schema + ".dump");
    try {
        one.start();
        for name in ["a", "b"] {
            one.call("add", {"name": name});
        }
        run(
            [
                os.path.join(w.pgbin, "pg_dump"),
                "--schema=" + schema,
                "--format=custom",
                "--file=" + dump,
            ] + ["-h", pg.sock, "-p", str(pg.port), "-U", "super", "app"],
            env={"PGPASSWORD": pg.owner},
        );
        one.call("add", {"name": "c"});
        before = one.call("names").data;
        pg.sql("app", f"drop schema {schema} cascade");
        back = run(
            [
                os.path.join(w.pgbin, "pg_restore"),
                "-d",
                "app",
                "-h",
                pg.sock,
                "-p",
                str(pg.port),
            ] + ["-U", "super", dump],
            env={"PGPASSWORD": pg.owner},
        );
        after = one.call("names");
        added = one.call("add", {"name": "d"});
        fresh = instance(
            w,
            program,
            pg.port + 4,
            schema + "_fresh",
            {"JAC_STORE_SCHEMA": schema, "DATABASE_URL": pg.url()},
        );
        fresh.start();
        seen = fresh.call("names");
        fresh.stop();
        checks.note(
            back.code == 0
                and sorted(before) == ["a", "b", "c"]
                and after.status == 200
                and sorted(after.data) == ["a", "b"]
                and added.status == 200
                and sorted(seen.data) == ["a", "b", "d"],
            f"{host}: a backup restored under a running instance is what it then serves",
            f"before {before}, after {after.data}, an add {added.status}, a new instance "
            f"{seen.data} {back.err[:200]}",
        );
    } finally {
        one.stop();
    }
}

impl ends_itself(w: Work, checks: Checks, pg: Postgres, host: str, program: str) {
    proxy = Proxy(port=pg.port + 4, server_port=pg.port, mode="reply", dark=9.0, armed=False);
    proxy.start();
    env: dict[str, str] = {
        "JAC_STORE_SCHEMA": "ends_" + host,
        "JAC_STORE_ON_UNKNOWN_KEPT": "exit",
        "JAC_STORE_CONNECT_SECONDS": "1",
        "JAC_STORE_SILENCE_SECONDS": "1.2",
        "JAC_STORE_LOCK_SECONDS": "0.4",
        "JAC_STORE_STATEMENT_SECONDS": "1",
        "JAC_STORE_IDLE_SECONDS": "1",
        "JAC_STORE_TRANSACTION_SECONDS": "1.5",
        "JAC_STORE_WRITE_SECONDS": "4",
        "DATABASE_URL": pg.url("127.0.0.1", pg.port + 4),
    };
    one = instance(w, program, pg.port + 3, "ends_" + host, env);
    try {
        one.start();
        one.call("add", {"name": "before"});
        proxy.armed = True;
        lost = one.call("add", {"name": "lost"});
        time.sleep(6.0);
        one.call("names");
        code: any = None;
        try {
            code = one.process.wait(10) if one.process is not None else None;
        } except subprocess.TimeoutExpired {
            one.stop();
        }
        why = "ending the program so that it starts again" in one.said();
        one.process = None;
        again = one.start();
        after = one.call("names");
        checks.note(
            lost.status == 500
                and code == 75
                and why
                and again
                and after.data == ["before", "lost"],
            f"{host}: with on_unknown_kept = exit, the instance ends, and starts again with the "
            f"save once",
            f"exit {code}, said why: {why}, then {after.data}",
        );
    } finally {
        one.stop();
        proxy.stop();
    }
}

impl one_root(w: Work, checks: Checks, pg: Postgres, host: str, program: str) {
    schema = "roots_" + host;
    accounts = w.at(schema + "_accounts.db");
    both = [
        instance(
            w,
            program,
            pg.port + 3 + k,
            f"{schema}_{k}",
            {"JAC_STORE_SCHEMA": schema, "JAC_AUTH_PATH": accounts, "DATABASE_URL": pg.url()},
        )
        for k in range(2)
    ];
    bad: list[str] = [];
    try {
        for one in both {
            one.start();
        }
        for k in range(10) {
            token = sign_up(both[0], f"user{k}", f"pw-{k}-a1b2c3d4");
            if token == "" {
                bad.append("no sign-up");
                break;
            }
            replies: list[Reply] = [Reply(status=0, data=None), Reply(status=0, data=None)];
            def first(n: int) {
                replies[n] = both[n].call("mine", {}, token);
            }
            ts = [threading.Thread(target=first, args=(n,)) for n in range(2)];
            for t in ts {
                t.start();
            }
            for t in ts {
                t.join();
            }
            if [r.status for r in replies] != [200, 200] {
                bad.append(f"user{k}: {[r.status for r in replies]} {replies[0].data}");
            }
        }
        roots = pg.sql("app", f"select count(*), count(distinct caller) from {schema}.roots");
        checks.note(
            len(bad) == 0 and roots == "10|10",
            f"{host}: each user's first call on two instances at once makes one root, 10 times",
            f"roots and users {roots} {bad[:2]}",
        );
    } finally {
        for one in both {
            one.stop();
        }
    }
}

impl many_at_once(w: Work, checks: Checks, pg: Postgres, host: str, program: str) {
    schema = "many_" + host;
    one = instance(
        w, program, pg.port + 3, schema, {"JAC_STORE_SCHEMA": schema, "DATABASE_URL": pg.url()}
    );
    try {
        one.start();
        for i in range(20) {
            one.call("add", {"name": f"n{i}"});
        }
        want = sorted([f"n{i}" for i in range(20)]);
        wrong: list[str] = [];
        done = [0];
        turn = threading.Lock();
        def caller {
            for _ in range(4) {
                got = one.call("names");
                with turn {
                    done[0] += 1;
                    if got.status != 200 or sorted(got.data) != want {
                        wrong.append(f"{got.status} {str(got.data)[:80]}");
                    }
                }
            }
        }
        threads = [threading.Thread(target=caller) for _ in range(256)];
        for t in threads {
            t.start();
        }
        for t in threads {
            t.join();
        }
        checks.note(
            len(wrong) == 0 and done[0] == 1024,
            f"{host}: 256 calls at once on one connection, each answered right",
            f"{done[0]} calls, {len(wrong)} wrong {wrong[:2]}",
        );
    } finally {
        one.stop();
    }
}

impl hot_counter(w: Work, checks: Checks, pg: Postgres, host: str, program: str) {
    print(
        f"{host}, a hot counter for 5 s: instances, clients | calls a second, 409s, p50 ms, p99 "
        f"ms, count against successes",
    );
    for count in [2, 4, 8] {
        for clients in [10, 50, 200] {
            schema = f"hot_{host}_{count}_{clients}";
            fleet = [
                instance(
                    w,
                    program,
                    pg.port + 3 + k,
                    f"{schema}_{k}",
                    {"JAC_STORE_SCHEMA": schema, "DATABASE_URL": pg.url()},
                )
                for k in range(count)
            ];
            times: list[float] = [];
            codes: dict[int, int] = {};
            turn = threading.Lock();
            try {
                for one in fleet {
                    one.start();
                }
                fleet[0].call("hit");
                until = time.monotonic() + 5.0;
                def client(n: int) {
                    mine: list[float] = [];
                    seen: dict[int, int] = {};
                    while time.monotonic() < until {
                        began = time.perf_counter();
                        got = fleet[n % count].call("hit");
                        seen[got.status] = seen.get(got.status, 0) + 1;
                        if got.status == 200 {
                            mine.append((time.perf_counter() - began) * 1000.0);
                        }
                    }
                    with turn {
                        for ms in mine {
                            times.append(ms);
                        }
                        for (code, n_seen) in seen.items() {
                            codes[code] = codes.get(code, 0) + n_seen;
                        }
                    }
                }
                threads = [threading.Thread(target=client, args=(n,)) for n in range(clients)];
                for t in threads {
                    t.start();
                }
                for t in threads {
                    t.join();
                }
                kept = fleet[1].call("hits");
                good = codes.get(200, 0);
                total = sum(list(codes.values()));
                value = int(kept.data[0]) if kept.status == 200 and len(kept.data) == 1 else -1;
                times = sorted(times);
                p50 = times[len(times) // 2] if len(times) > 0 else 0.0;
                p99 = times[len(times) * 99 // 100] if len(times) > 0 else 0.0;
                print(
                    f"{host} | {count}, {clients} | {good / 5.0:.0f} | "
                    f"{100.0 * codes.get(409, 0) / max(1, total):.1f}% | {p50:.1f} | {p99:.1f} | "
                    f"{value} against {good + 1}",
                );
                checks.note(
                    value >= good + 1 and all([c in [200, 409] for c in codes]),
                    f"{host}: a hot counter on {count} instances with {clients} clients loses no "
                    f"count",
                    f"{codes}",
                );
            } finally {
                for one in fleet {
                    one.stop();
                }
            }
        }
    }
}

impl find_or_add(w: Work, checks: Checks, pg: Postgres, host: str, program: str) {
    schema = "find_" + host;
    both = [
        instance(
            w,
            program,
            pg.port + 3 + k,
            f"{schema}_{k}",
            {"JAC_STORE_SCHEMA": schema, "DATABASE_URL": pg.url()},
        )
        for k in range(2)
    ];
    try {
        for one in both {
            one.start();
        }
        for k in range(100) {
            gate = threading.Barrier(2);
            def adder(n: int) {
                gate.wait();
                both[n].call("add", {"name": f"key{k}"});
            }
            ts = [threading.Thread(target=adder, args=(n,)) for n in range(2)];
            for t in ts {
                t.start();
            }
            for t in ts {
                t.join();
            }
        }
        names: list[str] = both[0].call("names").data;
        twice = len([k for k in range(100) if names.count(f"key{k}") > 1]);
        missing = len([k for k in range(100) if names.count(f"key{k}") == 0]);
        print(
            f"{host} | find-or-add on one key from two instances at once, 100 runs | "
            f"{100 - twice - missing} with one node, {twice} with more, {missing} with none",
        );
        checks.note(
            missing == 0,
            f"{host}: find-or-add from two instances never leaves a key with no node",
            f"{twice} runs with more than one",
        );
    } finally {
        for one in both {
            one.stop();
        }
    }
}

impl app_tests(
    w: Work, checks: Checks, port: int, git: str, rev: str, tests: bool, bench: bool, loading: bool
) {
    pg = Postgres(w=w, port=port);
    programs = {host: installed(w, checks, host, git, rev) for host in ["native", "cpython"]};
    try {
        pg.make();
        for (host, program) in programs.items() {
            if bench {
                bench_app(w, pg, host, program);
            }
            if loading {
                hot_counter(w, checks, pg, host, program);
                find_or_add(w, checks, pg, host, program);
            }
            if not tests {
                continue;
            }
            both = [
                Instance(
                    program=program,
                    port=port + 1 + k,
                    env={
                        "JAC_WEB_DATA": w.at(f"data_{host}_{k}"),
                        "JAC_WEB_LISTEN": f"127.0.0.1:{port + 1 + k}",
                        "JAC_STORE_SCHEMA": f"app_{host}",
                        "JAC_STORE_READ_SECONDS": "20",
                        "DATABASE_URL": pg.url(),
                    },
                    log=w.at(f"{host}_{k}.log"),
                )
                for k in range(2)
            ];
            tally = Tally();
            try {
                for when in ["written", "after a restart"] {
                    for one in both {
                        ok = one.start();
                        checks.note(
                            ok,
                            f"{host}: an instance starts",
                            "" if ok else shown(one.said()[-600:], pg.password),
                        );
                    }
                    if when == "written" {
                        write_both(both, tally, checks);
                    }
                    holds(both, tally, checks, f"{host}, {when}");
                    for one in both {
                        one.stop();
                        checks.note(
                            pg.password not in one.said(), f"{host}: the log shows no password"
                        );
                    }
                }
            } finally {
                for one in both {
                    one.stop();
                }
            }
            same_app(w, checks, pg, host, program);
            unknown_save(w, checks, pg, host, program);
            restored(w, checks, pg, host, program);
            ends_itself(w, checks, pg, host, program);
            one_root(w, checks, pg, host, program);
            many_at_once(w, checks, pg, host, program);
        }
    } finally {
        pg.stop();
    }
}
