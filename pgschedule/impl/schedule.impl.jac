impl PgSchedule.postinit {
    self.conn = None;
    self.turn = threading.Lock();
    self.me = socket.gethostname() + "-" + str(os.getpid()) + "-" + secrets.token_hex(4);
}

impl PgSchedule.checked {
    name = self.schema;
    if len(name) == 0
        or len(name) > 63
        or name[0] in "0123456789"
        or name.startswith("pg_")
        or not all([c in NAME_CHARS for c in name])
    {
        raise DataError(
            path="the setting schema",
            problem="must be 1 to 63 of a-z, 0-9 and _, and must not start with a digit or pg_",
        );
    }
    if self.hold_seconds < 3 or self.tick <= 0.0 {
        raise DataError(
            path="the setting hold_seconds", problem="must be at least 3, and tick more than 0"
        );
    }
}

impl PgSchedule.open(host: dyn Host) {
    self.checked();
    url = host.secret(self.url);
    if url == "" {
        raise DataError(
            path="",
            problem=f"has no address: set {self.url.variable} to "
                f"postgresql://user:password@host/database",
        );
    }
    try {
        a = parse_address(url, self.tls);
        self.conn = Connection(address=a, ca_file=self.ca_file, silence=self.silence_seconds);
        self.lay_out();
    } except Refused as e {
        raise DataError(path="", problem=f"can't be used: {e}");
    } except Lost as lost {
        raise DataError(path="", problem=f"can't be reached: {lost}");
    } except SqlError as said {
        raise DataError(path="", problem=f"can't be used: {said}");
    }
}

impl PgSchedule.connected(until: float) -> Connection {
    c = self.conn;
    if c is None {
        raise Lost(why="the schedule is not open");
    }
    if c.state == "I" and time.monotonic() - c.used_at > self.reconnect_after_idle_seconds {
        c.close();
    }
    if c.state != "I" {
        c.open(min(until, time.monotonic() + self.connect_seconds));
    }
    return c;
}

impl PgSchedule.asked(statements: list[Statement]) -> list[Result] {
    until = time.monotonic() + self.call_seconds;
    with self.turn {
        tries = 0;
        forever {
            tries += 1;
            try {
                got = self.connected(until).run(statements, until);
                for r in got {
                    refused = r.error;
                    if refused is not None {
                        raise refused;
                    }
                }
                return got;
            } except Lost as e {
                c = self.conn;
                if c is not None {
                    c.close();
                }
                if tries == 2 or time.monotonic() >= until {
                    raise e;
                }
            }
        }
    }
}

impl PgSchedule.lay_out {
    s = self.schema;
    self.asked([
        Statement(sql="begin"),
        Statement(
            sql="select pg_advisory_xact_lock(hashtext($1))", params=[text("pgschedule." + s)]
        ),
        Statement(sql=f"create schema if not exists {s}"),
        Statement(
            sql=f"create table if not exists {s}.turns (name text collate \"C\" primary key, ran "
                f"float8 "
                "not null, holder text not null, renewed float8 not null, running boolean not "
                "null, hold float8 not null)",
        ),
        Statement(sql="commit"),
    ]);
}

impl PgSchedule.claim(s: Scheduled) -> Turn {
    t = self.schema;
    got = self.asked([
        Statement(
            sql=f"insert into {t}.turns as t (name, ran, holder, renewed, running, hold) select "
                f"$1, n.t, $2, "
                "n.t, true, $4::float8 from (select extract(epoch from clock_timestamp())::float8 "
                "as t) n on conflict (name) do update set ran = excluded.ran, holder = "
                "excluded.holder, renewed = excluded.renewed, running = true, hold = excluded.hold "
                "where t.ran + $3::float8 <= excluded.ran and (not t.running or t.renewed + t.hold "
                "< excluded.ran) returning holder",
            params=[text(s.name), text(self.me), text(repr(s.every)), text(str(self.hold_seconds))],
        ),
        Statement(
            sql=f"select ran::text, renewed::text, running::text, hold::text, extract(epoch from "
                f"clock_timestamp())::float8::text from {t}.turns where name = $1",
            params=[text(s.name)],
        ),
    ]);
    if len(got[0].rows) == 1 {
        return Turn(mine=True, after=s.every);
    }
    return Turn(mine=False, after=wait_of(got[1].rows[0], s.every));
}

impl PgSchedule.renew(s: Scheduled, running: bool) -> bool {
    got = self.asked([
        Statement(
            sql=f"update {self.schema}.turns set renewed = extract(epoch from "
                f"clock_timestamp())::float8, "
                "running = $3::boolean where name = $1 and holder = $2 returning name",
            params=[text(s.name), text(self.me), text("true" if running else "false")],
        ),
    ]);
    return len(got[0].rows) == 1;
}

impl PgSchedule.keep(s: Scheduled, stop: list[bool]) {
    every = max(1.0, float(self.hold_seconds) / 3.0);
    waited = 0.0;
    while not stop[0] {
        time.sleep(0.1);
        waited += 0.1;
        if waited >= every and not stop[0] {
            waited = 0.0;
            try {
                if not self.renew(s, True) {
                    print(s.name + ": pgschedule lost its turn while it ran");
                    return;
                }
            } except (Lost, Refused, SqlError) as e {
                print(s.name + ": pgschedule could not renew its turn: " + str(e));
            }
        }
    }
}

impl PgSchedule.turn_of(s: Scheduled, waiting: list[bool], at: int) -> Callable[[], None] {
    return lambda {
        stop = [False];
        keeper = threading.Thread(target=lambda { self.keep(s, stop) }, daemon=True);
        keeper.start();
        try {
            run_once(s);
        } finally {
            stop[0] = True;
            keeper.join();
            try {
                self.renew(s, False);
            } except (Lost, Refused, SqlError) as e {
                print(s.name + ": pgschedule could not end its turn: " + str(e));
            }
            waiting[at] = False;
        }
    };
}

impl PgSchedule.keep_time(work: list[Scheduled], on_loop: Callable[[Callable[[], None]], None]) {
    due: list[float] = [time.monotonic() for _ in work];
    waiting: list[bool] = [False for _ in work];
    said: list[str] = ["" for _ in work];
    forever {
        for k in range(len(work)) {
            now = time.monotonic();
            if due[k] > now or waiting[k] {
                continue;
            }
            try {
                got = self.claim(work[k]);
                said[k] = "";
            } except (Lost, Refused, SqlError) as e {
                if str(e) != said[k] {
                    print(work[k].name + ": pgschedule skipped a turn: " + str(e));
                    said[k] = str(e);
                }
                due[k] = now + min(work[k].every, 5.0);
                continue;
            }
            due[k] = now + got.after;
            if got.mine {
                waiting[k] = True;
                on_loop(self.turn_of(work[k], waiting, k));
            }
        }
        time.sleep(self.tick);
    }
}

impl PgSchedule.start(work: list[Scheduled], on_loop: Callable[[Callable[[], None]], None]) {
    threading.Thread(target=lambda { self.keep_time(work, on_loop) }, daemon=True).start();
}

impl wait_of(row: list[str], every: float) -> float {
    ran = float(row[0]);
    renewed = float(row[1]);
    running = row[2] == "true";
    hold = float(row[3]);
    now = float(row[4]);
    due = ran + every;
    if running and renewed + hold > now {
        due = max(due, renewed + hold);
    }
    return max(0.05, due - now);
}

impl run_once(s: Scheduled) {
    try {
        s.run();
    } except Exception as e {
        print(s.name + " failed: " + str(e));
    }
}
