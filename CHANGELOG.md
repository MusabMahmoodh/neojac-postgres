# Changelog

## 0.4.0

- **pgstore and pgclient build and run on exojac** (neojac renamed at 0.8.5), tested with 0.8.8, and
  still on neojac 0.6.9 and later (checked with 0.6.13). exojac lets no function a thread runs reach a
  list or a function it shares with its caller, or a module that embeds CPython (E1308), so the host
  name lookup waits on a one-worker pool in place of a thread, and the note pgstore writes before it
  ends the program goes to the error stream through `os.write`. Their opening docstrings are wrapped
  at 88 columns (W3058). Reported and fixed by @kashmithnisakya (#10, #11).
- pgauth, pglimits, pgschedule and pgaccountbook: their opening docstrings are wrapped at 88 columns too,
  so pgauth, pgfiles, pglimits and pgaccountbook check clean on exojac 0.8.11.
- **pgschedule does not build on exojac.** exojac's `schedule` interface is version 2: a plugin gives
  `timers` for the server's loop to run, in place of `start`. pgschedule is still version 1, for neojac.
  Its move to version 2 is in the [roadmap](ROADMAP.md).

## 0.3.0

- **Needs neojac 0.6.9 or later.** neojac 0.6.9 changed what `graph layers` must say: a layer has a
  docstring and two boxes or more, and every module opens with a docstring. Every `archwire.jac` here
  now writes its modules at the top, and every module has a docstring. Older neojac refuses that
  layout, so with an older neojac use v0.2.2, which was tested with 0.5.8 and 0.6.3. Reported and fixed by @kashmithnisakya (#8, #9).
- The tests follow neojac 0.6.9: their layers, their docstrings, and `NEOJAC_STORE_DIR`, which took the
  place of `NEOJAC_CACHE_DIR` in neojac 0.6.8.
- No change to what the plugins do.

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
