impl Checks.note(ok: bool, what: str, detail: str = "") {
    self.ran += 1;
    if not ok {
        self.failed += 1;
    }
    print(f"{'ok' if ok else 'FAILED'}: {what}{': ' + detail if detail != '' else ''}");
    sys.stdout.flush();
}

impl needed(name: str) -> str {
    got = os.environ.get(name, "");
    if got == "" {
        sys.stderr.write(f"set {name}: see README.md\n");
        sys.exit(2);
    }
    return got;
}

impl run(
    args: list[str], env: dict[str, str] = {}, cwd: str = ".", limit: float = 300.0, given: str = ""
) -> Ran {
    whole: dict[str, str] = dict(os.environ);
    for (name, value) in env.items() {
        whole[name] = value;
    }
    began = time.monotonic();
    try {
        done = subprocess.run(
            args,
            env=whole,
            cwd=cwd,
            timeout=limit,
            input=given,
            capture_output=True,
            encoding="utf-8",
            errors="replace",
        );
        return Ran(
            code=done.returncode, out=done.stdout, err=done.stderr, took=time.monotonic() - began
        );
    } except subprocess.TimeoutExpired {
        return Ran(code=-1, out="", err=f"still running after {limit} s", took=limit);
    }
}

impl must(args: list[str], env: dict[str, str] = {}, cwd: str = ".", given: str = "") -> str {
    got = run(args, env, cwd, 600.0, given);
    if got.code != 0 {
        raise RuntimeError(
            f"{os.path.basename(args[0])} {args[1] if len(args) > 1 else ''} failed: "
                + (got.out + got.err)[:3000],
        );
    }
    return got.out;
}

impl shown(text: str, secret: str) -> str {
    return text.replace(secret, "[password]").replace("\n", ";")[:700];
}

impl write_file(path: str, text: str) {
    with open(path, "w") as f {
        f.write(text);
    }
}

impl free(port: int) -> bool {
    try {
        with socket.create_connection(("127.0.0.1", port), timeout=1.0) as _s {
            return False;
        }
    } except OSError {
        return True;
    }
}

impl Work.at(name: str) -> str {
    return os.path.join(self.dir, name);
}

impl Work.library(name: str) {
    if not os.path.exists(self.at("pgclient")) {
        shutil.copytree(os.path.join(self.repo, "pgclient"), self.at("pgclient"));
    }
    if name == "pgclient" {
        return;
    }
    os.makedirs(self.at(name));
    shutil.copytree(os.path.join(self.repo, "impl"), os.path.join(self.at(name), "impl"));
    for part in ["store.jac", "archwire.jac"] {
        shutil.copy(os.path.join(self.repo, part), os.path.join(self.at(name), part));
    }
    write_file(
        os.path.join(self.at(name), "jac.toml"),
        f"[project]\n"
        f"name = \"{name}\"\n"
        f"kind = \"library\"\n\n"
        f"[packages]\n"
        f"pgclient = {{ path = \"../pgclient\" }}\n",
    );
}

impl Work.build(project: str, app: str) -> str {
    must([self.neojac, "build", app], cwd=project);
    dist = os.path.join(project, "dist");
    for found in sorted(os.listdir(dist)) {
        if found.startswith(app) {
            path = os.path.join(dist, found);
            return os.path.join(path, app) if os.path.isdir(path) else path;
        }
    }
    raise RuntimeError(f"neojac build made no {app}");
}

impl authority(w: Work, name: str) {
    must([
        "openssl",
        "req",
        "-x509",
        "-newkey",
        "rsa:2048",
        "-nodes",
        "-days",
        "2",
        "-subj",
        f"/CN={name}",
        "-keyout",
        w.at(name + ".key"),
        "-out",
        w.at(name + ".crt"),
        "-addext",
        "keyUsage=critical,keyCertSign",
    ]);
}

