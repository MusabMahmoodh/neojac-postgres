impl passes(w: Work, checks: Checks, what: str, args: list[str], cwd: str) {
    got = run([w.neojac] + args, cwd=cwd, limit=600.0);
    checks.note(got.code == 0, what, "" if got.code == 0 else (got.out + got.err)[:1500]);
}

impl check_tests(w: Work, checks: Checks) {
    listed = run(["git", "ls-files"], cwd=w.repo).out.split("\n");
    files = [f for f in listed if f != ""];
    other = [f for f in files if f.endswith(".py") or f.endswith(".sh")];
    checks.note(
        len(files) > 0 and len(other) == 0, "every program in the repository is Jac", str(other)
    );
    dashes: list[str] = [];
    for f in files {
        with open(os.path.join(w.repo, f), encoding="utf-8") as one {
            if chr(8212) in one.read() {
                dashes.append(f);
            }
        }
    }
    checks.note(len(dashes) == 0, "no file has an em-dash", str(dashes));
    passes(w, checks, "fmt", ["fmt", "--fix", "--check", "."], w.repo);
    passes(w, checks, "arch", ["arch"], w.repo);
    passes(w, checks, "arch of pgclient", ["arch"], os.path.join(w.repo, "pgclient"));
    passes(w, checks, "arch of pglimits", ["arch"], os.path.join(w.repo, "pglimits"));
    passes(w, checks, "arch of pgschedule", ["arch"], os.path.join(w.repo, "pgschedule"));
    passes(w, checks, "arch of pgauth", ["arch"], os.path.join(w.repo, "pgauth"));
    passes(w, checks, "arch of pgfiles", ["arch"], os.path.join(w.repo, "pgfiles"));
    for f in files {
        ours = f == "store.jac"
            or (
                (
                    f.startswith("pgclient/")
                    or f.startswith("pglimits/")
                    or f.startswith("pgschedule/")
                    or f.startswith("pgauth/")
                )
                and "/impl/" not in f
            );
        if ours and f.endswith(".jac") and not f.endswith(".test.jac") {
            passes(w, checks, f"check {f}", ["check", f], w.repo);
            if f.replace(".jac", ".test.jac") in files {
                passes(w, checks, f"test {f}", ["test", f], w.repo);
            }
        }
    }
    passes(w, checks, "arch of the tests", ["arch"], os.path.join(w.repo, "tests"));
    passes(w, checks, "check of the tests", ["check"], os.path.join(w.repo, "tests"));
}
