impl failed_with(said: str) -> StoreError {
    return StoreError(path="", problem=said);
}

impl number(s: str) -> int {
    try {
        return int(s);
    } except ValueError {
        raise failed_with("the server sent something else where a number must be");
    }
}

impl row_of(r: list[str]) -> Row {
    if len(r) != 8 {
        raise failed_with("the server sent a row of the wrong size");
    }
    return Row(
        id=r[0],
        kind=r[1],
        type_name=r[2],
        data=r[3],
        src=r[4],
        dst=r[5],
        ord=number(r[6]),
        version=number(r[7]),
    );
}

impl first_error(got: list[Result]) -> SqlError | None {
    for r in got {
        if r.error is not None {
            return r.error;
        }
    }
    return None;
}

impl flights(steps: list[Step]) -> list[list[Step]] {
    out: list[list[Step]] = [[]];
    size = 0;
    count = 0;
    for s in steps {
        if len(out[-1]) > 0
            and (size + s.size > BATCH_BYTES or count + len(s.wanted) > 2 * BATCH_ROWS)
        {
            out.append([]);
            size = 0;
            count = 0;
        }
        out[-1].append(s);
        size += s.size;
        count += len(s.wanted);
    }
    return out;
}

impl PgStore.postinit {
    self.address = None;
    self.conn = None;
    self.pending = "";
    self.pending_since = 0.0;
    self.stopped = False;
}

impl PgStore.kept_as -> str {
    a = self.address;
    return f"{a}, schema {self.schema}," if a is not None else f"the Postgres schema {self.schema}";
}

impl PgStore.at(table: str) -> str {
    return f"\"{self.schema}\".{table}";
}

impl PgStore.checked {
    ok = "abcdefghijklmnopqrstuvwxyz0123456789_";
    name = self.schema;
    if len(name) == 0
        or len(name) > 63
        or name[0] in "0123456789"
        or name.startswith("pg_")
        or not all([c in ok for c in name])
    {
        raise DataError(
            path="the setting schema",
            problem="must be 1 to 63 of a-z, 0-9 and _, and must not start with a digit or pg_",
        );
    }
    limits = [
        self.connect_seconds,
        self.silence_seconds,
        self.lock_seconds,
        self.statement_seconds,
        self.idle_seconds,
        self.transaction_seconds,
        self.write_seconds,
        self.read_seconds,
        self.reconnect_after_idle_seconds,
    ];
    if self.on_unknown_kept not in ["refuse", "exit"] {
        raise DataError(path="the setting on_unknown_kept", problem="must be refuse or exit");
    }
    if not all([0.01 <= n and n <= 86400.0 for n in limits])
        or self.lock_seconds >= self.statement_seconds
        or self.statement_seconds >= self.silence_seconds
        or self.statement_seconds >= self.transaction_seconds
        or self.idle_seconds >= self.transaction_seconds
        or self.write_seconds <= 2.0 * self.transaction_seconds
    {
        raise DataError(
            path="the time limits",
            problem="must be 0.01 to 86400 seconds, with lock < statement < silence, statement and "
                "idle < transaction, and write more than twice transaction",
        );
    }
}

impl PgStore.open(host: dyn Host) {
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
        self.address = a;
        self.conn = Connection(address=a, ca_file=self.ca_file, silence=self.silence_seconds);
        self.lay_out();
    } except Refused as e {
        raise DataError(path="", problem=f"can't be used: {e}");
    } except Lost as lost {
        raise DataError(path="", problem=f"can't be reached: {lost}");
    } except SqlError as said {
        raise DataError(path="", problem=f"can't be used: {said}");
    } except StoreError as why {
        raise DataError(path="", problem=f"can't be used: {why}");
    }
}

