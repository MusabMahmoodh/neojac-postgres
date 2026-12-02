impl in_background(s: StoreSuite, sql: str) -> threading.Thread {
    def work {
        try {
            s.pg.sql("app", sql);
        } except RuntimeError {}
    }
    t = threading.Thread(target=work);
    t.start();
    return t;
}

impl killed(s: StoreSuite, program: str) {
    def act(schema: str) {
        with open(os.path.join(s.pg.data, "postmaster.pid")) as f {
            pid = int(f.readline().strip());
        }
        os.kill(pid, signal.SIGKILL);
        time.sleep(1.5);
        s.pg.start();
    }
    live(s, program, "killed", act);
}

impl network_cut(s: StoreSuite, program: str) {
    proxy = Proxy(port=s.port + 5, server_port=s.port, mode="none", armed=False);
    proxy.start();
    def act(schema: str) {
        time.sleep(1.5);
        proxy.stalled = True;
        time.sleep(30.0);
        proxy.stalled = False;
    }
    live(s, program, "cut_for_30_s", act, 45.0, s.port + 5);
    proxy.stop();
}

impl idle_dropped(s: StoreSuite, program: str) {
    for (after, want) in [(1.0, "quick"), (999.0, "slow")] {
        schema = f"idle{int(after)}_{name_of(program)}";
        make(s, program, schema);
        proxy = Proxy(
            port=s.port + 5, server_port=s.port, mode="none", armed=False, forget_after=2.0
        );
        proxy.start();
        got = Job(
            s=s, program=program, args=["idle", schema, str(after)], port=s.port + 5
        ).start().result();
        proxy.stop();
        note(
            s,
            program,
            got.out.endswith(f"{want}\ndone\n") and (want == "quick" or "forgot" in proxy.log),
            f"a connection that a NAT dropped while idle: reconnect_after_idle_seconds = {after:g} "
            f"is {want}",
            got.out + got.err + str(proxy.log),
        );
    }
}

impl locked_table(s: StoreSuite, program: str) {
    def act(schema: str) {
        in_background(
            s,
            f"begin; lock table {schema}.rows in access exclusive mode; select pg_sleep(4) is "
            f"null; commit",
        );
        time.sleep(4.5);
    }
    live(s, program, "a_table_locked_for_4_s", act);
}

impl long_reader(s: StoreSuite, program: str) {
    schema = f"live_long_reader_{name_of(program)}";
    def act(schema: str) {
        in_background(
            s,
            f"begin isolation level repeatable read; select count(*) from {schema}.rows; "
            "select pg_sleep(20) is null; commit",
        );
        time.sleep(1.0);
    }
    live(s, program, "long_reader", act, 25.0);
    s.pg.sql("app", f"vacuum {schema}.rows; select pg_stat_force_next_flush()");
    time.sleep(1.0);
    dead = s.pg.sql(
        "app",
        f"select n_dead_tup, n_live_tup from pg_stat_user_tables where schemaname = '{schema}' "
        "and relname = 'rows'",
    );
    note(
        s,
        program,
        dead.startswith("0|"),
        "after a long reader ends, vacuum clears what it held",
        dead,
    );
}

impl rotated(s: StoreSuite, program: str) {
    schema = f"rotate_{name_of(program)}";
    make(s, program, schema);
    other = s.pg.password + "x";
    s.pg.sql("postgres", f"create role app_b login password '{other}'; grant app to app_b");
    second = f"postgresql://app_b:{other}@127.0.0.1:{s.port}/app";
    with_b = Job(
        s=s, program=program, args=["saves", schema], port=s.port, url=second
    ).start().result();
    newer = s.pg.password + "y";
    s.pg.sql("postgres", f"alter role app password '{newer}'");
    s.pg.sql(
        "postgres",
        "select count(pg_terminate_backend(pid)) from pg_stat_activity where usename = 'app'",
    );
    stale = Job(s=s, program=program, args=["make", schema], port=s.port).start().result();
    fresh = Job(
        s=s,
        program=program,
        args=["make", schema],
        port=s.port,
        url=f"postgresql://app:{newer}@127.0.0.1:{s.port}/app",
    ).start().result();
    s.pg.sql("postgres", f"alter role app password '{s.pg.password}'");
    note(
        s,
        program,
        with_b.out == "first: 1\nmark: 1\nsecond: 2\ndone\n"
            and "password authentication failed" in stale.out
            and fresh.out == "done\n"
            and newer not in stale.out + stale.err,
        "a password is rotated with a second role: both work, and an old password is refused "
        "clearly",
        f"{with_b.out} | {stale.out} | {fresh.out}".replace(newer, "[password]").replace(
            other, "[password]"
        ),
    );
}

