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

test "a password that would need SASLprep, or none, is refused" {
    for password in ["", "caf\u00e9", "a\tb", "a\x7f"] {
        assert refused(lambda { example(password).first() }), repr(password);
    }
}