impl PgStore.tables -> list[str] {
    key = "text collate \"C\"";
    return [
        f"create table {self.at('meta')} (id integer primary key check (id = 1), "
        "layout integer not null, mark bigint not null, ord bigint not null)",
        f"create table {self.at('rows')} (id {key} primary key, kind text not null, type text not "
        f"null, data text not null, src {key} not null, dst {key} not null, "
        "ord bigint not null, version bigint not null, mark bigint not null)",
        f"create index rows_src on {self.at('rows')} (src) where kind = 'e'",
        f"create index rows_dst on {self.at('rows')} (dst) where kind = 'e'",
        f"create index rows_type on {self.at('rows')} (type)",
        f"create index rows_mark on {self.at('rows')} (mark)",
        f"create table {self.at('gone')} (id {key} not null, mark bigint not null)",
        f"create index gone_mark on {self.at('gone')} (mark)",
        f"create table {self.at('kinds')} (type {key} primary key, n bigint not null)",
        f"create table {self.at('shapes')} (type {key} primary key, shape text not null)",
        f"create table {self.at('roots')} (caller {key} primary key, id {key} not null)",
        f"create table {self.at('shared')} (one integer primary key check (one = 1), id {key} not "
        f"null)",
        f"create table {self.at('writes')} (token uuid primary key, mark bigint not null, "
        "at timestamptz not null)",
        f"create index writes_at on {self.at('writes')} (at)",
        f"insert into {self.at('meta')} values (1, {LAYOUT}, 0, 0)",
    ];
}

impl PgStore.lay_out {
    about = self.ask(
        "select current_setting('server_version_num'), current_setting('server_encoding')"
    )[0];
    if number(about[0]) < OLDEST {
        raise DataError(path="", problem="is on a Postgres older than 17, which pgstore needs");
    }
    if about[1] != "UTF8" {
        raise DataError(path="", problem=f"is a {about[1]} database, and pgstore needs a UTF8 one");
    }
    there = Statement(
        sql="select (select count(*) from pg_catalog.pg_class c join pg_catalog.pg_namespace n on "
            "n.oid = c.relnamespace where n.nspname = $1 and c.relname = 'meta'), (select count(*) "
            "from pg_catalog.pg_namespace where nspname = $1)",
        params=[text(self.schema)],
    );
    layout = Statement(sql=f"select layout from {self.at('meta')} where id = 1");
    found = self.ask(there.sql, there.params)[0][0] != "0";
    if not found {
        until = time.monotonic() + self.write_seconds;
        c = self.connected(until);
        opened = c.run(
            [
                Statement(sql="begin isolation level read committed"),
                self.limits(self.write_seconds, self.write_seconds, self.write_seconds),
            ],
            until,
        );
        done = False;
        try {
            e = first_error(opened);
            if e is not None {
                raise e;
            }
            if c.state != "T" {
                raise failed_with("the server did not begin a transaction");
            }
            locked = c.run(
                [
                    Statement(
                        sql="select pg_advisory_xact_lock(hashtextextended($1, 0))::text",
                        params=[text("pgstore " + self.schema)],
                    ),
                    there,
                ],
                until,
                self.write_seconds,
            );
            e = first_error(locked);
            if e is not None {
                raise e;
            }
            if locked[1].rows[0][0] == "0" {
                make: list[str] = []
                    if locked[1].rows[0][1] != "0"
                    else [f"create schema \"{self.schema}\""];
                made = [Statement(sql=s) for s in make + self.tables()];
                e = first_error(c.run(made, until, self.write_seconds));
                if e is not None {
                    raise e;
                }
            }
            c.commit(until);
            done = True;
        } finally {
            if not done {
                self.undo(c);
            }
        }
    }
    kept = self.ask(layout.sql);
    if len(kept) != 1 {
        raise DataError(path="", problem="has no layout: its meta table is empty");
    }
    if number(kept[0][0]) > LAYOUT {
        raise DataError(
            path="",
            problem=f"is laid out as a newer pgstore writes it ({kept[0][0]}, and this one knows "
                f"{LAYOUT}): use that pgstore",
        );
    }
    if number(kept[0][0]) < LAYOUT {
        raise DataError(path="", problem=f"has the layout {kept[0][0]}, which no pgstore wrote");
    }
}

