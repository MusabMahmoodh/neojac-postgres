def lost(work: Callable[[], any]) -> bool {
    try {
        work();
    } except Lost {
        return True;
    }
    return False;
}

test "messages are read whole however their bytes arrive" {
    data = message(b"D", b"abc") + message(b"Z", b"") + message(b"C", b"x" * 1000);
    for size in [1, 2, 4, 5, 7, 64, len(data)] {
        got: list[tuple[str, int]] = [];
        inc = Incoming();
        for k in range(0, len(data), size) {
            inc.add(data[k:k + size]);
            one = inc.take();
            while one is not None {
                got.append((one[0], len(one[1])));
                one = inc.take();
            }
        }
        assert got == [("D", 3), ("Z", 0), ("C", 1000)], f"{size}: {got}";
        assert inc.wanted() == 5;
    }
}

test "a message cut short is not read, and a size that can't be is refused" {
    inc = Incoming();
    inc.add(message(b"D", b"abcdef")[:-1]);
    assert inc.take() is None and inc.wanted() == 1;
    for head in [
        b"D\x00\x00\x00\x03",
        b"D\x7f\xff\xff\xff",
        b"D\xff\xff\xff\xff",
        b"\xff\x00\x00\x00\x04",
    ] {
        bad = Incoming();
        bad.add(head);
        assert lost(lambda { bad.take() }), repr(head);
    }
}

test "a row is held to its own lengths" {
    good = b"\x00\x02\x00\x00\x00\x03caf\x00\x00\x00\x00";
    assert row(good) == ["caf", ""];
    for bad in [
        b"",
        b"\x00",
        b"\x00\x01",
        b"\x00\x01\x00\x00\x00\x05ab",
        b"\x00\x01\xff\xff\xff\xff",
        b"\x00\x01\x00\x00\x00\x01\xff",
        good + b"x",
    ] {
        assert lost(lambda { row(bad) }), repr(bad);
    }
}

test "values are sent beside the SQL, never in it" {
    hostile = "'; drop table rows; --";
    sent = encode(Statement(sql="select $1", params=[text(hostile)]));
    parsed = Incoming();
    parsed.add(sent);
    kinds: list[str] = [];
    one = parsed.take();
    while one is not None {
        kinds.append(one[0]);
        assert (hostile.encode("utf-8") in one[1]) == (one[0] == "B"), one[0];
        one = parsed.take();
    }
    assert kinds == ["P", "B", "E", "S"];
}

test "a zero byte is refused before anything is sent" {
    for make in [lambda { text("a\x00b") }, lambda { texts(["a", "\x00"]) }] {
        refused = False;
        try {
            make();
        } except ValueError {
            refused = True;
        }
        assert refused;
    }
    assert text("\\u0000").value == b"\\u0000";
}

test "lists are sent as Postgres's binary arrays" {
    assert texts([]).value == bytes(8) + b"\x00\x00\x00\x19";
    assert texts(["ab", ""]).value
        == b"\x00\x00\x00\x01\x00\x00\x00\x00\x00\x00\x00\x19\x00\x00\x00\x02\x00\x00\x00\x01"
            + b"\x00\x00\x00\x02ab\x00\x00\x00\x00";
    assert bigints([-1]).value[-12:] == b"\x00\x00\x00\x08" + b"\xff" * 8;
}
