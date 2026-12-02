import hashlib;

glob OURS: str = "rOprNGfwEbeRWgbNEkqO",
     THEIRS: str = "%hvYDpWUa2RaTCAfuxFIlj)hNlF$k0",
     SALT: str = "W22ZaJ0SNY7soEsUEjb6gQ==",
     SIGNED: bytes = b"v=6rriTRBi23WpRR/wtup+mMhUZUn/dB5nLTJRsjl95G4=";

def example(password: str = "pencil") -> Scram {
    return Scram(password=password, nonce=OURS, user="user");
}

def refused(work: Callable[[], any]) -> bool {
    try {
        work();
    } except Refused {
        return True;
    }
    return False;
}

def first_reply -> bytes {
    return f"r={OURS}{THEIRS},s={SALT},i=4096".encode("ascii");
}

test "the example of RFC 7677" {
    s = example();
    assert s.first() == b"n,,n=user,r=rOprNGfwEbeRWgbNEkqO";
    assert s.answer(first_reply())
        == f"c=biws,r={OURS}{THEIRS},p=dHzbZapWIk4jUhN+Ute9ytag9zjfMHgsqmmiz7AndVQ=".encode(
            "ascii"
        );
    s.check(SIGNED);
    assert s.checked;
    assert "pencil" not in repr(s);
}

test "a server that does not know the password is refused" {
    for said in [
        b"v=",
        b"v=AAAA",
        b"v=" + b"A" * 43 + b"=",
        b"e=other-error",
        b"",
        b"v=!!",
        b"\xff",
    ] {
        s = example();
        s.answer(first_reply());
        assert refused(lambda { s.check(said) }), repr(said);
        assert not s.checked;
    }
    early = example();
    assert refused(lambda { early.check(SIGNED) });
    assert refused(lambda { early.check(b"v=") });
}

test "a first reply that is not SCRAM's is refused" {
    for said in [
        f"r={THEIRS},s={SALT},i=4096",
        f"r={OURS},s={SALT},i=4096",
        f"r=x{OURS}{THEIRS},s={SALT},i=4096",
        f"m=x,r={OURS}{THEIRS},s={SALT},i=4096",
        f"r={OURS}{THEIRS},s={SALT}",
        f"r={OURS}{THEIRS},s=,i=4096",
        f"r={OURS}{THEIRS},s=*,i=4096",
        f"r={OURS}{THEIRS},s={SALT},i=0",
        f"r={OURS}{THEIRS},s={SALT},i=-1",
        f"r={OURS}{THEIRS},s={SALT},i=4095",
        f"r={OURS}{THEIRS},s={SALT},i=",
        f"r={OURS}{THEIRS},s={SALT},i=100001",
        f"r={OURS}{THEIRS},s={SALT},i=99999999999999999999",
        "",
    ] {
        s = example();
        assert refused(lambda { s.answer(said.encode("ascii")) }), said;
    }
}

test "the channel binding is in the final message, and in what both sides sign" {
    s = Scram(
        password="pencil",
        nonce=OURS,
        user="user",
        header="p=tls-server-end-point,,",
        binding=b"abc",
    );
    assert s.first() == b"p=tls-server-end-point,,n=user,r=rOprNGfwEbeRWgbNEkqO";
    said = s.answer(first_reply()).decode("ascii");
    assert said.startswith("c=cD10bHMtc2VydmVyLWVuZC1wb2ludCwsYWJj,r="), said;
    plain = example().answer(first_reply()).decode("ascii");
    assert plain.split(",p=")[1] != said.split(",p=")[1];
    assert Scram(password="pencil", nonce=OURS, user="user", header="y,,").answer(
        first_reply()
    ).decode("ascii").startswith("c=eSws,");
}

test "a certificate's hash follows its signature's algorithm" {
    head = b"\x30\x1a\x30\x03\x02\x01\x01\x30\x0b\x06\x09";
    rsa256 = head + bytes.fromhex("2a864886f70d01010b") + b"\x03\x02\x00\x00";
    assert end_point_hash(rsa256) == hashlib.sha256(rsa256).digest();
    rsa384 = head + bytes.fromhex("2a864886f70d01010c") + b"\x03\x02\x00\x00";
    assert end_point_hash(rsa384) == hashlib.sha384(rsa384).digest();
    sha1 = head + bytes.fromhex("2a864886f70d010105") + b"\x03\x02\x00\x00";
    assert end_point_hash(sha1) == hashlib.sha256(sha1).digest();
    other = head + bytes.fromhex("2b6570ffffffffff00") + b"\x03\x02\x00\x00";
    for bad in [other, b"", b"\x30", b"\x31\x00", head, b"\x30\x8f\x00"] {
        assert end_point_hash(bad) is None, repr(bad);
    }
}

test "a password that would need SASLprep, or none, is refused" {
    for password in ["", "caf\u00e9", "a\tb", "a\x7f"] {
        assert refused(lambda { example(password).first() }), repr(password);
    }
}