impl PgStore.connected(until: float) -> Connection {
    c = self.conn;
    if c is None {
        raise failed_with("the store is not open");
    }
    if c.state == "I" and time.monotonic() - c.used_at > self.reconnect_after_idle_seconds {
        c.close();
    }
    if c.state != "I" {
        c.open(min(until, time.monotonic() + self.connect_seconds));
    }
    return c;
}

impl PgStore.limits(lock: float, statement: float, transaction: float) -> Statement {
    idle = min(self.idle_seconds, transaction);
    return Statement(
        sql="select set_config('lock_timeout', $1, true), set_config('statement_timeout', $2, "
            "true), set_config('idle_in_transaction_session_timeout', $3, true), "
            "set_config('transaction_timeout', $4, true)",
        params=[text(str(int(n * 1000.0))) for n in [lock, statement, idle, transaction]],
    );
}

impl PgStore.begun(until: float, transaction: float) -> Connection {
    c = self.connected(until);
    got = c.run(
        [
            Statement(sql="begin isolation level read committed"),
            self.limits(self.lock_seconds, self.statement_seconds, transaction),
        ],
        until,
    );
    e = first_error(got);
    if e is not None or c.state != "T" {
        self.undo(c);
        raise failed_with(
            f"a transaction could not begin: {e}"
                if e is not None
                else "a transaction could not begin",
        );
    }
    return c;
}

impl PgStore.undo(c: Connection) {
    if c.state in ["T", "E"] {
        try {
            c.run([Statement(sql="rollback")], time.monotonic() + self.silence_seconds);
        } except Lost {}
    }
    if c.state != "I" {
        c.close();
    }
}

impl PgStore.read(limit: float, work: Callable[[float], list[Result]]) -> list[Result] {
    self.settled();
    until = time.monotonic() + limit;
    tries = 0;
    forever {
        tries += 1;
        try {
            return work(until);
        } except Lost as e {
            if tries == 2 or time.monotonic() >= until {
                raise failed_with(f"the graph could not be read: {e}");
            }
        } except Refused as no {
            raise failed_with(f"the graph could not be read: {no}");
        }
    }
}

impl PgStore.ask(sql: str, params: list[Param] = []) -> list[list[str]] {
    got = self.read(
        self.read_seconds,
        lambda (until: float) -> list[Result] {
            return self.connected(until).run([Statement(sql=sql, params=params)], until);
        },
    );
    e = got[0].error;
    if e is not None {
        raise failed_with(f"the graph could not be read: {e}");
    }
    return got[0].rows;
}

impl PgStore.one_moment(groups: list[list[Statement]], large: bool) -> list[Result] {
    limit = self.read_seconds + BATCH_SECONDS * float(len(groups) - 1);
    return self.read(
        limit,
        lambda (until: float) -> list[Result] {
            c = self.connected(until);
            out: list[Result] = [];
            start = [
                Statement(sql="begin isolation level repeatable read, read only"),
                self.limits(self.lock_seconds, limit, limit),
            ];
            for (i, group) in enumerate(groups) {
                sent = (start if i == 0 else []) + group;
                if i == len(groups) - 1 {
                    sent = sent + [Statement(sql="commit")];
                }
                got = c.run(sent, until, limit / 2.0 if large else 0.0);
                e = first_error(got);
                if e is not None or (i == 0 and got[0].tag != "BEGIN") {
                    self.undo(c);
                    raise failed_with(f"the graph could not be read: {e}");
                }
                out += got[len(sent) - len(group) - (1 if i == len(groups) - 1 else 0):][:len(
                    group
                )];
            }
            if c.state != "I" {
                self.undo(c);
                raise failed_with("the graph could not be read: its transaction did not end");
            }
            return out;
        },
    );
}

impl PgStore.many(sql: str, params: list[Param], large: bool) -> list[list[str]] {
    return self.one_moment([[Statement(sql=sql, params=params)]], large)[0].rows;
}

impl PgStore.types -> dict[str, int] {
    return {
        r[0]: number(r[1])
        for r in self.ask(f"select type, n from {self.at('kinds')} where n > 0")
    };
}

