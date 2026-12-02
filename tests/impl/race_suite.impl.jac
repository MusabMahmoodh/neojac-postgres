impl Job.postinit {
    self.got = None;
    self.thread = threading.Thread(target=self.work, daemon=True);
}

impl Job.work {
    env = self.s.plain(self.port);
    if self.url != "" {
        env["DATABASE_URL"] = self.url;
    }
    self.got = run([self.program] + self.args, env=env, limit=self.limit);
}

impl Job.start -> Job {
    self.thread.start();
    return self;
}

impl Job.result -> Ran {
    self.thread.join(self.limit + 10.0);
    got = self.got;
    return got if got is not None else Ran(code=-1, out="", err="no result", took=0.0);
}

impl name_of(program: str) -> str {
    return os.path.basename(program)[:11];
}

impl make(s: StoreSuite, program: str, schema: str) {
    Job(s=s, program=program, args=["make", schema], port=s.port).start().result();
}

impl note(s: StoreSuite, program: str, ok: bool, what: str, detail: str) {
    s.checks.note(ok, f"{what} ({name_of(program)}{s.tag})", shown(detail, s.pg.password));
}

impl in_order(s: StoreSuite, program: str) {
    schema = f"order_{name_of(program)}{s.tag}";
    make(s, program, schema);
    proxy = Proxy(port=s.port + 1, server_port=s.front, mode="late");
    proxy.start();
    reader = Job(s=s, program=program, args=["follow", schema, "2", "6"], port=s.front).start();
    time.sleep(1.0);
    late = Job(s=s, program=program, args=["add", schema, "late", "1"], port=s.port + 1).start();
    time.sleep(1.2);
    quick = Job(s=s, program=program, args=["add", schema, "quick", "1"], port=s.front).start();
    out = reader.result().out + late.result().out + quick.result().out;
    proxy.stop();
    note(
        s,
        program,
        out.startswith("saw late-0,quick-0\n") and "late" in proxy.log,
        "a reader misses no save when the first one's COMMIT is late",
        out,
    );
}

impl many_writers(s: StoreSuite, program: str) {
    for count in [2, 4, 8] {
        schema = f"many{count}_{name_of(program)}{s.tag}";
        make(s, program, schema);
        each = 160 // count;
        readers = [
            Job(
                s=s, program=program, args=["follow", schema, str(each * count), "60"], port=s.front
            ).start()
            for _ in range(2)
        ];
        writers = [
            Job(
                s=s, program=program, args=["add", schema, f"w{k}", str(each)], port=s.front
            ).start()
            for k in range(count)
        ];
        marks: list[int] = [];
        for w in writers {
            for line in w.result().out.split("\n") {
                if line.startswith("mark ") {
                    marks.append(int(line[5:]));
                }
            }
        }
        whole = sorted([f"w{k}-{i}" for k in range(count) for i in range(each)]);
        seen = [r.result().out == f"saw {','.join(whole)}\n" for r in readers];
        note(
            s,
            program,
            sorted(marks) == list(range(1, each * count + 1)) and all(seen),
            f"{count} writers: marks with no gap, and two readers see every save",
            f"{len(marks)} marks, readers {seen}",
        );
        schema = f"same{count}_{name_of(program)}{s.tag}";
        make(s, program, schema);
        writers = [
            Job(s=s, program=program, args=["bump", schema, str(each)], port=s.front).start()
            for _ in range(count)
        ];
        won = sum([
            int(w.result().out.split(" ")[1]) if w.result().out.startswith("won ") else -10000
            for w in writers
        ]);
        version = s.pg.sql("app", f"select version from {schema}.rows where id = 'one'");
        note(
            s,
            program,
            won > 0 and version == str(won + 1),
            f"{count} writers of one row: each save that won is one version",
            f"{won} won of {each * count}, version {version}",
        );
    }
}

impl one_moment(s: StoreSuite, program: str) {
    for kind in ["since", "rows"] {
        schema = f"torn_{kind}_{name_of(program)}{s.tag}";
        make(s, program, schema);
        writer = Job(s=s, program=program, args=["swap", schema, "6"], port=s.front).start();
        readers = [
            Job(s=s, program=program, args=["torn", schema, kind, "6"], port=s.front).start()
            for _ in range(3)
        ];
        outs = [r.result().out.strip() for r in readers];
        wrote = writer.result().out.strip();
        ok = all([o.startswith("torn 0 of ") and int(o.split(" ")[3]) > 50 for o in outs]);
        note(s, program, ok, f"{kind} is of one moment", f"{outs}, {wrote}");
    }
}

impl starts(s: StoreSuite, program: str) {
    bad: list[str] = [];
    for again in range(5) {
        schema = f"starts{again}_{name_of(program)}{s.tag}";
        jobs = [
            Job(s=s, program=program, args=["make", schema], port=s.front).start()
            for _ in range(20)
        ];
        bad += [out for out in [j.result().out for j in jobs] if out != "done\n"];
        rows = s.pg.sql("app", f"select count(*), min(layout) from {schema}.meta");
        if rows != "1|1" {
            bad.append(f"meta holds {rows}");
        }
    }
    note(
        s,
        program,
        len(bad) == 0,
        "20 start at once on an empty database, 5 times",
        f"{len(bad)} went wrong {''.join(bad)[:300]}",
    );
}

