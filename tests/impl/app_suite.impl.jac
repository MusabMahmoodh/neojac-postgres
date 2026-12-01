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

impl Instance.call(function: str, args: dict[str, any] = {}) -> Reply {
    request = urllib.request.Request(
        f"http://127.0.0.1:{self.port}/__jac/call/web/api/{function}",
        data=json.dumps({"args": args}).encode("utf-8"),
        headers={"Content-Type": "application/json"},
    );
    try {
        with urllib.request.urlopen(request, timeout=60.0) as got {
            whole: dict[str, any] = json.loads(got.read().decode("utf-8"));
            return Reply(status=200, data=whole["data"]);
        }
    } except urllib.error.HTTPError as e {
        return Reply(status=e.code, data=e.read().decode("utf-8", "replace")[:200]);
    }
}

impl Tally.note(function: str, name: str, got: Reply) {
    with self.turn {
        key = f"{function} {got.status}";
        self.replies[key] = self.replies.get(key, 0) + 1;
        if got.status == 200 and function == "add" {
            self.names.append(name);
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
        checks.note(
            sorted(names) == sorted(tally.names),
            f"{when}: every add that succeeded is there once, and no other",
            f"{len(names)} of {len(tally.names)}",
        );
        hits = one.call("hits");
        checks.note(
            hits.status == 200 and hits.data == [tally.hits],
            f"{when}: no count was lost",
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
        "each call was kept or refused whole",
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
            "[store.pgstore]\ntls = \"off\"\nconnect_seconds = 6\n",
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

impl app_tests(w: Work, checks: Checks, port: int, git: str, rev: str) {
    pg = Postgres(w=w, port=port);
    programs = {host: installed(w, checks, host, git, rev) for host in ["native", "cpython"]};
    try {
        pg.make();
        for (host, program) in programs.items() {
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
        }
    } finally {
        pg.stop();
    }
}
