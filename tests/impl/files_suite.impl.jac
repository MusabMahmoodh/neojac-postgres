impl files_tests(w: Work, checks: Checks, port: int) {
    release = shipped(w);
    w.library("pgclient");
    shutil.copytree(os.path.join(w.repo, "pgfiles"), w.at("pgfileslib"));
    write_file(
        os.path.join(w.at("pgfileslib"), "jac.toml"),
        "[project]\n"
        "name = \"pgfileslib\"\n"
        "kind = \"library\"\n\n"
        "[packages]\n"
        "pgclient = { path = \"../pgclient\" }\n",
    );
    shutil.copytree(
        os.path.join(release, "abstractions", "files", "local_files"), w.at("localfileslib")
    );
    write_file(
        os.path.join(w.at("localfileslib"), "jac.toml"),
        "[project]\nname = \"localfileslib\"\nkind = \"library\"\n\n[packages]\n"
            + f"sqlfile = {{ path = \"{release}/libraries/sqlfile\" }}\n",
    );
    shutil.copytree("files_probe", w.at("files_probe"));
    for space in ["nat", "py"] {
        got = run([w.neojac, "check", "--space", space], cwd=w.at("files_probe"));
        checks.note(got.code == 0, f"the files probe checks for the space {space}", got.err[:600]);
    }
    programs = [w.build(w.at("files_probe"), app) for app in ["filesnative", "filespython"]];
    pg = Postgres(w=w, port=port);
    pg.make();
    env = {"DATABASE_URL": pg.url()};
    try {
        for program in programs {
            name = os.path.basename(program)[:11];
            schema = "files_" + name.replace("-", "_");
            os.makedirs(w.at("local_" + name));
            theirs = run([program, "local", w.at("local_" + name), "sequence"]);
            mine = run([program, "pg", schema, "sequence"], env=env);
            a = theirs.out.strip().split("\n");
            b = mine.out.strip().split("\n");
            diff = [f"{a[k]} | {b[k]}" for k in range(min(len(a), len(b))) if a[k] != b[k]];
            checks.note(
                len(a) == len(b) and len(a) == 29 and len(diff) == 0,
                f"{name}: pgfiles answers as local_files does, call by call ({len(a)} calls)",
                ("; ".join(diff) + theirs.err[-300:] + mine.err[-300:])[:1500],
            );
            said = [
                run([program, "pg", schema, part], env=env).out.strip()
                for part in ["one", "two", "three"]
            ];
            checks.note(
                said == ["one: 1S+0", "two: 2S+7 e 2S+7 x/y whole=True", "three: True"],
                f"{name}: a file begun in one process, written by a second and read by a third",
                str(said),
            );
        }
    } finally {
        pg.stop();
    }
}
