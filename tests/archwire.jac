graph layers {
    harness;

    """Servers that misbehave on purpose: a hostile server, a proxy that delays or cuts, and a TLS relay in the middle."""
    layer fakes { hostile | proxy | mitm; }

    """What several suites share: the store's test parts, the races of writers, and the speed parts."""
    layer parts { store_parts | race_suite | bench_parts; }

    """The suites of the client and the store: checks, the client, the store, apps, outages and the safeguards."""
    layer core_suites {
        check_suite
            | client_suite
            | store_suite
            | app_suite
            | ops_suite
            | break_suite;
    }

    """The suites of the other plugins and the place: limits, schedules, accounts, files and the place."""
    layer plugin_suites { limits_suite | schedule_suite | auth_suite | files_suite | place_suite; }

    main;
}

graph import {
    edge Base: harness --> parts | core_suites | plugin_suites | main;
    edge Fakes: fakes --> parts | core_suites | plugin_suites;
    edge Parts: parts --> core_suites | plugin_suites;
    edge CoreSuites: core_suites --> plugin_suites | main;
    edge PluginSuites: plugin_suites --> main;

    harness ++> break_suite { Checks, Work, run }
    harness ++> ops_suite { Checks, Postgres, Ran, Work, authority, certificate, must, run }
    proxy ++> ops_suite { Proxy }
    store_parts ++> ops_suite { StoreSuite }
    race_suite ++> ops_suite { Job, live, make, name_of, note }
    store_suite ++> ops_suite { prepared }
    ops_suite ++> main { ops_tests }
    harness ++> check_suite { Checks, Work, run }
    harness ++> client_suite { Checks, Postgres, Work, authority, certificate, run, shown }
    harness ++> store_parts { Checks, Postgres, Work, run, shown }
    harness ++> bench_parts { Postgres, run }
    harness ++> race_suite { Ran, run, shown }
    harness ++> store_suite { Checks, Work, authority, certificate, free, run }
    harness ++> app_suite { Checks, Postgres, Work, run, shown }
    harness ++> main { Checks, Work, free, needed, run }
    harness ++> limits_suite { Checks, Postgres, Work, run, write_file }
    store_suite ++> limits_suite { shipped }
    limits_suite ++> main { limits_tests }
    harness ++> schedule_suite { Checks, Postgres, Work, run, write_file }
    schedule_suite ++> main { schedule_tests }
    harness ++> auth_suite { Checks, Postgres, Work, run, write_file }
    auth_suite ++> main { auth_tests }
    harness ++> files_suite { Checks, Postgres, Work, run, write_file }
    store_suite ++> files_suite { shipped }
    files_suite ++> main { files_tests }
    harness ++> place_suite { Checks, Postgres, Work, run, write_file }
    auth_suite ++> place_suite { Server }
    place_suite ++> main { place_tests }
    hostile ++> client_suite { Hostile }
    mitm ++> client_suite { Middle }
    proxy ++> client_suite | store_parts | race_suite | bench_parts | app_suite { Proxy }
    bench_parts ++> store_suite { bench_store }
    bench_parts ++> app_suite { middle }
    store_parts ++> race_suite { StoreSuite }
    store_parts ++> store_suite { BOTH, MAYBE, SAVED, STOPPED, StoreSuite }
    race_suite ++> store_suite { faults, races }
    break_suite ++> main { break_tests }
    check_suite ++> main { check_tests }
    client_suite ++> main { client_tests }
    store_suite ++> main { store_bench, store_tests }
    app_suite ++> main { app_tests }
}

graph spaces {
    space cli: native { entry main; }

    app pgstoretests { run cli; }
}