impl token_kept(s: StoreSuite, program: str) {
    schema = f"token_{name_of(program)}{s.tag}";
    make(s, program, schema);
    proxy = Proxy(port=s.port + 1, server_port=s.front, mode="reply", dark=2.5);
    proxy.start();
    first = Job(s=s, program=program, args=["saves", schema], port=s.port + 1).start();
    for _ in range(100) {
        if "dropped" in proxy.log {
            break;
        }
        time.sleep(0.05);
    }
    other = Job(s=s, program=program, args=["add", schema, "other", "150"], port=s.front).start();
    out = first.result().out;
    added = other.result().out.count("mark ");
    proxy.stop();
    note(
        s,
        program,
        out.startswith("first: 1\n") and out.endswith("done\n") and added == 150,
        "a save is still found by its token after 150 others",
        f"{out} {added} others",
    );
}

impl frozen_read(s: StoreSuite, program: str) {
    schema = f"frozen_{name_of(program)}{s.tag}";
    make(s, program, schema);
    proxy = Proxy(port=s.port + 1, server_port=s.front, mode="mute", armed=False);
    proxy.start();
    got = Job(s=s, program=program, args=["edges", schema], port=s.port + 1).start().result();
    proxy.stop();
    note(
        s,
        program,
        got.out == "edges: 0\ndone\n" and got.took < 4.0 and "muted" in proxy.log,
        "a small read on a frozen connection is tried again on a new one",
        f"{got.out} {got.took:.1f} s {proxy.log}",
    );
}

impl waits_to_start(s: StoreSuite, program: str) {
    schema = f"waits_{name_of(program)}{s.tag}";
    def hold {
        s.pg.sql(
            "app",
            f"begin; select pg_advisory_xact_lock(hashtextextended('pgstore {schema}', 0)) is "
            f"null; "
            "select pg_sleep(2.5) is null; commit",
        );
    }
    holder = threading.Thread(target=hold);
    holder.start();
    time.sleep(0.7);
    got = Job(s=s, program=program, args=["make", schema], port=s.front).start().result();
    holder.join();
    note(
        s,
        program,
        got.out == "done\n" and got.took > 1.3,
        "a start waits for another one's tables, past the silence limit",
        f"{got.out} {got.took:.1f} s",
    );
}

impl ahead(s: StoreSuite, program: str) {
    schema = f"ahead_{name_of(program)}{s.tag}";
    make(s, program, schema);
    got = Job(s=s, program=program, args=["ahead", schema], port=s.front).start().result();
    note(
        s,
        program,
        got.out == "ahead True False\ndone\n",
        "a store behind its reader (a restore, a failover) makes it read all again",
        got.out + got.err,
    );
}

impl races(s: StoreSuite) {
    for program in s.programs {
        in_order(s, program);
        many_writers(s, program);
        one_moment(s, program);
        starts(s, program);
        token_kept(s, program);
        frozen_read(s, program);
        waits_to_start(s, program);
        ahead(s, program);
    }
}

impl refused_starts(s: StoreSuite, program: str) {
    n = name_of(program);
    for (what, schema, sql, want) in [
        (
            "a newer layout is refused",
            f"newer_{n}",
            "update {s}.meta set layout = 2",
            "newer pgstore",
        ),
        (
            "an empty meta table is refused",
            f"empty_{n}",
            "delete from {s}.meta",
            "meta table is empty",
        ),
    ] {
        make(s, program, schema);
        s.pg.sql("app", sql.replace("{s}", schema));
        out = Job(s=s, program=program, args=["make", schema], port=s.port).start().result().out;
        note(s, program, out.startswith("DataError: ") and want in out, what, out);
    }
    taken = f"taken_{n}";
    s.pg.sql("app", f"create schema {taken} authorization app; create table {taken}.rows (n int)");
    out = Job(s=s, program=program, args=["make", taken], port=s.port).start().result().out;
    left = s.pg.sql("app", f"select count(*) from pg_tables where schemaname = '{taken}'");
    note(
        s,
        program,
        out.startswith("DataError: ") and left == "1",
        "a layout that can't be made is not half made",
        f"{out} {left} table",
    );
    cut = f"cutmake_{n}";
    proxy = Proxy(port=s.port + 1, server_port=s.port, mode="before");
    proxy.start();
    out = Job(s=s, program=program, args=["make", cut], port=s.port + 1).start().result().out;
    proxy.stop();
    again = Job(s=s, program=program, args=["make", cut], port=s.port).start().result().out;
    note(
        s,
        program,
        out.startswith("DataError: ") and again == "done\n" and "cut" in proxy.log,
        "a layout whose COMMIT was cut is made by the next start",
        out + again,
    );
    for bad in ["", "A", "a-b", "1a", "pg_x", "a\"; drop schema x; --", "a" * 64, "café"] {
        out = Job(s=s, program=program, args=["make", bad], port=s.port).start().result().out;
        note(
            s, program, out.startswith("DataError: the setting schema"), f"schema {bad[:20]!r}", out
        );
    }
    other = f"postgresql://limited:{s.pg.password}@127.0.0.1:{s.port}/app";
    given = f"given_{n}";
    make(s, program, given);
    s.pg.sql(
        "app",
        f"grant usage on schema {given} to limited; grant select, insert, update, delete on all "
        f"tables in schema {given} to limited",
    );
    out = Job(
        s=s, program=program, args=["saves", given], port=s.port, url=other
    ).start().result().out;
    note(
        s,
        program,
        out == "first: 1\nmark: 1\nsecond: 2\ndone\n",
        "a role with rows' rights alone",
        out,
    );
    out = Job(
        s=s, program=program, args=["make", f"never_{n}"], port=s.port, url=other
    ).start().result().out;
    note(
        s,
        program,
        out.startswith("DataError: ") and "permission denied" in out,
        "a role that may not make the schema is told so",
        out,
    );
}

