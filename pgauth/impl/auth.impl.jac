impl num(value: float) -> Param {
    return text(repr(value));
}

impl PgBook.postinit {
    self.turn = threading.Lock();
    self.key = b"";
}

impl PgBook.at(table: str) -> str {
    return self.schema + "." + table;
}

impl PgBook.connected(until: float) -> Connection {
    c = self.conn;
    if c.state == "I" and time.monotonic() - c.used_at > self.reconnect_after_idle_seconds {
        c.close();
    }
    if c.state != "I" {
        c.open(min(until, time.monotonic() + self.connect_seconds));
    }
    return c;
}

impl PgBook.asked(statements: list[Statement]) -> list[Result] {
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
                        raise BookError("the accounts could not be read or kept: " + str(refused));
                    }
                }
                return got;
            } except Lost as e {
                self.conn.close();
                if tries == 2 or time.monotonic() >= until {
                    raise BookError("the accounts could not be reached: " + str(e));
                }
            } except Refused as no {
                raise BookError("the accounts could not be reached: " + str(no));
            }
        }
    }
}

impl PgBook.rows(sql: str, params: list[Param] = []) -> list[list[str]] {
    return self.asked([Statement(sql=sql, params=params)])[0].rows;
}

impl PgBook.lay_out {
    k = "text collate \"C\"";
    self.asked([
        Statement(sql="begin"),
        Statement(
            sql="select pg_advisory_xact_lock(hashtext($1))", params=[text("pgauth." + self.schema)]
        ),
        Statement(sql=f"create schema if not exists {self.schema}"),
        Statement(
            sql=f"create table if not exists {self.at('users')} (username {k} primary key, email "
                f"{k} not "
                "null default '', password text not null, created float8 not null, checked boolean "
                "not null default false)",
        ),
        Statement(
            sql=f"create unique index if not exists users_email on {self.at('users')} (email) "
                f"where email "
                "<> ''",
        ),
        Statement(
            sql=f"create table if not exists {self.at('identities')} (provider {k} not null, "
                f"external_id {k} not null, user_id {k} not null unique, created float8 not null, "
                f"primary key "
                "(provider, external_id))",
        ),
        Statement(
            sql=f"create table if not exists {self.at('sessions')} (token_hash {k} primary key, "
                f"user_id {k} not null, expires float8 not null)",
        ),
        Statement(
            sql=f"create index if not exists sessions_user on {self.at('sessions')} (user_id)"
        ),
        Statement(
            sql=f"create table if not exists {self.at('devices')} (code {k} primary key, key {k} "
                f"not null unique, answered boolean not null, user_id {k} not null, expires float8 "
                f"not null)",
        ),
        Statement(
            sql=f"create table if not exists {self.at('links')} (token_hash {k} primary key, "
                f"user_id {k} "
                "not null, purpose text not null, expires float8 not null)",
        ),
        Statement(
            sql=f"create table if not exists {self.at('meta')} (name {k} primary key, value text "
                f"not null)",
        ),
        Statement(
            sql=f"insert into {self.at('meta')} (name, value) values ('away_key', $1) on conflict "
                f"do nothing",
            params=[text(secrets.token_hex(32))],
        ),
        Statement(sql="commit"),
    ]);
    self.key = bytes.fromhex(
        self.rows(f"select value from {self.at('meta')} where name = 'away_key'")[0][0]
    );
}

impl PgBook.session(key: str) -> tuple[str, float] | None {
    for r in self.rows(
        f"select user_id, expires::text from {self.at('sessions')} where token_hash = $1",
        [text(key)],
    ) {
        return (r[0], float(r[1]));
    }
    return None;
}

impl PgBook.begin(key: str, user: str, expires: float, now: float) {
    self.asked([
        Statement(
            sql=f"delete from {self.at('sessions')} where expires <= $1::float8", params=[num(now)]
        ),
        Statement(
            sql=f"insert into {self.at('sessions')} (token_hash, user_id, expires) values ($1, $2, "
                f"$3::float8)",
            params=[text(key), text(user), num(expires)],
        ),
    ]);
}

impl PgBook.end(key: str) {
    self.rows(f"delete from {self.at('sessions')} where token_hash = $1", [text(key)]);
}

impl PgBook.account(name: str) -> tuple[str, str] | None {
    for r in self.rows(
        f"select username, password from {self.at('users')} where username = $1 or (email <> '' "
        f"and "
        "email = $1) order by username = $1 desc limit 1",
        [text(name)],
    ) {
        return (r[0], r[1]);
    }
    return None;
}

impl PgBook.add(username: str, email: str, password: str, now: float) -> bool {
    return len(
        self.rows(
            f"insert into {self.at('users')} (username, email, password, created) select $1, $2, "
            f"$3, $4::float8 where not exists (select 1 from {self.at('users')} where username = "
            f"$1 or "
            "($2 <> '' and email = $2)) on conflict do nothing returning username",
            [text(username), text(email), text(password), num(now)],
        ),
    )
        == 1;
}

impl PgBook.known(provider: str, external_id: str) -> str {
    for r in self.rows(
        f"select user_id from {self.at('identities')} where provider = $1 and external_id = $2",
        [text(provider), text(external_id)],
    ) {
        return r[0];
    }
    return "";
}

