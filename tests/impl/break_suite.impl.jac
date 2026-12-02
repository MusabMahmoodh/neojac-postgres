impl safeguards -> list[Break] {
    return [
        Break(
            name="through a transaction pooler, a statement is sent alone outside a transaction",
            suite="client",
            part="",
            want="a transaction pooler, with pgbouncer=true: values",
            edits=[
                Edit(
                    path=CONNECTION,
                    old="                take = 1;",
                    new="                take = len(encoded) - at;",
                ),
            ],
        ),
        Break(
            name="the server's certificate is checked",
            suite="client",
            part="",
            want="another CA",
            edits=[
                Edit(
                    path=CONNECTION,
                    old=HELLO,
                    new="    ctx.check_hostname = False;\n    ctx.verify_mode = ssl.CERT_NONE;\n"
                        + HELLO,
                ),
            ],
        ),
        Break(
            name="the server's signature is checked",
            suite="client",
            part="",
            want="a made-up server: signature",
            edits=[
                Edit(
                    path=LOGIN,
                    old="or not hmac.compare_digest(decoded(last[2:]), self.signature)",
                    new="or len(decoded(last[2:])) != 32",
                ),
            ],
        ),
        Break(
            name="SCRAM's rounds have bounds",
            suite="client",
            part="",
            want="a made-up server: few-rounds",
            edits=[
                Edit(
                    path=LOGIN,
                    old="if rounds < FEWEST_ROUNDS or rounds > MOST_ROUNDS {",
                    new="if rounds < FEWEST_ROUNDS - 4095 or rounds > MOST_ROUNDS {",
                ),
            ],
        ),
        Break(
            name="messages are small before the login ends",
            suite="client",
            part="",
            want="a made-up server: large-login",
            edits=[
                Edit(
                    path="pgclient/wire.jac",
                    old="MOST_LOGIN: int = 65536",
                    new="MOST_LOGIN: int = 99999999",
                ),
            ],
        ),
        Break(
            name="what a server says is made readable",
            suite="client",
            part="",
            want="a made-up server: noisy",
            edits=[
                Edit(
                    path=WIRE,
                    old="c if c.isprintable() else \"?\" for c in text[:200]",
                    new="c for c in text[:200]",
                ),
            ],
        ),
        Break(
            name="an answer is its own statement's",
            suite="client",
            part="",
            want="replies out of step: extra",
            edits=[
                Edit(
                    path=CONNECTION,
                    old="(ended or begun != \"12\")",
                    new="(ended or begun == \"21\")",
                ),
            ],
        ),
        Break(
            name="COMMIT counts as sent before it is",
            suite="client",
            part="",
            want="cut at COMMIT: reply",
            edits=[Edit(path=CONNECTION, old="    self.commit_sent = True;\n", new="")],
        ),
        Break(
            name="the answer to COMMIT is checked",
            suite="client",
            part="",
            want="COMMIT that is answered with ROLLBACK",
            edits=[Edit(path=CONNECTION, old="got.tag != \"COMMIT\"", new="got.tag == \"\"")],
        ),
        Break(
            name="versions are checked",
            suite="store",
            part="same",
            want="storenative: the same replies",
            edits=[
                Edit(
                    path=STORE,
                    old="where m.id = 1 and r.id = u.id and r.version = u.version returning r.id",
                    new="where m.id = 1 and r.id = u.id and u.version > 0 returning r.id",
                ),
            ],
        ),
        Break(
            name="a save's token is looked up",
            suite="store",
            part="broken",
            want="cut_reply",
            edits=[Edit(path=STORE, old="kept = self.look_up(token, until);", new="kept = -1;")],
        ),
        Break(
            name="the server frees an abandoned lock",
            suite="store",
            part="broken",
            want="cut_hold",
            edits=[
                Edit(
                    path=STORE,
                    old="set_config('transaction_timeout',",
                    new="set_config('application_name',",
                ),
            ],
        ),
        Break(
            name="an instance stops after an unknown save that was kept",
            suite="store",
            part="broken",
            want="dark_kept",
            edits=[
                Edit(
                    path=STORE,
                    old=AFTER,
                    new="                self.pending = \"\";\n"
                        "                self.stopped = False;\n"
                        "            }\n"
                        "        }\n"
                        "    }\n",
                ),
            ],
        ),
        Break(
            name="one locked counter orders the saves (a sequence does not)",
            suite="store",
            part="races",
            want="a reader misses no save when the first one's COMMIT is late",
            edits=[
                Edit(
                    path=STORE,
                    old="    return [\n        f\"create table {self.at('meta')} (id integer",
                    new="    return [\n"
                        "        f\"create sequence {self.at('seq')}\",\n"
                        "        f\"create table {self.at('meta')} (id integer",
                ),
                Edit(
                    path=STORE,
                    old="sql=f\"update {meta} set mark = mark + 1, ord = ord + $1 where id = 1 "
                        "returning mark\"",
                    new="sql=f\"select set_config('pgstore.mark', "
                        "nextval('{self.at('seq')}')::text, true)::bigint + $1 * 0\"",
                ),
                Edit(path=STORE, old="m.mark", new=NOW, times=3),
                Edit(
                    path=STORE,
                    old="got = self.ask(f\"select mark from {self.at('meta')} where id = 1\");",
                    new="got = self.ask(f\"select last_value from {self.at('seq')}\");",
                ),
            ],
        ),
        Break(
            name="reads are of one moment",
            suite="store",
            part="races",
            want="since is of one moment",
            edits=[
                Edit(
                    path=STORE,
                    old="begin isolation level repeatable read, read only",
                    new="begin isolation level read committed, read only",
                ),
            ],
        ),
        Break(
            name="tokens outlive the look-up",
            suite="store",
            part="races",
            want="a save is still found by its token after 150 others",
            edits=[
                Edit(
                    path=STORE,
                    old="where at < clock_timestamp() - interval '{KEPT_TOKENS}'",
                    new="where '{KEPT_TOKENS}' <> '' and mark < (select mark from {meta} where id "
                        "= 1) - 5",
                ),
            ],
        ),
        Break(
            name="a start that waited looks again",
            suite="store",
            part="races",
            want="20 start at once on an empty database",
            edits=[
                Edit(
                    path=STORE,
                    old="if locked[1].rows[0][0] == \"0\" {",
                    new="if locked[1].rows[0][0] == \"0\" or not found {",
                ),
            ],
        ),
        Break(
            name="a large save has more time",
            suite="store",
            part="faults",
            want="100,000 rows saved",
            edits=[
                Edit(
                    path="store.jac",
                    old="BATCH_SECONDS: float = 1.0",
                    new="BATCH_SECONDS: float = 0.0",
                ),
            ],
        ),
        Break(
            name="a reply leaves nothing behind",
            suite="client",
            part="",
            want="replies out of step: more",
            edits=[Edit(path=CONNECTION, old="        self.caught_up();\n", new="", times=2)],
        ),
        Break(
            name="a small read does not wait for the whole limit",
            suite="store",
            part="races",
            want="a small read on a frozen connection",
            edits=[
                Edit(
                    path=STORE,
                    old="limit / 2.0 if large else 0.0",
                    new="limit if not large else 0.0",
                ),
            ],
        ),
        Break(
            name="a start waits as long as it may",
            suite="store",
            part="races",
            want="a start waits for another one's tables",
            edits=[
                Edit(
                    path=STORE,
                    old="                until,\n"
                        "                self.write_seconds,\n"
                        "            );",
                    new="                until,\n            );",
                ),
            ],
        ),
        Break(
            name="a login is bound to the server's certificate",
            suite="client",
            part="",
            want="a server in the middle is found out",
            edits=[
                Edit(
                    path=CONNECTION,
                    old="    if plus and bound is not None and self.address.binding != \"disable\" "
                        "{",
                    new="    if False {",
                ),
                Edit(
                    path=CONNECTION,
                    old="    scram.header = \"y,,\"",
                    new="    scram.header = \"n,,\"",
                ),
            ],
        ),
        Break(
            name="a store behind its reader is noticed",
            suite="store",
            part="races",
            want="a store behind its reader",
            edits=[
                Edit(
                    path=STORE,
                    old="mark < now_at - KEPT_GONE or mark > now_at",
                    new="mark < now_at - KEPT_GONE",
                ),
            ],
        ),
        Break(
            name="an instance ends itself when it is told to",
            suite="app",
            part="",
            want="with on_unknown_kept = exit",
            edits=[Edit(path=STORE, old="        os._exit(75);\n", new="")],
        ),
        Break(
            name="pglimits counts only the uses in the window",
            suite="limits",
            part="",
            want="pglimits answers as memory_limits does",
            edits=[
                Edit(
                    path="pglimits/impl/limits.impl.jac",
                    old="where x > excluded.tried - \"",
                    new="where x > excluded.tried - 1.0e9 - \"",
                ),
            ],
        ),
        Break(
            name="pglimits refuses a use it can't count",
            suite="limits",
            part="",
            want="each use is refused within",
            edits=[
                Edit(
                    path="pglimits/impl/limits.impl.jac",
                    old="return 0 if self.when_down == \"allow\" else self.down_seconds;",
                    new="return 0;",
                ),
            ],
        ),
        Break(
            name="pgschedule waits for a turn's period",
            suite="schedule",
            part="",
            want="each turn runs once",
            edits=[
                Edit(
                    path="pgschedule/impl/schedule.impl.jac",
                    old="\"where t.ran + $3::float8 <= excluded.ran and (not t.running",
                    new="\"where true and (not t.running",
                ),
            ],
        ),
        Break(
            name="pgschedule does not take a turn that still runs",
            suite="schedule",
            part="",
            want="no other process starts it",
            edits=[
                Edit(
                    path="pgschedule/impl/schedule.impl.jac",
                    old="(not t.running or t.renewed + t.hold \"",
                    new="(true or t.renewed + t.hold \"",
                ),
            ],
        ),
        Break(
            name="pgschedule renews a turn while it runs",
            suite="schedule",
            part="",
            want="no other process starts it",
            edits=[
                Edit(
                    path="pgschedule/impl/schedule.impl.jac",
                    old="if not self.renew(s, True) {",
                    new="if False {",
                ),
            ],
        ),
        Break(
            name="pgauth refuses an address another account has",
            suite="auth",
            part="",
            want="answer as one instance on accounts",
            edits=[
                Edit(
                    path="pgauth/impl/auth.impl.jac",
                    old="\"($2 <> '' and email = $2)) on conflict",
                    new="\"(false)) on conflict",
                ),
                Edit(path="pgauth/impl/auth.impl.jac", old="\"<> ''\",", new="\"= 'never'\","),
            ],
        ),
        Break(
            name="pgfiles appends only at the end",
            suite="files",
            part="",
            want="pgfiles answers as local_files does",
            edits=[
                Edit(
                    path="pgfiles/impl/files.impl.jac",
                    old="f.whole and f.size = $2 and length($3)",
                    new="f.whole and length($3)",
                ),
            ],
        ),
        Break(
            name="pgfiles reads pieces in their order",
            suite="files",
            part="",
            want="a file begun in one process, written by a second and read by a third",
            edits=[
                Edit(
                    path="pgfiles/impl/files.impl.jac",
                    old="order by p.at\",",
                    new="order by p.at::text\",",
                ),
            ],
        ),
        Break(
            name="pgfiles reads only a whole file",
            suite="files",
            part="",
            want="pgfiles answers as local_files does",
            edits=[
                Edit(
                    path="pgfiles/impl/files.impl.jac",
                    old="got[0].rows[0][4] != \"true\"",
                    new="got[0].rows[0][4] == \"nothing\"",
                ),
            ],
        ),
    ];
}