impl live(
    s: StoreSuite,
    program: str,
    what: str,
    act: Callable[[str], None],
    seconds: float = 9.0,
    port: int = 0,
    longest: float = 6.5,
) {
    schema = f"live_{what}_{name_of(program)}";
    make(s, program, schema);
    job = Job(
        s=s, program=program, args=["live", schema, str(seconds)], port=port if port > 0 else s.port
    ).start();
    time.sleep(1.5);
    act(schema);
    out = job.result().out;
    saved: list[str] = [];
    unsaved: list[str] = [];
    unknown = 0;
    last = "";
    for line in out.split("\n") {
        (word, _sp, rest) = line.partition(" ");
        if word == "saved" {
            saved.append(rest);
        } elif word == "unsaved" {
            unsaved.append(rest.split(" ")[0]);
        } elif word == "unknown" {
            unknown += 1;
        } elif word == "longest" {
            last = rest;
        }
    }
    held = s.pg.sql("app", f"select id from {schema}.rows").split("\n");
    kept = {i: True for i in held};
    ok = all([i in kept for i in saved])
        and not any([i in kept for i in unsaved])
        and len(saved) > 5
        and out.endswith("recovered\ndone\n")
        and last != ""
        and float(last) < longest;
    note(
        s,
        program,
        ok,
        f"{what}: what it said of each save is true, and it recovers by itself",
        f"{len(saved)} saved, {len(unsaved)} not, {unknown} unknown, longest call {last} s"
            + ("" if ok else " " + out[-300:]),
    );
}

impl backends(s: StoreSuite) -> list[int] {
    out = s.pg.sql(
        "postgres",
        "select pid from pg_stat_activity where usename = 'app' and backend_type = 'client backend'",
    );
    return [int(p) for p in out.split("\n") if p != ""];
}

impl faults(s: StoreSuite) {
    s.pg.sql("postgres", f"create role limited login password '{s.pg.password}'");
    for program in s.programs {
        refused_starts(s, program);
        def restart(schema: str) {
            s.pg.stop("immediate");
            time.sleep(1.5);
            s.pg.start();
        }
        def hang(schema: str) {
            held = backends(s);
            for pid in held {
                os.kill(pid, signal.SIGSTOP);
            }
            time.sleep(3.0);
            for pid in held {
                os.kill(pid, signal.SIGCONT);
            }
        }
        def ended(schema: str) {
            for _ in range(3) {
                s.pg.sql(
                    "postgres",
                    "select count(pg_terminate_backend(pid)) from pg_stat_activity where usename = "
                    "'app'",
                );
                time.sleep(0.7);
            }
        }
        def read_only(schema: str) {
            s.pg.sql("postgres", "alter system set default_transaction_read_only = on");
            s.pg.reload();
            time.sleep(1.0);
            s.pg.sql(
                "postgres",
                "set default_transaction_read_only = off; alter system reset "
                "default_transaction_read_only",
            );
            s.pg.reload();
        }
        def full(schema: str) {
            s.pg.sql("postgres", "alter role app connection limit 0");
            s.pg.sql(
                "postgres",
                "select count(pg_terminate_backend(pid)) from pg_stat_activity where usename = "
                "'app'",
            );
            time.sleep(1.5);
            s.pg.sql("postgres", "alter role app connection limit -1");
        }
        live(s, program, "restart", restart);
        live(s, program, "hang", hang);
        live(s, program, "ended", ended);
        live(s, program, "read_only", read_only);
        live(s, program, "full", full);
        schema = f"large_{name_of(program)}";
        make(s, program, schema);
        got = Job(
            s=s, program=program, args=["large", schema, "100000"], port=s.port
        ).start().result();
        note(
            s,
            program,
            got.out == "saved 1\nbehind None\nheld 99999\nremoved 4099\nleft 1\ndone\n",
            "100,000 rows saved, read after falling behind, and removed, past the short limit",
            got.out + got.err,
        );
    }
}