impl PgStore.shapes -> dict[str, str] {
    return {r[0]: r[1] for r in self.ask(f"select type, shape from {self.at('shapes')}")};
}

impl PgStore.of_type(type_name: str) -> list[Row] {
    sql = f"select {COLUMNS} from {self.at('rows')} where type = $1";
    return [row_of(r) for r in self.many(sql, [text(type_name)], True)];
}

impl PgStore.rows(ids: list[str]) -> list[Row] {
    each = list({i: True for i in ids}.keys());
    if len(each) == 0 {
        return [];
    }
    sql = f"select {COLUMNS} from {self.at('rows')} where id = any($1)";
    if len(each) <= BATCH_IDS {
        return [row_of(r) for r in self.many(sql, [texts(each)], len(each) > BATCH_ROWS)];
    }
    groups = [
        [Statement(sql=sql, params=[texts(each[k:k + BATCH_IDS])])]
        for k in range(0, len(each), BATCH_IDS)
    ];
    return [row_of(r) for got in self.one_moment(groups, True) for r in got.rows];
}

impl PgStore.edges(id: str) -> list[Row] {
    sql = f"select {COLUMNS} from {self.at('rows')} where kind = 'e' and (src = $1 or dst = $1) "
        "order by ord";
    return [row_of(r) for r in self.many(sql, [text(id)], False)];
}

impl PgStore.mark -> int {
    got = self.ask(f"select mark from {self.at('meta')} where id = 1");
    if len(got) != 1 {
        raise failed_with("the store's meta table is empty");
    }
    return number(got[0][0]);
}

impl PgStore.since(mark: int) -> Changed | None {
    now = f"(select mark from {self.at('meta')} where id = 1)";
    known = f"mark > $1 and $1 >= {now} - {KEPT_GONE}";
    got = self.one_moment(
        [
            [
                Statement(sql=f"select mark from {self.at('meta')} where id = 1"),
                Statement(
                    sql=f"select {COLUMNS} from {self.at('rows')} where {known} order by mark, ord",
                    params=[bigint(mark)],
                ),
                Statement(
                    sql=f"select id from {self.at('gone')} where {known}", params=[bigint(mark)]
                ),
            ],
        ],
        True,
    );
    if len(got[0].rows) != 1 {
        raise failed_with("the store's meta table is empty");
    }
    now_at = number(got[0].rows[0][0]);
    if mark < now_at - KEPT_GONE or mark > now_at {
        return None;
    }
    return Changed(rows=[row_of(r) for r in got[1].rows], gone=[r[0] for r in got[2].rows]);
}

impl PgStore.every -> Iterator[Row] {
    sql = f"select id, kind, src, dst, version from {self.at('rows')}";
    for r in self.many(sql, [], True) {
        yield Row(
            id=r[0], kind=r[1], type_name="", data="", src=r[2], dst=r[3], version=number(r[4])
        );
    }
}

impl PgStore.root_of(user: str) -> str {
    got = self.ask(f"select id from {self.at('roots')} where caller = $1", [text(user)]);
    return got[0][0] if len(got) > 0 else "";
}

impl PgStore.roots -> list[str] {
    return [r[0] for r in self.many(f"select id from {self.at('roots')}", [], True)];
}

impl PgStore.shared_root -> str {
    got = self.ask(f"select id from {self.at('shared')}");
    return got[0][0] if len(got) > 0 else "";
}

impl PgStore.inserting(b: Batch, fresh: int) -> Step {
    meta = self.at("meta");
    ids = [r.id for r in b.rows];
    return Step(
        statement=Statement(
            sql=f"insert into {self.at('rows')} (id, kind, type, data, src, dst, ord, version, "
                f"mark) "
                "select u.id, u.kind, u.type, u.data, u.src, u.dst, u.ord + u.made * (m.ord - $9), "
                "1, m.mark "
                f"from unnest($1, $2, $3, $4, $5, $6, $7, $8) as u(id, kind, type, data, src, dst, "
                f"ord, made), {meta} m where m.id = 1 "
                "on conflict (id) do nothing returning id",
            params=[
                texts(ids),
                texts([r.kind for r in b.rows]),
                texts([r.type_name for r in b.rows]),
                texts([r.data for r in b.rows]),
                texts([r.src for r in b.rows]),
                texts([r.dst for r in b.rows]),
                bigints([o if o >= 0 else r.ord for (o, r) in zip(b.ords, b.rows)]),
                bigints([1 if o >= 0 else 0 for o in b.ords]),
                bigint(fresh),
            ],
        ),
        wanted=ids,
        places=b.places,
        size=b.size,
    );
}