impl certificate(w: Work, name: str, names: str, dates: list[str] = ["-days", "1"]) {
    write_file(w.at(name + ".ext"), f"subjectAltName={names}\nbasicConstraints=CA:FALSE\n");
    must([
        "openssl",
        "req",
        "-newkey",
        "rsa:2048",
        "-nodes",
        "-subj",
        f"/CN={name}",
        "-keyout",
        w.at(name + ".key"),
        "-out",
        w.at(name + ".csr"),
    ]);
    must(
        [
            "openssl",
            "x509",
            "-req",
            "-in",
            w.at(name + ".csr"),
            "-CA",
            w.at("ca.crt"),
            "-CAkey",
            w.at("ca.key"),
            "-CAcreateserial",
            "-out",
            w.at(name + ".crt"),
            "-extfile",
            w.at(name + ".ext"),
        ]
            + dates,
    );
}

impl Postgres.postinit {
    self.password = secrets.token_hex(16);
    self.owner = secrets.token_hex(16);
    self.data = self.w.at(f"data{self.port}");
    self.sock = self.w.at(f"sock{self.port}");
}

impl Postgres.tool(name: str) -> str {
    return os.path.join(self.w.pgbin, name);
}

impl Postgres.make {
    os.makedirs(self.sock);
    write_file(self.w.at("owner"), self.owner);
    must([
        self.tool("initdb"),
        "-D",
        self.data,
        "-U",
        "super",
        "--pwfile=" + self.w.at("owner"),
        "-A",
        "scram-sha-256",
        "-E",
        "UTF8",
        "--locale=C",
    ]);
    with open(os.path.join(self.data, "postgresql.conf"), "a") as f {
        f.write(
            f"listen_addresses = '127.0.0.1'\n"
            f"port = {self.port}\n"
            f"unix_socket_directories = '{self.sock}'\n"
            f"ssl = {'on' if self.tls else 'off'}\n",
        );
    }
    write_file(
        os.path.join(self.data, "pg_hba.conf"),
        "local all all scram-sha-256\n"
        "host all all 127.0.0.1/32 scram-sha-256\n"
        "local replication all scram-sha-256\n"
        "host replication all 127.0.0.1/32 scram-sha-256\n",
    );
    if self.tls {
        self.use("good");
    }
    self.start();
    self.sql("postgres", f"create role app login password '{self.password}'");
    self.sql("postgres", "create database app owner app");
}

impl Postgres.use(name: str) {
    shutil.copy(self.w.at(name + ".crt"), os.path.join(self.data, "server.crt"));
    shutil.copy(self.w.at(name + ".key"), os.path.join(self.data, "server.key"));
}

impl Postgres.control(args: list[str]) -> Ran {
    return run(
        [
            "sh",
            "-c",
            "exec \"$@\" > /dev/null 2>&1 < /dev/null",
            "sh",
            self.tool("pg_ctl"),
            "-D",
            self.data,
            "-l",
            self.w.at(f"server{self.port}.log"),
            "-w",
        ]
            + args,
    );
}

impl Postgres.start {
    if self.control(["start"]).code != 0 {
        raise RuntimeError("Postgres did not start");
    }
}

impl Postgres.reload {
    self.control(["reload"]);
    time.sleep(1.0);
}

impl Postgres.stop(mode: str = "fast") {
    if os.path.exists(os.path.join(self.data, "postmaster.pid")) {
        self.control(["stop", "-m", mode]);
    }
}

impl Postgres.sql(database: str, text: str) -> str {
    return must(
        [
            self.tool("psql"),
            "-qAtX",
            "-v",
            "ON_ERROR_STOP=1",
            "-h",
            self.sock,
            "-p",
            str(self.port),
            "-U",
            "super",
            "-d",
            database,
        ],
        env={"PGPASSWORD": self.owner},
        given=text,
    ).strip();
}

impl Postgres.url(host: str = "127.0.0.1", port: int = 0) -> str {
    return f"postgresql://app:{self.password}@{host}:{port if port > 0 else self.port}/app";
}

impl Postgres.ask_app(port: int, text: str) -> str {
    return must(
        [self.tool("psql"), "-qAtX", "-h", "127.0.0.1", "-p", str(port)] + [
            "-U",
            "app",
            "-d",
            "app",
            "-c",
            text,
        ],
        env={"PGPASSWORD": self.password},
    ).strip();
}
