impl Server.start(data: str) {
    whole: dict[str, str] = dict(os.environ);
    for (k, v) in self.env.items() {
        whole[k] = v;
    }
    whole["JAC_WEB_LISTEN"] = f"127.0.0.1:{self.port}";
    whole["JAC_WEB_DATA"] = data;
    os.makedirs(data, exist_ok=True);
    self.proc = subprocess.Popen(
        [self.program], env=whole, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
    );
    began = time.monotonic();
    while time.monotonic() - began < 30.0 {
        if self.ask("GET", "/__jac/auth/").startswith("200 ") {
            return;
        }
        time.sleep(0.2);
    }
    raise RuntimeError(f"the app on {self.port} did not start");
}

impl Server.stop {
    if self.proc is not None {
        self.proc.terminate();
        self.proc.wait(20);
        self.proc = None;
    }
}

impl Server.ask(
    method: str, path: str, body: dict[str, any] | None = None, token: str = ""
) -> str {
    heads: dict[str, str] = {"Content-Type": "application/json"};
    if token != "" {
        heads["Authorization"] = "Bearer " + token;
    }
    data = json.dumps(body).encode("utf-8") if body is not None else None;
    request = urllib.request.Request(
        f"http://127.0.0.1:{self.port}{path}", data=data, headers=heads, method=method
    );
    try {
        with urllib.request.urlopen(request, timeout=30.0) as got {
            return str(got.status) + " " + got.read().decode("utf-8");
        }
    } except urllib.error.HTTPError as e {
        return str(e.code) + " " + e.read().decode("utf-8", "replace");
    } except OSError as e {
        return "0 " + type(e).__name__;
    }
}

impl auth_project(w: Work, name: str, plugin: str, host: str) -> str {
    there = w.at(name);
    shutil.copytree("auth_app", there);
    lines = "[project]\nname = \"authtest\"\n\n";
    if plugin == "pgauth" {
        lines += "[packages]\npgauth = { path = \"" + os.path.join(w.repo, "pgauth") + "\" }\n\n";
    }
    lines += "[auth]\nplugin = \"" + plugin + "\"\n";
    if plugin == "pgauth" {
        lines += "\n[auth.pgauth]\ntls = \"off\"\n";
    }
    write_file(os.path.join(there, "jac.toml"), lines);
    wiring = os.path.join(there, "archwire.jac");
    with open(wiring) as f {
        text = f.read();
    }
    write_file(wiring, text.replace(": native {", ": " + host + " {"));
    return there;
}

impl shown(reply: str, tokens: list[str]) -> str {
    out = reply;
    for t in tokens {
        out = out.replace(t, "<token>");
    }
    return out;
}

impl story(a: Server, b: Server) -> list[str] {
    replies: list[str] = [];
    tokens: list[str] = [];
    def token_of(reply: str) -> str {
        try {
            got: dict[str, any] = json.loads(reply[reply.index(" ") + 1:]);
            t = str(got.get("data", {}).get("token", ""));
            if t != "" {
                tokens.append(t);
            }
            return t;
        } except Exception {
            return "";
        }
    }
    alice: dict[str, any] = {
        "username": "alice",
        "email": "alice@example.org",
        "password": "correct horse",
    };
    replies.append(a.ask("GET", "/__jac/auth/"));
    r = a.ask("POST", "/__jac/auth/register", alice);
    t1 = token_of(r);
    replies.append(r);
    replies.append(b.ask("POST", "/__jac/auth/register", alice));
    replies.append(
        b.ask(
            "POST",
            "/__jac/auth/register",
            {"username": "bob", "email": "alice@example.org", "password": "correct horse"},
        ),
    );
    replies.append(
        b.ask("POST", "/__jac/auth/login", {"username": "alice", "password": "wrong one"})
    );
    r = b.ask(
        "POST", "/__jac/auth/login", {"username": "alice@example.org", "password": "correct horse"}
    );
    t2 = token_of(r);
    replies.append(r);
    replies.append(b.ask("GET", "/__jac/auth/me", None, t1));
    replies.append(a.ask("POST", "/__jac/auth/logout", {}, t1));
    replies.append(b.ask("GET", "/__jac/auth/me", None, t1));
    replies.append(a.ask("GET", "/__jac/auth/me", None, t2));
    replies.append(
        a.ask(
            "POST",
            "/__jac/auth/register",
            {"username": "x", "email": "", "password": "correct horse"},
        ),
    );
    replies.append(
        a.ask(
            "POST", "/__jac/auth/register", {"username": "carol", "email": "", "password": "short"}
        ),
    );
    return [shown(x, tokens) for x in replies];
}

impl auth_tests(w: Work, checks: Checks, port: int) {
    pg = Postgres(w=w, port=port);
    pg.make();
    built: dict[str, str] = {};
    for (name, plugin, host) in [
        ("auth_accounts", "accounts", "native"),
        ("auth_pg_native", "pgauth", "native"),
        ("auth_pg_cpython", "pgauth", "cpython"),
    ] {
        project = auth_project(w, name, plugin, host);
        got = run([w.neojac, "check"], cwd=project);
        checks.note(
            got.code == 0 and got.out.strip() == "", f"{name}: check", (got.out + got.err)[:600]
        );
        built[name] = w.build(project, "web");
    }
    try {
        one = Server(program=built["auth_accounts"], port=port + 1, env={});
        one.start(w.at("data_accounts"));
        baseline = story(one, one);
        one.stop();
        for (i, name) in enumerate(["auth_pg_native", "auth_pg_cpython"]) {
            schema = "auth" + str(i);
            env = {"DATABASE_URL": pg.url(), "JAC_AUTH_SCHEMA": schema};
            a = Server(program=built[name], port=port + 1, env=env);
            b = Server(program=built[name], port=port + 2, env=env);
            a.start(w.at("data_a" + str(i)));
            b.start(w.at("data_b" + str(i)));
            mine = story(a, b);
            diff = [
                f"{k}: {baseline[k][:160]} | {mine[k][:160]}"
                for k in range(len(baseline))
                if baseline[k] != mine[k]
            ];
            checks.note(
                len(diff) == 0 and len(mine) == len(baseline),
                f"{name}: two instances on pgauth answer as one instance on accounts, reply for "
                f"reply",
                "; ".join(diff)[:1500],
            );
            a.stop();
            b.stop();
            a.start(w.at("data_a" + str(i) + "_again"));
            again = a.ask(
                "POST", "/__jac/auth/login", {"username": "alice", "password": "correct horse"}
            );
            a.stop();
            checks.note(
                again.startswith("200 "),
                f"{name}: an account is kept after every instance restarts",
                again[:200],
            );
            users = pg.sql("app", f"select count(*) from {schema}.users").strip();
            checks.note(users == "1", f"{name}: Postgres holds the one account", users);
        }
    } finally {
        pg.stop();
    }
}