impl PgStore.updating(b: Batch) -> Step {
    ids = [r.id for r in b.rows];
    return Step(
        statement=Statement(
            sql=f"update {self.at('rows')} r set data = u.data, version = r.version + 1, mark = "
                f"m.mark from unnest($1, $2, $3) as u(id, data, version), {self.at('meta')} m "
                "where m.id = 1 and r.id = u.id and r.version = u.version returning r.id",
            params=[
                texts(ids),
                texts([r.data for r in b.rows]),
                bigints([r.version for r in b.rows]),
            ],
        ),
        wanted=ids,
        places=b.places,
        size=b.size,
    );
}

impl PgStore.removing(b: Batch) -> list[Step] {
    ids = [r.id for r in b.rows];
    return [
        Step(
            statement=Statement(
                sql=f"with d as (delete from {self.at('rows')} r using unnest($1, $2) as u(id, "
                    f"version) "
                    "where r.id = u.id and r.version = u.version returning r.id, r.type), "
                    f"g as (insert into {self.at('gone')} (id, mark) select d.id, m.mark from d, "
                    f"{self.at('meta')} m where m.id = 1) update {self.at('kinds')} k set n = k.n "
                    f"- c.n "
                    "from (select type, count(*) as n from d group by type) c where k.type = c.type",
                params=[texts(ids), bigints([r.version for r in b.rows])],
            ),
            size=b.size,
        ),
        Step(
            statement=Statement(
                sql=f"select id from {self.at('rows')} where id = any($1)", params=[texts(ids)]
            ),
            wanted=ids,
            places=b.places,
            unwanted=True,
            size=b.size,
        ),
    ];
}

