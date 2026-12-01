impl soon -> float {
    return time.monotonic() + 30.0;
}

impl one(c: Connection, s: Statement) -> str {
    got = c.run([s], soon())[0];
    e = got.error;
    if e is not None {
        raise e;
    }
    return got.rows[0][0];
}

impl values(c: Connection) {
    for v in [
        "",
        "caf\u00e9 \U0001f418",
        "'; drop table x; -- \" \\ $1",
        "{\"b\": 1,  \"a\": \"\\u0000\"}",
        "{1,NULL}",
    ] {
        assert one(c, Statement(sql="select $1", params=[text(v)])) == v, repr(v);
    }
    items = ["", "a,b", "{\"x\"}", "NULL", "\u00e9"];
    got = c.run(
        [
            Statement(
                sql="select u.t from unnest($1) with ordinality u(t, n) order by u.n",
                params=[texts(items)],
            ),
            Statement(sql="select count(*) from unnest($1) u", params=[texts([])]),
            Statement(
                sql="select min(u), max(u) from unnest($1) u",
                params=[bigints([-9223372036854775807, 9223372036854775807])],
            ),
        ],
        soon(),
    );
    assert [r[0] for r in got[0].rows] == items, str(got[0].rows);
    assert got[1].rows == [["0"]];
    assert got[2].rows == [["-9223372036854775807", "9223372036854775807"]], str(got[2].rows);
    many = [f"id{n}" for n in range(100000)];
    assert one(c, Statement(sql="select count(*) from unnest($1) u", params=[texts(many)]))
        == "100000";
    print("values ok");
}

impl large(c: Connection) {
    big = "\u00e9" * 10000000;
    assert one(c, Statement(sql="select $1", params=[text(big)])) == big;
    began = time.monotonic();
    got = c.run(
        [Statement(sql="select n, repeat('x', 40) from generate_series(1, 200000) n")], soon()
    )[0];
    assert len(got.rows) == 200000 and got.rows[199999][0] == "200000";
    sys.stderr.write(f"200000 rows in {time.monotonic() - began:.2f} s\n");
    print("large ok");
}

impl errors(c: Connection) {
    got = c.run(
        [
            Statement(sql="do $$ begin raise notice 'hello'; end $$"),
            Statement(sql="select 1 / 0"),
            Statement(sql="select 'after'"),
        ],
        soon(),
    );
    e = got[1].error;
    assert e is not None and e.code == "22012";
    assert got[0].error is None and got[2].rows == [["after"]] and c.state == "I";
    c.run([Statement(sql="begin"), Statement(sql="select 1 / 0")], soon());
    assert c.state == "E";
    try {
        c.commit(soon());
        assert False, "a failed transaction was committed";
    } except SqlError as refusal {
        assert refusal.code == "25P01";
    }
    assert c.run([Statement(sql="commit")], soon())[0].tag == "ROLLBACK" and c.state == "I";
    print("errors ok");
}

impl saved(c: Connection) {
    c.run([Statement(sql="begin"), Statement(sql="insert into probe values (1)")], soon());
    try {
        c.commit(soon());
        print("committed");
    } except Lost as e {
        print("lost:", e, "| COMMIT sent:", c.commit_sent);
    }
}
