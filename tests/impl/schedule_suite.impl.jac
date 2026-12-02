impl started(program: str, schema: str, step: str, seconds: str, env: dict[str, str]) -> any {
    whole: dict[str, str] = dict(os.environ);
    for (k, v) in env.items() {
        whole[k] = v;
    }
    return subprocess.Popen(
        [program, schema, step, seconds],
        env=whole,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
    );
}

impl heard(procs: list[any], word: str) -> list[list[str]] {
    out: list[list[str]] = [];
    for p in procs {
        (text, _err) = p.communicate(timeout=120);
        for line in text.split("\n") {
            if line.startswith(word + " ") or line.startswith(word + ": ") {
                out.append(line.split(" "));
            }
        }
    }
    out.sort(
        key=lambda (l: list[str]) -> float {
            return float(l[len(l) - 1]) if l[len(l) - 1][0:1].isdigit() else 0.0;
        },
    );
    return out;
}

impl schedule_tests(w: Work, checks: Checks, port: int) {
    w.library("pgclient");
    shutil.copytree(os.path.join(w.repo, "pgschedule"), w.at("pgschedulelib"));
    write_file(
        os.path.join(w.at("pgschedulelib"), "jac.toml"),
        "[project]\n"
        "name = \"pgschedulelib\"\n"
        "kind = \"library\"\n\n"
        "[packages]\n"
        "pgclient = { path = \"../pgclient\" }\n",
    );
    shutil.copytree("schedule_probe", w.at("schedule_probe"));
    for space in ["nat", "py"] {
        got = run([w.neojac, "check", "--space", space], cwd=w.at("schedule_probe"));
        checks.note(
            got.code == 0, f"the schedule probe checks for the space {space}", got.err[:600]
        );
    }
    programs = [
        w.build(w.at("schedule_probe"), app)
        for app in ["schedulenative", "schedulepython"]
    ];
    pg = Postgres(w=w, port=port);
    pg.make();
    env = {"DATABASE_URL": pg.url()};
    try {
        for program in programs {
            name = os.path.basename(program)[:14];
            schema = "sch_" + name.replace("-", "_");
            procs = [started(program, schema, "beat", "18", env) for _ in range(3)];
            time.sleep(8.0);
            holder = pg.sql(
                "app", f"select holder from {schema}.turns where name = 'probe.beat'"
            ).strip();
            pid = holder.split("-")[len(holder.split("-")) - 2] if holder != "" else "";
            killed_at = time.time();
            for p in procs {
                if str(p.pid) == pid {
                    p.send_signal(signal.SIGKILL);
                }
            }
            beats = [l for l in heard(procs, "BEAT")];
            times = [float(l[2]) for l in beats];
            gaps = [times[k] - times[k - 1] for k in range(1, len(times))];
            after = [l[1] for l in beats if float(l[2]) > killed_at];
            checks.note(
                6 <= len(beats) <= 10 and len([g for g in gaps if g < 1.8]) == 0,
                f"{name}: three processes, a turn every 2 s for 18 s: each turn runs once",
                f"{len(beats)} turns, shortest gap {min(gaps) if len(gaps) > 0 else 0.0:.2f} s",
            );
            checks.note(
                pid != "" and len(after) >= 2 and pid not in after,
                f"{name}: when the process holding the turns is killed, another takes them",
                f"holder {pid}, after: {sorted(set(after))}",
            );
            procs = [started(program, schema, "slow", "18", env) for _ in range(3)];
            lines = heard(procs, "SLOW");
            spans: list[tuple[float, float]] = [];
            for (i, l) in enumerate(lines) {
                if l[1] != "start" {
                    continue;
                }
                end = 1.0e18;
                for later in lines[i + 1:] {
                    if later[1] == "end" and later[2] == l[2] {
                        end = float(later[3]);
                        break;
                    }
                }
                spans.append((float(l[3]), end));
            }
            spans.sort();
            overlaps = len([k for k in range(1, len(spans)) if spans[k][0] < spans[k - 1][1]]);
            checks.note(
                len(spans) >= 2 and overlaps == 0,
                f"{name}: a turn of 5 s with a hold of 3 s is renewed: no other process starts it",
                f"{len(spans)} turns, {overlaps} overlapping",
            );
            procs = [started(program, schema, "beat", "24", env) for _ in range(2)];
            time.sleep(6.0);
            pg.stop("immediate");
            down_at = time.time();
            time.sleep(8.0);
            pg.start();
            up_at = time.time();
            every = heard(procs, "BEAT");
            skipped = len([l for l in every if l[0] == "probe.beat:" or "skipped" in " ".join(l)]);
            beats = [l for l in every if l[0] == "BEAT"];
            during = [l for l in beats if down_at + 1.0 < float(l[2]) and float(l[2]) < up_at];
            resumed = [l for l in beats if float(l[2]) > up_at];
            checks.note(
                len(during) == 0 and len(resumed) >= 2,
                f"{name}: while Postgres is down no turn runs, and turns go on once it is back",
                f"{len(during)} while down, {len(resumed)} after",
            );
        }
    } finally {
        pg.stop();
    }
}