impl PgStore.planned(w: Writing, token: str) -> list[Step] {
    fresh = len([r for r in w.rows if r.version == 0 and r.kind == "e" and r.ord < 0]);
    meta = self.at("meta");
    out: list[Step] = [
        Step(
            statement=Statement(
                sql=f"update {meta} set mark = mark + 1, ord = ord + $1 where id = 1 returning mark",
                params=[bigint(fresh)],
            ),
        ),
    ];
    made = Batch();
    changed = Batch();
    held: dict[str, bool] = {};
    more: dict[str, int] = {};
    nth = 0;
    for (place, r) in enumerate(w.rows) {
        if r.id in held
            or len(held) >= BATCH_ROWS
            or (len(held) > 0 and made.size + changed.size + len(r.data) > BATCH_BYTES)
        {
            if len(made.rows) > 0 {
                out.append(self.inserting(made, fresh));
            }
            if len(changed.rows) > 0 {
                out.append(self.updating(changed));
            }
            made = Batch();
            changed = Batch();
            held = {};
        }
        held[r.id] = True;
        into = made if r.version == 0 else changed;
        into.rows.append(r);
        into.places.append(place);
        into.size += 4 * len(r.data) + 200;
        if r.version == 0 {
            more[r.type_name] = more.get(r.type_name, 0) + 1;
            if r.kind == "e" and r.ord < 0 {
                into.ords.append(nth);
                nth += 1;
            } else {
                into.ords.append(-1);
            }
        }
    }
    if len(made.rows) > 0 {
        out.append(self.inserting(made, fresh));
    }
    if len(changed.rows) > 0 {
        out.append(self.updating(changed));
    }
    if len(more) > 0 {
        out.append(
            Step(
                statement=Statement(
                    sql=f"insert into {self.at('kinds')} as k (type, n) select * from unnest($1, "
                        f"$2) "
                        "on conflict (type) do update set n = k.n + excluded.n",
                    params=[texts(list(more.keys())), bigints(list(more.values()))],
                ),
            ),
        );
    }
    leaving = Batch();
    held = {};
    for (place, r) in enumerate(w.gone) {
        if r.id in held or len(held) >= BATCH_ROWS {
            out += self.removing(leaving);
            leaving = Batch();
            held = {};
        }
        held[r.id] = True;
        leaving.rows.append(r);
        leaving.places.append(len(w.rows) + place);
        leaving.size += 100;
    }
    if len(leaving.rows) > 0 {
        out += self.removing(leaving);
    }
    last = len(w.rows) + len(w.gone);
    if len(w.roots) > 0 {
        users = list(w.roots.keys());
        out.append(
            Step(
                statement=Statement(
                    sql=f"insert into {self.at('roots')} (caller, id) select * from unnest($1, $2) "
                        "on conflict (caller) do nothing returning 'the root of ' || caller",
                    params=[texts(users), texts(list(w.roots.values()))],
                ),
                wanted=["the root of " + u for u in users],
                places=[last + k for k in range(len(users))],
            ),
        );
    }
    if w.shared != "" {
        out.append(
            Step(
                statement=Statement(
                    sql=f"insert into {self.at('shared')} (one, id) values (1, $1) "
                        "on conflict (one) do nothing returning 'the shared root'",
                    params=[text(w.shared)],
                ),
                wanted=["the shared root"],
                places=[last + len(w.roots)],
            ),
        );
    }
    if len(w.shapes) > 0 {
        out.append(
            Step(
                statement=Statement(
                    sql=f"insert into {self.at('shapes')} (type, shape) select * from unnest($1, "
                        f"$2) "
                        "on conflict (type) do update set shape = excluded.shape",
                    params=[texts(list(w.shapes.keys())), texts(list(w.shapes.values()))],
                ),
            ),
        );
    }
    out.append(
        Step(
            statement=Statement(
                sql=f"insert into {self.at('writes')} (token, mark, at) select $1::uuid, mark, "
                    f"clock_timestamp() from {meta} where id = 1",
                params=[text(token)],
            ),
        ),
    );
    for sql in [
        f"delete from {self.at('gone')} where mark <= (select mark from {meta} where id = 1) - "
        f"{KEPT_GONE}",
        f"delete from {self.at('writes')} where token in (select token from {self.at('writes')} "
        f"where at < clock_timestamp() - interval '{KEPT_TOKENS}' order by at limit 100)",
    ] {
        out.append(Step(statement=Statement(sql=sql)));
    }
    return out;
}

impl PgStore.save(steps: list[Step], until: float) -> int {
    parts = flights(steps);
    more = BATCH_SECONDS * float(len(parts) - 1);
    forever {
        c = self.begun(until, self.transaction_seconds + more);
        mark = -1;
        busy = False;
        lost: list[tuple[int, str]] = [];
        done = False;
        try {
            for part in parts {
                got = c.run([s.statement for s in part], until);
                e = first_error(got);
                if e is not None and mark < 0 and e is got[0].error and e.code == "55P03" {
                    busy = True;
                    break;
                }
                if e is not None {
                    raise failed_with(f"nothing was saved: {e}");
                }
                if mark < 0 {
                    if len(got[0].rows) != 1 {
                        raise failed_with("nothing was saved: the store's meta table is empty");
                    }
                    mark = number(got[0].rows[0][0]);
                }
                for (s, r) in zip(part, got) {
                    back = {one[0]: True for one in r.rows} if len(s.wanted) > 0 else {};
                    for (place, id) in zip(s.places, s.wanted) {
                        if (id in back) == s.unwanted {
                            lost.append((place, id));
                        }
                    }
                }
            }
            if not busy {
                if len(lost) > 0 {
                    raise StoreConflict(ids=[id for (_place, id) in sorted(lost)]);
                }
                c.commit(until);
                done = True;
                return mark;
            }
        } except SqlError as no {
            raise failed_with(f"nothing was saved: {no}");
        } finally {
            if not done {
                self.undo(c);
            }
        }
        if time.monotonic() >= until {
            raise failed_with("nothing was saved: other saves held the store for too long");
        }
    }
}