impl slot_left(s: StoreSuite, program: str) {
    schema = f"slot_{name_of(program)}";
    make(s, program, schema);
    size = "select pg_size_pretty(sum(size)) from pg_ls_waldir()";
    s.pg.sql("postgres", "checkpoint");
    before = s.pg.sql("postgres", size);
    s.pg.sql("postgres", "select pg_create_physical_replication_slot('left_behind', true)");
    Job(s=s, program=program, args=["adds", schema, "w", "15"], port=s.port).start().result();
    s.pg.sql("postgres", "checkpoint");
    held = s.pg.sql("postgres", size);
    s.pg.sql("postgres", "select pg_drop_replication_slot('left_behind')");
    s.pg.sql("postgres", "checkpoint");
    freed = s.pg.sql("postgres", size);
    print(
        f"WAL with a replication slot left behind: before {before}, after 15 s of saves {held}, "
        f"once it is dropped {freed}",
    );
}

impl big_graph(s: StoreSuite, program: str) {
    schema = f"big_{name_of(program)}";
    make(s, program, schema);
    began = time.monotonic();
    s.pg.sql(
        "app",
        f"insert into {schema}.rows select 'n' || g, 'n', 'Node', '{{\"v\": ' || g || '}}', '', "
        f"'', 0, 1, 1 + g / 1000 from generate_series(0, 999999) g; insert into {schema}.rows "
        f"values ('hub', 'n', 'Hub', '{{}}', '', '', 0, 1, 1000); insert into {schema}.rows select "
        f"'h' || g, 'e', 'E', '{{}}', 'hub', 'n' || g, g, 1, 1000 from generate_series(0, 99999) "
        f"g; insert into {schema}.kinds values ('Node', 1000000), ('Hub', 1), ('E', 100000); "
        f"update {schema}.meta set mark = 1000, ord = 100000; analyze {schema}.rows",
    );
    print(f"1,100,001 rows made in {time.monotonic() - began:.0f} s");
    plans: list[str] = [];
    cols = "id, kind, type, data, src, dst, ord, version";
    for (what, sql) in [
        (
            "since",
            f"select {cols} from {schema}.rows where mark > 999 and 999 >= (select mark from "
            f"{schema}.meta where id = 1) - 4096 order by mark, ord",
        ),
        ("rows", f"select {cols} from {schema}.rows where id = any(array['n5', 'n77', 'n999999'])"),
        (
            "edges",
            f"select {cols} from {schema}.rows where kind = 'e' and (src = 'n5' or dst = 'n5') "
            f"order by ord",
        ),
        ("of_type (a small type)", f"select {cols} from {schema}.rows where type = 'Hub'"),
        (
            "a changed row",
            f"update {schema}.rows r set version = r.version + 1 where r.id = 'n5' and r.version = "
            f"1",
        ),
    ] {
        plan = s.pg.sql("app", "explain " + sql);
        plans.append(f"{what}: {'index' if 'Index' in plan else 'NO INDEX'}");
        if "Seq Scan on rows" in plan {
            print(f"plan of {what}:\n{plan}");
        }
    }
    note(
        s,
        program,
        all([p.endswith(": index") for p in plans]),
        "with 1,100,001 rows, the main queries use indexes",
        "; ".join(plans),
    );
    got = Job(s=s, program=program, args=["scale", schema], port=s.port).start().result();
    print(got.out + got.err[-400:]);
    note(
        s,
        program,
        got.out.endswith("done\n"),
        "1,000,000 nodes and a node with 100,000 edges are read",
        got.out[-200:],
    );
    s.pg.sql("app", f"drop schema {schema} cascade");
}

