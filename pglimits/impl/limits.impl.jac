impl PgLimits.postinit {
    self.conn = None;
    self.turn = threading.Lock();
    self.calls = 0;
    self.said = "";
}

impl PgLimits.checked {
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
    if self.when_down not in ["refuse", "allow"] {
        raise DataError(path="the setting when_down", problem="must be refuse or allow");
    }
    if not all([
        0.01 <= n and n <= 3600.0
        for n in [self.connect_seconds, self.silence_seconds, self.call_seconds]
    ])
        or self.down_seconds < 1
    {
        raise DataError(
            path="the time limits",
            problem="connect_seconds, silence_seconds and call_seconds are 0.01 to 3600, and "
                "down_seconds at least 1",
        );
    }
}

impl PgLimits.open(host: dyn Host) {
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

impl PgLimits.connected(until: float) -> Connection {
    c = self.conn;
    if c is None {
        raise Lost(why="the limits are not open");
    }
    if c.state == "I" and time.monotonic() - c.used_at > self.reconnect_after_idle_seconds {
        c.close();
    }
    if c.state != "I" {
        c.open(min(until, time.monotonic() + self.connect_seconds));
    }
    return c;
}

impl PgLimits.asked(statements: list[Statement], until: float) -> list[Result] {
    tries = 0;
    forever {
        tries += 1;
        try {
            return self.connected(until).run(statements, until);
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

impl PgLimits.lay_out {
    until = time.monotonic() + max(self.call_seconds, self.connect_seconds) * 2.0;
    s = self.schema;
    got = self.asked(
        [
            Statement(sql="begin"),
            Statement(
                sql="select pg_advisory_xact_lock(hashtext($1))", params=[text("pglimits." + s)]
            ),
            Statement(sql=f"create schema if not exists {s}"),
            Statement(
                sql=f"create table if not exists {s}.uses (key text collate \"C\" primary key, "
                    f"times "
                    "float8[] not null, seconds integer not null, tried float8 not null)",
            ),
            Statement(sql="commit"),
        ],
        until,
    );
    for r in got {
        e = r.error;
        if e is not None {
            self.asked([Statement(sql="rollback")], until);
            raise e;
        }
    }
}

impl PgLimits.counted(key: str, limit: int, seconds: int) -> int {
    s = self.schema;
    until = time.monotonic() + self.call_seconds;
    statements = [
        Statement(
            sql=f"insert into {s}.uses as u (key, times, seconds, tried) select $1, array[n.t], "
                f"$3::integer, n.t "
                "from (select extract(epoch from clock_timestamp())::float8 as t) n on conflict "
                "(key) do update set times = (select case when count(*) >= $2::bigint then "
                "coalesce(array_agg(x order by x), '{}') else coalesce(array_agg(x order by x), "
                "'{}') || excluded.tried end from unnest(u.times) x where x > excluded.tried - "
                "$3::integer), seconds = $3::integer, tried = excluded.tried returning "
                "times::text, tried::text",
            params=[text(key), bigint(limit), bigint(seconds)],
        ),
    ];
    self.calls += 1;
    if self.calls % SWEEP_EVERY == 0 {
        statements.append(
            Statement(
                sql=f"delete from {s}.uses where cardinality(times) = 0 or "
                    f"times[cardinality(times)] "
                    "< extract(epoch from clock_timestamp()) - seconds",
            ),
        );
    }
    got = self.asked(statements, until);
    e = got[0].error;
    if e is not None {
        raise e;
    }
    row = got[0].rows[0];
    return wait_of(parsed_times(row[0]), float(row[1]), seconds);
}

impl PgLimits.down(why: str) -> int {
    if why != self.said {
        print(
            "pglimits: the limits could not be counted, so each use is "
                + ("allowed" if self.when_down == "allow" else "refused")
                + ": "
                + why,
        );
        self.said = why;
    }
    return 0 if self.when_down == "allow" else self.down_seconds;
}

impl PgLimits.consume(scope: str, actor: str, limit: int, seconds: int) -> int {
    if limit <= 0 {
        return max(1, seconds);
    }
    if not self.turn.acquire(timeout=self.call_seconds) {
        return self.down("another use was still being counted after call_seconds");
    }
    try {
        waited = self.counted(scope + "|" + actor, limit, seconds);
        self.said = "";
        return waited;
    } except (Lost, Refused, SqlError) as e {
        return self.down(str(e));
    } finally {
        self.turn.release();
    }
}

impl wait_of(times: list[float], tried: float, seconds: int) -> int {
    if len(times) > 0 and times[len(times) - 1] == tried {
        return 0;
    }
    if len(times) == 0 {
        return 1;
    }
    return int(float(seconds) - (tried - times[0])) + 1;
}

impl parsed_times(said: str) -> list[float] {
    inner = said.strip().lstrip("{").rstrip("}");
    if inner == "" {
        return [];
    }
    return [float(x) for x in inner.split(",")];
}