impl PgBook.identity(provider: str, external_id: str, user: str, now: float) -> str {
    got = self.asked([
        Statement(
            sql=f"insert into {self.at('identities')} (provider, external_id, user_id, created) "
                f"values "
                "($1, $2, $3, $4::float8) on conflict do nothing",
            params=[text(provider), text(external_id), text(user), num(now)],
        ),
        Statement(
            sql=f"select user_id from {self.at('identities')} where provider = $1 and external_id "
                f"= $2",
            params=[text(provider), text(external_id)],
        ),
    ]);
    return got[1].rows[0][0] if len(got[1].rows) > 0 else user;
}

impl PgBook.identities(provider: str) -> list[str] {
    return [
        r[0]
        for r in self.rows(
            f"select external_id from {self.at('identities')} where provider = $1 order by created",
            [text(provider)],
        )
    ];
}

impl PgBook.away_key -> bytes {
    return self.key;
}

impl PgBook.expect(code: str, key: str, expires: float, now: float) -> bool {
    got = self.asked([
        Statement(
            sql=f"delete from {self.at('devices')} where expires <= $1::float8", params=[num(now)]
        ),
        Statement(
            sql=f"insert into {self.at('devices')} (code, key, answered, user_id, expires) values "
                f"($1, $2, "
                "false, '', $3::float8) on conflict do nothing returning code",
            params=[text(code), text(key), num(expires)],
        ),
    ]);
    return len(got[1].rows) == 1;
}

impl PgBook.decide(code: str, user: str, now: float) -> bool {
    return len(
        self.rows(
            f"update {self.at('devices')} set answered = true, user_id = $2 where code = $1 and "
            f"not "
            "answered and expires > $3::float8 returning code",
            [text(code), text(user), num(now)],
        ),
    )
        == 1;
}

impl PgBook.collect(key: str, now: float) -> tuple[bool, str] | None {
    got = self.asked([
        Statement(
            sql=f"delete from {self.at('devices')} where key = $1 and expires > $2::float8 and "
                f"answered "
                "returning user_id",
            params=[text(key), num(now)],
        ),
        Statement(
            sql=f"select user_id from {self.at('devices')} where key = $1 and expires > $2::float8",
            params=[text(key), num(now)],
        ),
    ]);
    if len(got[0].rows) > 0 {
        return (True, got[0].rows[0][0]);
    }
    if len(got[1].rows) > 0 {
        return (False, got[1].rows[0][0]);
    }
    return None;
}

impl PgBook.address(user: str) -> tuple[str, bool] {
    for r in self.rows(
        f"select email, checked::text from {self.at('users')} where username = $1", [text(user)]
    ) {
        return (r[0], r[1] == "true");
    }
    return ("", False);
}

impl PgBook.give_address(user: str, email: str) -> bool {
    return len(
        self.rows(
            f"update {self.at('users')} set email = $2 where username = $1 and email = '' and not "
            f"exists (select 1 from {self.at('users')} where email = $2) returning username",
            [text(user), text(email)],
        ),
    )
        == 1;
}

impl PgBook.link(key: str, user: str, purpose: str, expires: float, now: float) {
    self.asked([
        Statement(
            sql=f"delete from {self.at('links')} where expires <= $1::float8", params=[num(now)]
        ),
        Statement(
            sql=f"insert into {self.at('links')} (token_hash, user_id, purpose, expires) values "
                f"($1, $2, "
                "$3, $4::float8)",
            params=[text(key), text(user), text(purpose), num(expires)],
        ),
    ]);
}

impl PgBook.check(key: str, now: float) -> str {
    for r in self.rows(
        f"with f as (delete from {self.at('links')} where token_hash = $1 and purpose = 'check' "
        f"and expires > $2::float8 returning user_id), u as (update {self.at('users')} set checked "
        f"= true where username in (select user_id from f) returning username), d as (delete from "
        f"{self.at('links')} where user_id in (select user_id from f) and purpose = 'check') "
        f"select "
        "user_id from f",
        [text(key), num(now)],
    ) {
        return r[0];
    }
    return "";
}

impl PgBook.reset(key: str, password: str, now: float) -> str {
    for r in self.rows(
        f"with f as (delete from {self.at('links')} where token_hash = $1 and purpose = 'reset' "
        f"and expires > $3::float8 returning user_id), u as (update {self.at('users')} set "
        f"password = $2, "
        "checked = true where username in (select user_id from f) returning username), s as "
        "(delete "
        f"from {self.at('sessions')} where user_id in (select user_id from f)), d as (delete from "
        f"{self.at('links')} where user_id in (select user_id from f)) select user_id from f",
        [text(key), text(password), num(now)],
    ) {
        return r[0];
    }
    return "";
}

impl PgAuth.open_book(host: dyn AuthHost) -> dyn Book {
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
    url = host.secret(self.url);
    if url == "" {
        raise DataError(
            path="",
            problem=f"has no address: set {self.url.variable} to "
                f"postgresql://user:password@host/database",
        );
    }
    try {
        book = PgBook(
            conn=Connection(
                address=parse_address(url, self.tls),
                ca_file=self.ca_file,
                silence=self.silence_seconds,
            ),
            schema=name,
            connect_seconds=self.connect_seconds,
            call_seconds=self.call_seconds,
            reconnect_after_idle_seconds=self.reconnect_after_idle_seconds,
        );
        book.lay_out();
        return book;
    } except Refused as e {
        raise DataError(path="", problem=f"can't be used: {e}");
    } except BookError as e {
        raise DataError(path="", problem=f"can't be used: {e}");
    }
}
