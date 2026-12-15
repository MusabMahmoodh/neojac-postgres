impl shipped(w: Work) -> str {
    os.makedirs(w.at("hello"), exist_ok=True);
    with open(os.path.join(w.at("hello"), "main.jac"), "w") as f {
        f.write("with entry {\n    print(1);\n}\n");
    }
    run([w.neojac, "check", "main.jac"], cwd=w.at("hello"));
    cache = os.path.join(os.environ["NEOJAC_STORE_DIR"], "carried");
    for name in sorted(os.listdir(cache)) {
        if os.path.isdir(os.path.join(cache, name, "abstractions", "store", "sqlite")) {
            return os.path.join(cache, name);
        }
    }
    raise RuntimeError("the release's own plugins were not found in NEOJAC_STORE_DIR");
}

impl prepared(w: Work, checks: Checks, port: int) -> StoreSuite {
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
    return s;
}

impl store_bench(w: Work, checks: Checks, port: int) {
    s = prepared(w, checks, port);
    try {
        s.pg.make();
        bench_store(s.pg, s.programs, w.at("bench"));
    } finally {
        s.pg.stop();
    }
}

impl store_tests(w: Work, checks: Checks, port: int) {
    s = prepared(w, checks, port);
    try {
        s.pg.make();
        only = os.environ.get("ONLY", "");
        if only != "" {
            print("only:", only);
        }
        if only in ["", "same"] {
            s.same_replies();
        }
        if only in ["", "broken"] {
            all_broken(s);
        }
        if only in ["", "races"] {
            races(s);
        }
        if only in ["", "faults"] {
            faults(s);
        }
        if only == "" {
            through_bouncer(s);
        }
    } finally {
        s.pg.stop();
    }
}

impl all_broken(s: StoreSuite) {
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
        "dark_lost", "before", f"first: {MAYBE}\nmark: 0\nsecond: 1\ndone\n", "second|1|1", 6.0, "4"
    );
}

impl through_bouncer(s: StoreSuite) {
    program = os.environ.get("PGBOUNCER", "");
    if program == "" {
        print("not run: PgBouncer (set PGBOUNCER to its program)");
        return;
    }
    port = s.port + 2;
    with open(s.w.at("users.txt"), "w") as f {
        f.write(f"\"app\" \"{s.pg.password}\"\n");
    }
    with open(s.w.at("bouncer.ini"), "w") as f {
        f.write(
            f"[databases]\n"
            f"app = host=127.0.0.1 port={s.port}\n\n"
            f"[pgbouncer]\n"
            f"listen_addr = 127.0.0.1\n"
            f"listen_port = {port}\n"
            f"unix_socket_dir =\n"
            f"auth_type = scram-sha-256\n"
            f"auth_file = {s.w.at('users.txt')}\n"
            "pool_mode = transaction\ndefault_pool_size = 2\nmax_client_conn = 100\n",
        );
    }
    with open(s.w.at("bouncer.log"), "w") as log {
        bouncer = subprocess.Popen(
            [program, s.w.at("bouncer.ini")], stdout=log, stderr=log, stdin=subprocess.DEVNULL
        );
        try {
            for _ in range(50) {
                if not free(port) {
                    break;
                }
                time.sleep(0.1);
            }
            s.front = port;
            s.tag = "_bouncer";
            all_broken(s);
            races(s);
            for _ in range(4) {
                left = s.pg.ask_app(port, "show transaction_timeout");
                s.checks.note(
                    left == "0", "a limit does not stay on PgBouncer's server connection", left
                );
            }
            print(run([program, "--version"]).out.split("\n")[0]);
        } finally {
            bouncer.send_signal(signal.SIGQUIT);
            bouncer.wait(20);
            s.front = s.port;
            s.tag = "";
        }
    }
}
