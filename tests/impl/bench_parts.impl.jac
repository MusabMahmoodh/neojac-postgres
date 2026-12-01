impl middle(all: list[float]) -> str {
    s = sorted(all);
    return f"{s[0]:.2f} / {s[len(s) // 2]:.2f} / {s[-1]:.2f}";
}

impl bench_store(pg: Postgres, programs: list[str], place: str) {
    proxies: dict[str, Proxy] = {};
    for (k, ms) in enumerate([0, 1, 5]) {
        one = Proxy(
            port=pg.port + 3 + k,
            server_port=pg.port,
            mode="none",
            armed=False,
            delay=float(ms) / 1000.0,
        );
        one.start();
        proxies[f"Postgres, {ms} ms added"] = one;
    }
    print("times in ms: least / middle / most of 3 rounds, the stores in turn");
    for program in programs {
        name = os.path.basename(program)[:11];
        found: dict[str, dict[str, list[float]]] = {};
        for again in range(3) {
            for store in ["sqlite"] + list(proxies.keys()) {
                kind = "sqlite" if store == "sqlite" else "pg";
                where = f"bench{again}_{name}_{len(store)}_{store.split(' ')[-3] if kind == 'pg' else 0}";
                port = pg.port if kind == "sqlite" else proxies[store].port;
                got = run(
                    [program, kind, f"{place}_{where}.db" if kind == "sqlite" else where, "bench"],
                    env={"DATABASE_URL": pg.url("127.0.0.1", port), "PROBE_TLS": "off"},
                    limit=300.0,
                );
                for line in got.out.split("\n") {
                    (what, eq, took) = line.partition("=");
                    if eq != "" {
                        each = found.setdefault(what, {});
                        each.setdefault(store, []).append(float(took));
                    }
                }
                if not got.out.endswith("done\n") {
                    print("did not finish:", store, got.out[-200:], got.err[-300:]);
                }
            }
        }
        for (what, stores) in found.items() {
            for (store, times) in stores.items() {
                print(f"{name} | {what} | {store} | {middle(times)}");
            }
        }
    }
    for one in proxies.values() {
        one.stop();
    }
}