impl broken_copy(w: Work, b: Break, place: str) -> str {
    shutil.copytree(w.repo, place, ignore=shutil.ignore_patterns(".git", ".jac", "dist", "eco"));
    for e in b.edits {
        path = os.path.join(place, e.path);
        with open(path) as f {
            text = f.read();
        }
        if text.count(e.old) != e.times {
            return f"{e.path} has its text {text.count(e.old)} times, not {e.times}: {e.old[:80]}";
        }
        with open(path, "w") as f {
            f.write(text.replace(e.old, e.new));
        }
    }
    return "";
}

impl break_tests(w: Work, checks: Checks, port: int) {
    only = os.environ.get("BREAK", "");
    for (i, b) in enumerate(safeguards()) {
        if only not in b.name {
            continue;
        }
        place = w.at(f"broken{i}");
        wrong = broken_copy(w, b, place);
        if wrong != "" {
            checks.note(False, f"without it, a test fails: {b.name}", wrong);
            continue;
        }
        env: dict[str, str] = {
            "WORK": os.path.join(place, "work"),
            "PORT": str(port),
            "ONLY": b.part,
            "PGBOUNCER": "",
        };
        if b.suite == "app" {
            for step in [
                ["init", "-q"],
                ["add", "-A"],
                ["-c", "user.name=t", "-c", "user.email=t@example.org", "commit", "-qm", "broken"],
            ] {
                run(["git"] + step, cwd=place);
            }
            env["GIT"] = "file://" + place;
            env["REV"] = run(["git", "rev-parse", "HEAD"], cwd=place).out.strip();
        }
        got = run(
            [w.neojac, "run", "pgstoretests", "--", b.suite],
            env=env,
            cwd=os.path.join(place, "tests"),
            limit=1500.0,
        );
        failed = [line for line in got.out.split("\n") if line.startswith("FAILED: ")];
        caught = any([b.want in line for line in failed]);
        checks.note(
            got.code == 1 and "checks," in got.out and caught,
            f"without it, a test fails: {b.name}",
            "; ".join([line[8:68] for line in failed[:4]])
                if caught
                else f"exit {got.code}: {'; '.join(failed)[:600]} {got.err[-900:]}",
        );
        shutil.rmtree(place);
    }
}