impl failover(s: StoreSuite, program: str) {
    standby = Postgres(w=s.w, port=s.port + 6);
    os.makedirs(standby.sock);
    must(
        [s.pg.tool("pg_basebackup"), "-D", standby.data, "-R", "-X", "stream"] + [
            "-h",
            s.pg.sock,
            "-p",
            str(s.port),
            "-U",
            "super",
        ],
        env={"PGPASSWORD": s.pg.owner},
    );
    with open(os.path.join(standby.data, "postgresql.conf"), "a") as f {
        f.write(f"port = {standby.port}\nunix_socket_directories = '{standby.sock}'\n");
    }
    standby.owner = s.pg.owner;
    standby.password = s.pg.password;
    standby.start();
    s.pg.sql("postgres", "alter system set synchronous_standby_names = '*'");
    s.pg.reload();
    time.sleep(2.0);
    sync = s.pg.sql("postgres", "select sync_state from pg_stat_replication");
    proxy = Proxy(port=s.port + 5, server_port=s.port, mode="none", armed=False);
    proxy.start();
    schema = f"failover_{name_of(program)}";
    make(s, program, schema);
    time.sleep(1.0);
    job = Job(s=s, program=program, args=["live", schema, "14"], port=s.port + 5).start();
    time.sleep(3.0);
    with open(os.path.join(s.pg.data, "postmaster.pid")) as f {
        pid = int(f.readline().strip());
    }
    os.kill(pid, signal.SIGKILL);
    must([s.pg.tool("pg_ctl"), "-D", standby.data, "promote", "-w"]);
    proxy.server_port = standby.port;
    out = job.result().out;
    proxy.stop();
    saved = [line[6:] for line in out.split("\n") if line.startswith("saved ")];
    unsaved = [line.split(" ")[1] for line in out.split("\n") if line.startswith("unsaved ")];
    kept = {i: True for i in standby.sql("app", f"select id from {schema}.rows").split("\n")};
    lost = [i for i in saved if i not in kept];
    note(
        s,
        program,
        sync == "sync"
            and len(lost) == 0
            and not any([i in kept for i in unsaved])
            and out.endswith("recovered\ndone\n"),
        "failover to a synchronous standby loses no save that was confirmed",
        f"replication {sync}, {len(saved)} saved, {len(lost)} lost, {len(unsaved)} not saved, "
        f"{out[-120:]}",
    );
    standby.stop();
    s.pg.start();
    s.pg.sql("postgres", "alter system reset synchronous_standby_names");
    s.pg.reload();
}

impl disk_full(s: StoreSuite, program: str) {
    small = s.w.at("small");
    os.makedirs(small);
    if run(["sudo", "-n", "mount", "-t", "tmpfs", "-o", "size=4m", "tmpfs", small]).code != 0 {
        print("not run: a full disk (it needs sudo to mount a small file system)");
        return;
    }
    try {
        run(["sudo", "-n", "chown", f"{os.getuid()}:{os.getgid()}", small]);
        os.makedirs(os.path.join(small, "space"));
        schema = f"full_{name_of(program)}";
        s.pg.sql(
            "postgres",
            f"create tablespace small location '{small}/space'; grant create on tablespace small "
            f"to app",
        );
        s.pg.sql("postgres", "alter role app set default_tablespace = small");
        make(s, program, schema);
        make(s, program, f"live_disk_full_{name_of(program)}");
        filler = os.path.join(small, "filler");
        run(["sh", "-c", f"dd if=/dev/zero of={filler} bs=64k 2>/dev/null; true"]);
        def act(schema: str) {
            time.sleep(2.0);
            os.remove(filler);
        }
        live(s, program, "disk_full", act, 9.0);
        s.pg.sql(
            "app",
            f"drop schema if exists live_disk_full_{name_of(program)} cascade; drop schema if "
            f"exists {schema} cascade",
        );
    } finally {
        s.pg.sql("postgres", "alter role app reset default_tablespace");
        try {
            s.pg.sql("postgres", "drop tablespace small");
        } except RuntimeError {}
        run(["sudo", "-n", "umount", small]);
    }
}

