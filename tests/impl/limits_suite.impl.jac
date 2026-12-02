impl limits_library(w: Work) {
    release = shipped(w);
    w.library("pgclient");
    shutil.copytree(os.path.join(w.repo, "pglimits"), w.at("pglimitslib"));
    write_file(
        os.path.join(w.at("pglimitslib"), "jac.toml"),
        "[project]\n"
        "name = \"pglimitslib\"\n"
        "kind = \"library\"\n\n"
        "[packages]\n"
        "pgclient = { path = \"../pgclient\" }\n",
    );
    shutil.copytree(
        os.path.join(release, "abstractions", "limits", "memory_limits"), w.at("memlimitslib")
    );
    write_file(
        os.path.join(w.at("memlimitslib"), "jac.toml"),
        "[project]\nname = \"memlimitslib\"\nkind = \"library\"\n",
    );
    shutil.copytree("limits_probe", w.at("limits_probe"));
}

impl await_path(path: str, seconds: float) -> bool {
    began = time.monotonic();
    while not os.path.exists(path) {
        if time.monotonic() - began > seconds {
            return False;
        }
        time.sleep(0.05);
    }
    return True;
}

impl merged(more: dict[str, str]) -> dict[str, str] {
    whole: dict[str, str] = dict(os.environ);
    for (k, v) in more.items() {
        whole[k] = v;
    }
    return whole;
}

impl limits_tests(w: Work, checks: Checks, port: int) {
    limits_library(w);
    for space in ["nat", "py"] {
        got = run([w.neojac, "check", "--space", space], cwd=w.at("limits_probe"));
        checks.note(got.code == 0, f"the limits probe checks for the space {space}", got.err[:600]);
    }
    programs = [w.build(w.at("limits_probe"), app) for app in ["limitsnative", "limitspython"]];
    pg = Postgres(w=w, port=port);
    pg.make();
    env = {"DATABASE_URL": pg.url()};
    try {
        for program in programs {
            name = os.path.basename(program)[:12];
            schema = "lim_" + name.replace("-", "_");
            want = "sequence 0 0 0 W W 0 0 0";
            mine = run([program, "memory", "-", "sequence"]).out.strip();
            theirs = run([program, "pg", schema, "sequence"], env=env).out.strip().split("\n");
            checks.note(
                mine == want and theirs[0] == want,
                f"{name}: pglimits answers as memory_limits does, use by use",
                f"memory: {mine}; pg: {theirs}",
            );
            checks.note(
                len(theirs) == 2 and theirs[1] == "no uses W",
                f"{name}: a limit of no uses refuses each one",
                str(theirs),
            );
            for (kind, total) in [("pg", 10), ("memory", 20)] {
                both = [
                    subprocess.Popen(
                        [program, kind, schema, "many", "20", "10", "k-" + name],
                        env=merged(env),
                        stdout=subprocess.PIPE,
                        stderr=subprocess.PIPE,
                        text=True,
                    )
                    for _ in range(2)
                ];
                said = [p.communicate(timeout=120)[0].strip() for p in both];
                allowed = sum([int(s.split(" ")[1]) for s in said if s.startswith("allowed ")]);
                checks.note(
                    allowed == total,
                    f"{name}: two processes asking at once, {kind}: {total} of 40 allowed with a "
                    f"limit of 10",
                    str(said),
                );
            }
            for (way, waited, done) in [("refuse", "5", "refused"), ("allow", "0", "allowed")] {
                flag = w.at(f"flag-{name}-{way}");
                p = subprocess.Popen(
                    [program, "pg", schema, "outage", flag],
                    env=merged({"DATABASE_URL": pg.url(), "PROBE_WHEN_DOWN": way}),
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                    text=True,
                );
                ready = await_path(flag + ".ready", 60.0);
                pg.stop("immediate");
                write_file(flag + ".down", "1");
                asked = await_path(flag + ".asked", 20.0);
                pg.start();
                write_file(flag + ".up", "1");
                (out, err) = p.communicate(timeout=60);
                every = out.strip().split("\n");
                lines = [l for l in every if not l.startswith("pglimits: ")];
                told = [
                    l
                    for l in every
                    if l.startswith(
                        "pglimits: the limits could not be counted, so each use is " + done
                    )
                ];
                ok = ready
                    and len(told) == 1
                    and asked
                    and len(lines) == 3
                    and lines[0] == "before 0"
                    and lines[1].startswith(f"down {waited} in ")
                    and int(lines[1].split(" ")[3]) <= 5
                    and lines[2] == "after 0";
                checks.note(
                    ok,
                    f"{name}: with Postgres down, each use is {done} within its time limit, and "
                    f"counted again once it is back",
                    str(every) + " " + err[-300:],
                );
            }
            kept = pg.sql("app", f"select count(*) from {schema}.uses");
            checks.note(
                int(kept.strip()) >= 3, f"{name}: the uses are kept in Postgres", kept.strip()
            );
        }
    } finally {
        pg.stop();
    }
}
