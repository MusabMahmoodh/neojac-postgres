impl ClientSuite.postinit {
    self.pg = Postgres(w=self.w, port=self.port, tls=True);
    self.programs = [];
    self.slowest = [];
}

impl ClientSuite.expect(
    what: str,
    want: str,
    step: str,
    url: str,
    ca: str = "",
    tls: str = "verify",
    hostile: str = "",
    cut: str = "",
) {
    for program in self.programs {
        fake = Hostile(port=self.port + 1, mode=hostile, password=self.pg.password);
        proxy = Proxy(port=self.port + 1, server_port=self.port, mode=cut);
        if hostile != "" {
            fake.start();
        }
        if cut != "" {
            proxy.start();
        }
        got = run(
            [program, step], env={"PROBE_URL": url, "PROBE_CA": ca, "PROBE_TLS": tls}, limit=20.0
        );
        if hostile != "" {
            fake.stop();
        }
        proved = True;
        if cut != "" {
            proxy.stop();
            proved = ("dropped" if cut == "reply" else "cut") in proxy.log;
        }
        secret = self.pg.password in got.out + got.err;
        ok = want in got.out
            and got.out.endswith("in time\n")
            and not secret
            and proved
            and "\x1b" not in got.out
            and len(got.out) < 600;
        detail = shown(got.out, self.pg.password)
            if ok
            else shown(
                f"{got.out} {got.err} password shown: {secret}, cut proved: {proved}",
                self.pg.password,
            );
        self.checks.note(ok, f"{what} ({os.path.basename(program)[:12]})", detail);
        if step == "large" {
            self.slowest.append(got.err.strip());
        }
    }
}

impl client_tests(w: Work, checks: Checks, port: int) {
    s = ClientSuite(w=w, checks=checks, port=port);
    w.library("pgclient");
    shutil.copytree("client_probe", w.at("client_probe"));
    for space in ["nat", "py"] {
        got = run([w.neojac, "check", "--space", space], cwd=w.at("client_probe"));
        checks.note(got.code == 0, f"the client checks for the space {space}", got.err[:600]);
    }
    s.programs = [w.build(w.at("client_probe"), app) for app in ["clientnative", "clientpython"]];
    for name in ["ca", "otherca"] {
        authority(w, name);
    }
    certificate(w, "good", "DNS:localhost,IP:127.0.0.1");
    certificate(w, "wronghost", "DNS:db.example.org");
    certificate(
        w,
        "expired",
        "DNS:localhost,IP:127.0.0.1",
        ["-not_before", "20250101000000Z", "-not_after", "20250201000000Z"],
    );
    pg = s.pg;
    try {
        pg.make();
        pg.sql("app", "create table probe (n int); grant insert on probe to app");
        ca = w.at("ca.crt");
        url = pg.url("localhost");
        refused = "refused: the server's certificate was refused";
        s.expect("a good login and values", "open\nvalues ok\n", "values", url, ca);
        s.expect("large values", "open\nlarge ok\n", "large", url, ca);
        s.expect("errors and notices", "open\nerrors ok\n", "errors", url, ca);
        s.expect("an IP address", "open\n", "none", pg.url(), ca);
        s.expect(
            "a server that does not answer a statement",
            "lost: the server took too long to answer",
            "sleep",
            url,
            ca,
        );
        s.expect(
            "a wrong password",
            "refused: the server refused the login",
            "none",
            f"postgres://app:wrong@localhost:{port}/app",
            ca,
        );
        s.expect("another CA", refused, "none", url, w.at("otherca.crt"));
        s.expect("the system's CAs only", refused, "none", url);
        s.expect(
            "a CA file that is not there",
            "refused: the CA file could not be read",
            "none",
            url,
            w.at("none"),
        );
        s.expect(
            "nothing listens",
            "lost: the server could not be reached",
            "none",
            pg.url("127.0.0.1", port + 1),
            ca,
        );
        s.expect(
            "no such host",
            "lost: the server's host name was not found",
            "none",
            pg.url("no-such-host.invalid"),
            ca,
        );
        for name in ["wronghost", "expired"] {
            pg.use(name);
            pg.reload();
            s.expect(f"a certificate: {name}", refused, "none", url, ca);
        }
        pg.use("good");
        pg.sql("postgres", "alter system set ssl = off");
        pg.reload();
        s.expect("a server without TLS", "refused: the server does not offer TLS", "none", url, ca);
        plain = pg.url("127.0.0.1", port + 1);
        not_scram = "refused: the server does not ask for a SCRAM";
        late = "lost: connecting to the server took too long";
        for (mode, want) in [
            ("good", "open\n"),
            ("signature", "refused: the server did not prove"),
            ("nonce", "refused: the server's nonce"),
            ("rounds", "refused: the server asks for 500000000"),
            ("no-final", "refused: the server's login steps"),
            ("md5", not_scram),
            ("cleartext", not_scram),
            ("no-password", not_scram),
            ("huge", "lost: the server sent a message of a size"),
            ("silent", late),
            ("drip", late),
            ("not-a-server", "lost: the server sent a message of a size"),
            ("few-rounds", "refused: the server asks for 1 SCRAM rounds"),
            ("large-login", "lost: the server sent a message of a size"),
            ("noisy", "refused: the server refused the login: ?[2J?fake line!!!"),
        ] {
            s.expect(f"a made-up server: {mode}", want, "none", plain, tls="off", hostile=mode);
        }
        s.expect(
            "COMMIT that is answered with ROLLBACK",
            "open\nsql error: the server answered ROLLBACK to COMMIT (40000)\n",
            "commit",
            plain,
            tls="off",
            hostile="rollback",
        );
        for (mode, want) in [
            ("extra", "lost: the server sent "),
            ("early", "open\nlost: the server sent a state where none can be\n"),
            ("twice", "open\nlost: the server sent an answer that is not this statement's\n"),
            ("more", "open\nlost: the server sent more than was asked\n"),
        ] {
            s.expect(f"replies out of step: {mode}", want, "two", plain, tls="off", hostile=mode);
        }
        for (mode, want) in [
            ("inject", "lost: the connection to the server failed"),
            ("tls-silent", late),
            ("tls-drip", late),
        ] {
            s.expect(f"before TLS is up: {mode}", want, "none", plain, ca, hostile=mode);
        }
        for (mode, kept) in [("before", "0"), ("part", "0"), ("reply", "2")] {
            pg.sql("app", "truncate probe");
            s.expect(
                f"cut at COMMIT: {mode}", "COMMIT sent: True", "commit", plain, tls="off", cut=mode
            );
            time.sleep(1.0);
            rows = pg.sql("app", "select count(*) from probe");
            checks.note(rows == kept, f"rows the database kept after '{mode}'", f"{rows} of 2");
        }
        print("; ".join(s.slowest));
    } finally {
        pg.stop();
    }
}
