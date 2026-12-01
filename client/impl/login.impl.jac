impl Scram.postinit {
    self.signature = b"";
    self.checked = False;
}

impl Scram.__repr__ -> str {
    return "Scram(...)";
}

impl ascii_text(said: bytes) -> str {
    try {
        return said.decode("ascii");
    } except UnicodeDecodeError {
        raise Refused(why="the server's login message is not SCRAM's");
    }
}

impl decoded(s: str) -> bytes {
    try {
        return base64.b64decode(s, validate=True);
    } except ValueError {
        raise Refused(why="the server's login message is not SCRAM's");
    }
}

impl Scram.bare -> str {
    return f"n={self.user},r={self.nonce}";
}

impl Scram.first -> bytes {
    if self.password == "" {
        raise Refused(why="the address has no password");
    }
    if not all([" " <= c and c <= "~" for c in self.password]) {
        raise Refused(why="the password has a character that is not printable ASCII");
    }
    return ("n,," + self.bare()).encode("ascii");
}

impl Scram.answer(said: bytes) -> bytes {
    first = ascii_text(said);
    parts = first.split(",");
    if len(parts) != 3
        or not parts[0].startswith("r=")
        or not parts[1].startswith("s=")
        or not parts[2].startswith("i=")
    {
        raise Refused(why="the server's login message is not SCRAM's");
    }
    nonce = parts[0][2:];
    if not nonce.startswith(self.nonce) or len(nonce) == len(self.nonce) {
        raise Refused(why="the server's nonce does not add to ours");
    }
    salt = decoded(parts[1][2:]);
    count = parts[2][2:];
    if len(salt) == 0
        or count == ""
        or len(count) > 9
        or not all([c in "0123456789" for c in count])
    {
        raise Refused(why="the server's login message is not SCRAM's");
    }
    rounds = int(count);
    if rounds < FEWEST_ROUNDS or rounds > MOST_ROUNDS {
        raise Refused(
            why=f"the server asks for {rounds} SCRAM rounds, which must be {FEWEST_ROUNDS} to "
                f"{MOST_ROUNDS}",
        );
    }
    last = "c=biws,r=" + nonce;
    signed = f"{self.bare()},{first},{last}".encode("ascii");
    salted = hashlib.pbkdf2_hmac("sha256", self.password.encode("ascii"), salt, rounds);
    key = hmac.digest(salted, b"Client Key", "sha256");
    mine = hmac.digest(hashlib.sha256(key).digest(), signed, "sha256");
    proof = bytes([a ^ b for (a, b) in zip(key, mine)]);
    self.signature = hmac.digest(hmac.digest(salted, b"Server Key", "sha256"), signed, "sha256");
    return f"{last},p={base64.b64encode(proof).decode('ascii')}".encode("ascii");
}

impl Scram.check(said: bytes) {
    last = ascii_text(said);
    if len(self.signature) != 32
        or not last.startswith("v=")
        or not hmac.compare_digest(decoded(last[2:]), self.signature)
    {
        raise Refused(why="the server did not prove that it knows the password");
    }
    self.checked = True;
}