impl PgStore.find(token: str, until: float) -> int {
    forever {
        c = self.begun(until, self.transaction_seconds);
        try {
            got = c.run(
                [
                    Statement(sql=f"select mark from {self.at('meta')} where id = 1 for update"),
                    Statement(
                        sql=f"select mark from {self.at('writes')} where token = $1::uuid",
                        params=[text(token)],
                    ),
                ],
                until,
            );
            e = got[0].error;
            if e is None {
                e = got[1].error;
                if e is None and len(got[0].rows) == 1 {
                    return number(got[1].rows[0][0]) if len(got[1].rows) > 0 else -1;
                }
            }
            if e is None or e.code != "55P03" {
                raise failed_with(f"the save could not be looked up: {e}");
            }
        } finally {
            self.undo(c);
        }
        if time.monotonic() >= until {
            raise Lost(why="other saves held the store for too long");
        }
    }
}

impl PgStore.look_up(token: str, until: float) -> int {
    forever {
        try {
            return self.find(token, until);
        } except Lost as e {
            if time.monotonic() + 0.2 >= until {
                raise e;
            }
        }
        time.sleep(0.2);
    }
}

impl PgStore.unknown(token: str) -> StoreError {
    self.pending = token;
    self.pending_since = time.monotonic();
    return failed_with(
        "the connection was lost during a save, which may or may not have been kept"
    );
}

impl PgStore.settled {
    if self.pending != "" and not self.stopped {
        if time.monotonic() - self.pending_since > TOKEN_KNOWN {
            self.stopped = True;
        } else {
            kept = -1;
            try {
                kept = self.find(self.pending, time.monotonic() + self.write_seconds);
            } except Lost as e {
                raise failed_with(f"an earlier save is still not known to be kept or not: {e}");
            } except Refused as no {
                raise failed_with(f"an earlier save is still not known to be kept or not: {no}");
            }
            if kept < 0 {
                self.pending = "";
            } else {
                self.stopped = True;
            }
        }
    }
    if self.stopped and self.on_unknown_kept == "exit" {
        sys.stderr.write(
            "pgstore: a save that this instance reported as failed was kept, or may have been, so "
            "the graph in its memory can't be trusted: ending the program so that it starts "
            "again\n",
        );
        sys.stderr.flush();
        os._exit(75);
    }
    if self.stopped {
        raise failed_with(
            "restart this instance: a save that it reported as failed was kept, or may have been, "
            "so the graph in its memory can't be trusted. The stored graph is whole",
        );
    }
}

impl PgStore.write(w: Writing) -> int {
    self.settled();
    token = secrets.token_hex(16);
    steps: list[Step] = [];
    try {
        steps = self.planned(w, token);
    } except ValueError as bad {
        raise failed_with(f"nothing was saved: {bad}");
    } except struct.error as bad {
        raise failed_with(f"nothing was saved: {bad}");
    }
    until = time.monotonic()
        + self.write_seconds
        + 2.0 * BATCH_SECONDS * float(len(flights(steps)) - 1);
    tries = 0;
    forever {
        tries += 1;
        why = "";
        sent = False;
        try {
            return self.save(steps, until);
        } except Lost as e {
            why = str(e);
            c = self.conn;
            sent = c is not None and c.commit_sent;
        } except Refused as no {
            raise failed_with(f"nothing was saved: {no}");
        } except ValueError as bad {
            raise failed_with(f"nothing was saved: {bad}");
        }
        if sent {
            kept = -1;
            try {
                kept = self.look_up(token, until);
            } except Lost {
                raise self.unknown(token);
            } except Refused {
                raise self.unknown(token);
            } except StoreError {
                raise self.unknown(token);
            }
            if kept >= 0 {
                return kept;
            }
        }
        if tries == 2 or time.monotonic() >= until {
            raise failed_with(f"nothing was saved: {why}");
        }
    }
}
