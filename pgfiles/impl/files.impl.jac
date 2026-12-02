impl kept_of(r: list[str]) -> Kept {
    return Kept(id=r[0], size=int(r[1]), ctype=r[2], made=float(r[3]), whole=r[4] == "true");
}

impl PgFiles.postinit {
    self.conn = None;
    self.turn = threading.Lock();
}

impl PgFiles.checked {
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
    if self.piece_kib < 64 or self.piece_kib > 16384 {
        raise DataError(path="the setting piece_kib", problem="must be 64 to 16384");
    }
}

impl PgFiles.at(table: str) -> str {
    return self.schema + "." + table;
}

impl PgFiles.connected(until: float) -> Connection {
    c = self.conn;
    if c is None {
        raise Lost(why="the files are not open");
    }
    if c.state == "I" and time.monotonic() - c.used_at > self.reconnect_after_idle_seconds {
        c.close();
    }
    if c.state != "I" {
        c.open(min(until, time.monotonic() + self.connect_seconds));
    }
    return c;
}

impl PgFiles.asked(statements: list[Statement]) -> list[Result] {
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
                        raise FilesError("the files could not be read or kept: " + str(refused));
                    }
                }
                return got;
            } except Lost as e {
                c = self.conn;
                if c is not None {
                    c.close();
                }
                if tries == 2 or time.monotonic() >= until {
                    raise FilesError("the files could not be reached: " + str(e));
                }
            } except Refused as no {
                raise FilesError("the files could not be reached: " + str(no));
            }
        }
    }
}

impl PgFiles.rows(sql: str, params: list[Param] = []) -> list[list[str]] {
    return self.asked([Statement(sql=sql, params=params)])[0].rows;
}

impl PgFiles.lay_out {
    k = "text collate \"C\"";
    self.asked([
        Statement(sql="begin"),
        Statement(
            sql="select pg_advisory_xact_lock(hashtext($1))",
            params=[text("pgfiles." + self.schema)],
        ),
        Statement(sql=f"create schema if not exists {self.schema}"),
        Statement(
            sql=f"create table if not exists {self.at('files')} (id {k} primary key, ctype text "
                f"not null, "
                "size bigint not null, made float8 not null, whole boolean not null)",
        ),
        Statement(
            sql=f"create table if not exists {self.at('pieces')} (id {k} not null, at bigint not "
                f"null, data "
                "bytea not null, primary key (id, at))",
        ),
        Statement(sql="commit"),
    ]);
}

impl PgFiles.open(host: dyn Host) {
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
        self.conn = Connection(
            address=parse_address(url, self.tls), ca_file=self.ca_file, silence=self.silence_seconds
        );
        self.lay_out();
    } except Refused as e {
        raise DataError(path="", problem=f"can't be used: {e}");
    } except FilesError as e {
        raise DataError(path="", problem=f"can't be used: {e}");
    }
}

impl PgFiles.kept_as -> str {
    return "postgres:" + self.schema;
}

impl PgFiles.piece -> int {
    return self.piece_kib * 1024;
}

impl PgFiles.begin(id: str, ctype: str) {
    made = self.rows(
        f"insert into {self.at('files')} (id, ctype, size, made, whole) values ($1, $2, 0, "
        f"extract(epoch "
        "from clock_timestamp())::float8, false) on conflict do nothing returning id",
        [text(id), text(ctype)],
    );
    if len(made) == 0 {
        raise ValueError(f"the file {id} is kept already");
    }
}

impl PgFiles.append(id: str, offset: int, piece: bytes) -> int {
    got = self.rows(
        f"with f as (select size, whole from {self.at('files')} where id = $1 for update), p as "
        f"(insert into {self.at('pieces')} (id, at, data) select $1, $2, $3 from f where not "
        f"f.whole and f.size = $2 and length($3) > 0 on conflict do nothing returning length(data) "
        f"as n), u as (update {self.at('files')} set size = size + (select n from p) where id = $1 "
        f"and exists (select 1 "
        "from p) returning size) select coalesce((select whole from f)::text, ''), "
        "coalesce((select size from u), (select size from f), 0)::text",
        [text(id), bigint(offset), bytea(piece)],
    );
    if len(got) == 0 or got[0][0] == "" or got[0][0] == "true" {
        raise LookupError(f"no file {id} is being written");
    }
    return int(got[0][1]);
}

impl PgFiles.finish(id: str) -> Kept {
    got = self.rows(
        f"update {self.at('files')} set whole = true where id = $1 returning {COLUMNS}", [text(id)]
    );
    if len(got) == 0 {
        raise LookupError(f"no file {id}");
    }
    return kept_of(got[0]);
}

impl PgFiles.stat(id: str) -> Kept | None {
    for r in self.rows(f"select {COLUMNS} from {self.at('files')} where id = $1", [text(id)]) {
        return kept_of(r);
    }
    return None;
}

impl PgFiles.read(id: str, start: int, most: int) -> bytes {
    got = self.asked([
        Statement(sql=f"select {COLUMNS} from {self.at('files')} where id = $1", params=[text(id)]),
        Statement(
            sql=f"select p.at::text, p.data from {self.at('pieces')} p where p.id = $1 and p.at < "
                "$2 + $3 and p.at + length(p.data) > $2 order by p.at",
            params=[text(id), bigint(start), bigint(max(0, most))],
        ),
    ]);
    if len(got[0].rows) == 0 or got[0].rows[0][4] != "true" {
        raise LookupError(f"no file {id}");
    }
    k = kept_of(got[0].rows[0]);
    if start >= k.size or most <= 0 {
        return b"";
    }
    wanted = min(most, k.size - start);
    out = bytearray();
    for r in got[1].rows {
        at = int(r[0]);
        data = unhexed(r[1]);
        out.extend(data[max(0, start - at):]);
    }
    return bytes(out[0:wanted]);
}

impl PgFiles.drop(ids: list[str]) {
    if len(ids) == 0 {
        return;
    }
    self.asked([
        Statement(sql=f"delete from {self.at('pieces')} where id = any($1)", params=[texts(ids)]),
        Statement(sql=f"delete from {self.at('files')} where id = any($1)", params=[texts(ids)]),
    ]);
}

impl PgFiles.every -> Iterator[Kept] {
    all = [
        kept_of(r)
        for r in self.rows(f"select {COLUMNS} from {self.at('files')} order by made")
    ];
    for k in all {
        yield k;
    }
}
