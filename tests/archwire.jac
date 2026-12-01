graph layers {
    layer base { harness; }
    layer fakes { hostile | proxy; }
    layer suites { client_suite | store_suite | app_suite; }
    layer top { main; }
}

graph import {
    edge Base: base --> suites | top;
    edge Fakes: fakes --> suites;
    edge Suites: suites --> top;

    harness ++> client_suite | store_suite | app_suite { Checks, Postgres, Work, run }
    harness ++> client_suite { certificate, authority, shown }
    harness ++> store_suite { certificate, authority, shown }
    harness ++> app_suite { shown }
    harness ++> main { Checks, Work, free, needed, run }
    hostile ++> client_suite { Hostile }
    proxy ++> client_suite | store_suite { Proxy }
    client_suite ++> main { client_tests }
    store_suite ++> main { store_tests }
    app_suite ++> main { app_tests }
}

graph spaces {
    space cli: native { entry main; }

    app pgstoretests { run cli; }
}
