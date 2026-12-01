impl StoreSuite.postinit {
    self.pg = Postgres(w=self.w, port=self.port, tls=True);
    self.programs = [];
}

impl StoreSuite.plain(port: int) -> dict[str, str] {
    return {"DATABASE_URL": self.pg.url("127.0.0.1", port)};
}

impl StoreSuite.kept(schema: str) -> str {
    return self.pg.sql(
        "app",
        f"select (select coalesce(string_agg(id, ',' order by id), '-') from {schema}.rows), "
        f"(select mark from {schema}.meta), (select count(*) from {schema}.writes)",
    );
}

impl StoreSuite.same_replies {
    for program in self.programs {
        name = os.path.basename(program)[:11];
        replies: list[str] = [];
        for (kind, place) in [("sqlite", self.w.at(name + ".db")), ("pg", name)] {
            got = run(
                [program, kind, place],
                env={
                    "DATABASE_URL": self.pg.url("localhost") + "?sslmode=verify-full",
                    "PROBE_CA": self.w.at("ca.crt"),
                },
                limit=240.0,
            );
            lines = len(got.out.split("\n")) - 1;
            self.checks.note(
                got.out.endswith("\ndone\n") and self.pg.password not in got.out + got.err,
                f"{name} on {kind} finished",
                f"{lines} lines in {got.took:.1f} s {shown(got.err, self.pg.password)}",
            );
            replies.append(got.out);
        }
        self.checks.note(
            len(replies[0]) > 1000 and replies[0] == replies[1], f"{name}: the same replies"
        );
        if replies[0] != replies[1] {
            for (a, b) in zip(replies[0].split("\n"), replies[1].split("\n")) {
                if a != b {
                    print("sqlite:", a[:300]);
                    print("pg:    ", b[:300]);
                    break;
                }
            }
        }
    }
}

impl StoreSuite.broken(
    what: str, mode: str, want: str, kept: str, dark: float = 0.0, pause: str = "0"
) {
    for program in self.programs {
        name = os.path.basename(program)[:11];
        schema = f"{what}_{name}";
        made = run([program, "make", schema], env=self.plain(self.port));
        proxy = Proxy(port=self.port + 1, server_port=self.port, mode=mode, dark=dark);
        proxy.start();
        got = run([program, "saves", schema, pause], env=self.plain(self.port + 1), limit=60.0);
        proxy.stop();
        proof = {"hold": "held", "reply": "dropped"}.get(mode, "cut");
        there = self.kept(schema) if made.code == 0 else "no schema";
        ok = got.out == want and there == kept and proof in proxy.log;
        self.checks.note(
            ok,
            f"{what} ({name})",
            shown(got.err, self.pg.password)
                if ok
                else shown(
                    f"{got.out} kept: {there} proxy: {proxy.log} {got.err}", self.pg.password
                ),
        );
    }
}

impl shipped(w: Work) -> str {
    os.makedirs(w.at("hello"));
    with open(os.path.join(w.at("hello"), "main.jac"), "w") as f {
        f.write("with entry {\n    print(1);\n}\n");
    }
    run([w.neojac, "check", "main.jac"], cwd=w.at("hello"));
    cache = os.path.join(os.environ["NEOJAC_CACHE_DIR"], "store");
    for name in sorted(os.listdir(cache)) {
        if os.path.isdir(os.path.join(cache, name, "abstractions", "store", "sqlite")) {
            return os.path.join(cache, name);
        }
    }
    raise RuntimeError("the release's own plugins were not found in NEOJAC_CACHE_DIR");
}

impl store_tests(w: Work, checks: Checks, port: int) {
    s = StoreSuite(w=w, checks=checks, port=port);
    release = shipped(w);
    w.library("pgstorelib");
    shutil.copytree(os.path.join(release, "abstractions", "store", "sqlite"), w.at("sqlitelib"));
    with open(os.path.join(w.at("sqlitelib"), "jac.toml"), "w") as f {
        f.write(
            "[project]\nname = \"sqlitelib\"\nkind = \"library\"\n\n[packages]\n"
            f"sqlfile = {{ path = \"{release}/libraries/sqlfile\" }}\n",
        );
    }
    shutil.copytree("store_probe", w.at("store_probe"));
    for space in ["nat", "py"] {
        got = run([w.neojac, "check", "--space", space], cwd=w.at("store_probe"));
        checks.note(got.code == 0, f"the store checks for the space {space}", got.err[:600]);
    }
    s.programs = [w.build(w.at("store_probe"), app) for app in ["storenative", "storepython"]];
    authority(w, "ca");
    certificate(w, "good", "DNS:localhost");
    try {
        s.pg.make();
        s.same_replies();
        for mode in ["begun", "before", "part", "reply", "hold"] {
            s.broken("cut_" + mode, mode, SAVED, BOTH);
        }
        s.broken(
            "dark_kept",
            "reply",
            f"first: {MAYBE}\nmark: {STOPPED}\nsecond: {STOPPED}\ndone\n",
            "first|1|1",
            6.0,
            "4",
        );
        s.broken(
            "dark_lost",
            "before",
            f"first: {MAYBE}\nmark: 0\nsecond: 1\ndone\n",
            "second|1|1",
            6.0,
            "4",
        );
    } finally {
        s.pg.stop();
    }
}