impl long_writers(s: StoreSuite, program: str) {
    schema = f"ten_minutes_{name_of(program)}";
    make(s, program, schema);
    seconds = os.environ.get("LONG_SECONDS", "600");
    readers = [
        Job(
            s=s,
            program=program,
            args=["follow", schema, "999999999", str(float(seconds) + 30.0)],
            port=s.port,
            limit=float(seconds) + 120.0,
        ).start()
        for _ in range(2)
    ];
    writers = [
        Job(
            s=s,
            program=program,
            args=["adds", schema, f"w{k}", seconds],
            port=s.port,
            limit=float(seconds) + 120.0,
        ).start()
        for k in range(8)
    ];
    saves = sum([
        int(one.result().out.split(" ")[1])
        for one in writers
        if one.result().out.startswith("saves ")
    ]);
    kept = sorted([
        i
        for i in s.pg.sql("app", f"select id from {schema}.rows").split("\n")
        if i != ""
    ]);
    seen = [r.result().out for r in readers];
    whole = "saw " + ",".join(kept) + "\n";
    note(
        s,
        program,
        len(kept) == saves and all([out == whole for out in seen]),
        f"8 writers for {seconds} s: every save is kept, and two readers see each one",
        f"{saves} saves, {len(kept)} rows, readers {[out == whole for out in seen]}",
    );
}

impl fleet(w: Work, checks: Checks, port: int, program: str) {
    disk = os.environ.get("DISK", "");
    if disk == "" {
        print("not run: saves a second on a disk (set DISK to a directory on one)");
        return;
    }
    place = Work(neojac=w.neojac, pgbin=w.pgbin, dir=disk, repo=w.repo);
    os.mkdir(disk);
    authority(place, "ca");
    certificate(place, "good", "DNS:localhost,IP:127.0.0.1");
    pg = Postgres(w=place, port=port + 7, tls=True);
    pg.make();
    pg.sql("postgres", "alter system set max_wal_size = '64MB'");
    pg.reload();
    print("saves a second, 8 instances, TLS on, Postgres on a disk:");
    try {
        for ms in [0.5, 2.0, 20.0] {
            proxy = Proxy(
                port=port + 8, server_port=pg.port, mode="none", armed=False, delay=ms / 2000.0
            );
            proxy.start();
            schema = f"fleet_{int(ms * 10)}";
            run(
                [program, "make", schema],
                env={"DATABASE_URL": pg.url("127.0.0.1"), "PROBE_TLS": "off"},
            );
            jobs: list[Ran] = [];
            turn = threading.Lock();
            def one(k: int) {
                got = run(
                    [program, "adds", schema, f"w{k}", "10"],
                    env={
                        "DATABASE_URL": pg.url("localhost", port + 8),
                        "PROBE_TLS": "verify",
                        "PROBE_CA": place.at("ca.crt"),
                    },
                    limit=60.0,
                );
                with turn {
                    jobs.append(got);
                }
            }
            ts = [threading.Thread(target=one, args=(k,)) for k in range(8)];
            for t in ts {
                t.start();
            }
            for t in ts {
                t.join();
            }
            proxy.stop();
            saves = sum([int(j.out.split(" ")[1]) for j in jobs if j.out.startswith("saves ")]);
            fails = sum([int(j.out.split(" ")[3]) for j in jobs if j.out.startswith("saves ")]);
            print(
                f"  {ms:g} ms each round trip: {saves / 10.0:.0f} saves a second, {fails} failed"
            );
            checks.note(
                len(jobs) == 8 and saves > 0,
                f"8 instances save over TLS to a disk at {ms:g} ms",
                f"{saves / 10.0:.0f}/s",
            );
        }
    } finally {
        pg.stop();
    }
}

impl ops_tests(w: Work, checks: Checks, port: int) {
    s = prepared(w, checks, port);
    program = s.programs[0];
    only = os.environ.get("ONLY", "");
    try {
        s.pg.make();
        for (name, step) in [
            ("killed", killed),
            ("cut", network_cut),
            ("idle", idle_dropped),
            ("locked", locked_table),
            ("reader", long_reader),
            ("rotated", rotated),
            ("slot", slot_left),
            ("big", big_graph),
            ("full", disk_full),
            ("long", long_writers),
            ("failover", failover),
        ] {
            if only in ["", name] {
                step(s, program);
            }
        }
    } finally {
        s.pg.stop();
    }
    if only in ["", "fleet"] {
        fleet(w, checks, port, program);
    }
}
