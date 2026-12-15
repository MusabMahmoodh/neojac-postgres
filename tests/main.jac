"""pgstoretests: runs the suites named on its command line and says how many checks passed."""

import os;
import sys;

with entry {
    asked = sys.argv[1:];
    if len(asked) == 0
        or not all([
            a in [
                "check",
                "client",
                "store",
                "app",
                "breaks",
                "bench",
                "appbench",
                "load",
                "ops",
                "limits",
                "schedule",
                "auth",
                "files",
                "place",
            ]
            for a in asked
        ])
    {
        sys.stderr.write(
            "usage: neojac run pgstoretests -- check | client | store | app | breaks | bench | "
            "appbench | load | ops | limits | schedule | auth | files | place ...\n",
        );
        sys.exit(2);
    }
    os.umask(63);
    w = Work(
        neojac=needed("NEOJAC"),
        pgbin=needed("PGBIN"),
        dir=os.path.abspath(needed("WORK")),
        repo=os.path.dirname(os.getcwd()),
    );
    if not os.path.exists(os.path.join(w.repo, "store.jac")) {
        sys.stderr.write("run this in the tests directory\n");
        sys.exit(2);
    }
    os.mkdir(w.dir);
    if os.environ.get("NEOJAC_CACHE_DIR", "") == "" {
        os.environ["NEOJAC_CACHE_DIR"] = w.at("cache");
    }
    port = int(os.environ.get("PORT", "55900"));
    for p in range(port, port + 34) {
        if not free(p) {
            sys.stderr.write(f"port {p} is taken: set PORT to the first of 34 free ones\n");
            sys.exit(2);
        }
    }
    checks = Checks();
    if "ops" in asked {
        ops_tests(w, checks, port + 10);
    }
    if "check" in asked {
        check_tests(w, checks);
    }
    if "breaks" in asked {
        break_tests(w, checks, port);
    }
    if "client" in asked {
        client_tests(w, checks, port);
    }
    if "store" in asked {
        store_tests(w, checks, port + 10);
    }
    if "limits" in asked {
        limits_tests(w, checks, port + 28);
    }
    if "schedule" in asked {
        schedule_tests(w, checks, port + 29);
    }
    if "auth" in asked {
        auth_tests(w, checks, port + 25);
    }
    if "files" in asked {
        files_tests(w, checks, port + 24);
    }
    if "place" in asked {
        place_tests(w, checks, port + 30);
    }
    if "bench" in asked {
        store_bench(w, checks, port + 10);
    }
    if "app" in asked or "appbench" in asked or "load" in asked {
        app_tests(
            w,
            checks,
            port + 20,
            os.environ.get("GIT", "https://github.com/MusabMahmoodh/neojac-postgres"),
            needed("REV"),
            "app" in asked,
            "appbench" in asked,
            "load" in asked,
        );
    }
    version = run([w.neojac, "--version"]).out.strip();
    server = run([os.path.join(w.pgbin, "postgres"), "--version"]).out.strip();
    print(f"{checks.ran} checks, {checks.failed} failed; {server}; {version}");
    sys.exit(0 if checks.failed == 0 else 1);
}
