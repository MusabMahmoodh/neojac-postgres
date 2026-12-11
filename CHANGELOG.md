# Changelog

## 0.2.2

- `pgclient` builds on macOS. Its Linux-only keep-alive settings are now chosen when the program is
  built, for the build's target, so a macOS build no longer stops at `socket.TCP_KEEPIDLE`. This fixes
  the build of every plugin here on macOS. A Linux build sets the same options as before, and a macOS
  build turns keep-alive on with the system's timings. Reported and fixed by @kashmithnisakya (#6, #7).

## 0.2.1

- `pgbouncer=true` in the address, for a transaction pooler that answers only the first of several
  statements sent together while no transaction is open, as Supabase's does. Each statement is then sent
  on its own until a transaction begins.
- Tested on Supabase through both of its poolers. [Using Supabase](docs/supabase.md) says how.

## 0.2.0

- The Postgres client is a library of its own, `pgclient`, beside pgstore, which declares it by its path.
  A Git install of pgstore holds it. It sends `bytea` as it is.
- `pglimits`, `pgschedule`, `pgauth` and `pgfiles`: limits, scheduled functions, accounts and files kept
  in Postgres, so that several instances share them. `pgauth` is built on `pgaccountbook`, a copy of
  neojac's `accountbook` until neojac#149 lets a plugin declare the release's own.
- `place/`, a place that provides them all with pgstore.
- Also tested by building a larger app, unchanged, for the place: two instances sharing only Postgres
  answered as one instance on the standard plugins, across sign-in and restarts.

## 0.1.0

- `pgstore`, a `store` plugin that keeps an app's graph in Postgres 17 or newer, so that several
  instances can share it.
- A Postgres client in Jac: TLS that is always checked unless it is turned off, SCRAM-SHA-256 logins that check
  the server too, and a limit on every wait.
- Saves in one order, kept whole or not at all. A save whose connection is lost is looked up before it is
  tried again.
- Channel binding (SCRAM-SHA-256-PLUS), so Neon's default addresses work.
- A store that is behind its reader, after a restore or a failover, makes it read everything again.
- `on_unknown_kept = "exit"` ends an instance that must start again, and `reconnect_after_idle_seconds`
  opens an idle connection again before it is used.
- Tests in Jac: the client, the store, PgBouncer, outages, races, apps that install the plugin from git,
  speed, and a check that removing each safeguard makes a test fail.
