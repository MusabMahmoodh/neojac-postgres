<p align="center">
  <img src="docs/images/banner.svg" alt="pgstore: a neojac app's graph, in Postgres, shared by every instance" width="100%">
</p>

<p align="center">
  <a href="https://github.com/MusabMahmoodh/neojac-postgres/releases/tag/v0.4.0"><img alt="release" src="https://img.shields.io/badge/release-v0.4.0-336791"></a>
  <img alt="Postgres 17, 18, 19" src="https://img.shields.io/badge/Postgres-17%20%7C%2018%20%7C%2019-336791">
  <img alt="neojac 0.6.9 or later, exojac 0.8.8 or later" src="https://img.shields.io/badge/neojac%200.6.9%2B%20%7C%20exojac%200.8.8%2B-2bb3a3">
  <img alt="PgBouncer" src="https://img.shields.io/badge/PgBouncer-transaction%20mode-5a6b7d">
  <a href="LICENSE"><img alt="MIT" src="https://img.shields.io/badge/license-MIT-5a6b7d"></a>
</p>

<p align="center">
  <a href="#quick-start">Quick start</a> &middot;
  <a href="#how-it-works">How it works</a> &middot;
  <a href="#what-has-been-tested">Tested</a> &middot;
  <a href="#speed-and-memory">Speed</a> &middot;
  <a href="docs/operations.md">Operations guide</a> &middot;
  <a href="docs/supabase.md">Supabase</a> &middot;
  <a href="ROADMAP.md">Roadmap</a>
</p>

`pgstore` is a `store` plugin for [neojac](https://github.com/jaseci-labs/neojac). It keeps an app's
graph in Postgres, so that several instances of the app can share it. **The app's modules do not
change**: you pick it in `jac.toml`, and the same program gives the same replies as with neojac's
`sqlite` plugin.

> [!NOTE]
> **Status: new.** Install a release by its tag. It has been tested as [below](#what-has-been-tested),
> and has not run in production for long. Try it on a staging copy first, with backups you have
> restored once. [Running an app on pgstore](docs/operations.md) is for whoever runs it.
>
> This is a community plugin. It is not part of neojac and is not an official neojac plugin.

## Why pgstore

| | |
|---|---|
| 🧩 **No code changes** | Your modules name `root` and nodes, never a database. Switch stores in `jac.toml` |
| 🔁 **Many instances, one graph** | Every instance reads and writes the same schema, and readers never miss a save |
| 🧱 **Whole saves** | A save is kept whole or not at all. A stale write is refused, never silently overwritten |
| 🔐 **Secure by default** | TLS always checked unless you turn it off, SCRAM-SHA-256 logins, and channel binding against a server in the middle |
| ⏱️ **A limit on every wait** | Connect, lock, statement, transaction: Postgres itself ends what runs too long, so a stuck save can't hold others |
| 🩹 **Honest about failures** | A save cut at COMMIT is looked up by its token and never kept twice |
| 🪶 **Pure Jac** | Its own small Postgres client, written in Jac. No libpq, no Python packages, native and cpython spaces |

## Quick start

It needs Postgres 17 or newer, with a UTF-8 database. It needs neojac 0.6.9 or later, or exojac (neojac's name since 0.8.5) 0.8.8 or later; pgschedule does not
build on exojac yet. With an older neojac, use
[v0.2.2](https://github.com/MusabMahmoodh/neojac-postgres/releases/tag/v0.2.2), tested with 0.5.8 and 0.6.3. Others may
work, but have not been tested with this version of pgstore.

**1. Add it to the app's `jac.toml`:**

```toml
[packages]
pgstore = { git = "https://github.com/MusabMahmoodh/neojac-postgres", rev = "v0.4.0" }

[store]
plugin = "pgstore"

[store.pgstore]
schema = "my_app"
```

**2. Build and run** (for an app named `api`):

```sh
neojac install
neojac build api
DATABASE_URL='postgresql://user:password@host/database' dist/api-linux-x86_64
```

`neojac build` prints the path of the program it made: run that one. Commit `jac.lock`, and use
`neojac install --frozen` where you deploy.

The first start makes the schema and its tables, so the user needs the right to create a schema in the
database (or to create tables in one that already exists). Give each app a schema of its own, and
every instance of one app the same schema. Instances that share a schema must have the same node and
edge types.

## How it works

<p align="center">
  <img src="docs/images/how-it-fits.svg" alt="Several app instances, each with pgstore, connect over checked TLS, optionally through PgBouncer, to one Postgres schema" width="100%">
</p>

Each save takes the schema's counter row first, so all saves have one order, and a reader asks only for
what changed since the last save it saw. Reads see one moment of the database.

<p align="center">
  <img src="docs/images/save.svg" alt="A save takes three round trips: begin with limits, the locked counter row with the rows and a token, then commit. A lost connection is resolved by looking up the token." width="100%">
</p>

## Settings

<details>
<summary><b>All settings</b>: each is a key of <code>[store.pgstore]</code>, and <code>JAC_STORE_&lt;NAME&gt;</code> overrides it where the app runs</summary>

| Setting | Default | What it is |
|---|---|---|
| `url` | from `DATABASE_URL` | The address. It is a secret: never write it in `jac.toml`. Set `DATABASE_URL`, or `JAC_STORE_URL`, which replaces it |
| `schema` | `pgstore` | Where the tables are: 1 to 63 of `a-z`, `0-9` and `_`, not starting with a digit or `pg_` |
| `tls` | `verify` | `verify` checks the server's certificate and host name. `off` uses no TLS: only for a database on your own machine |
| `ca_file` | the system's | A file of the CA certificates to trust |
| `connect_seconds` | `5` | The longest wait to connect and log in |
| `silence_seconds` | `8` | The longest wait for the server to send or take more data |
| `lock_seconds` | `2` | The longest single wait for another save. It is tried again until `write_seconds` |
| `statement_seconds` | `5` | The longest one statement of a save may run |
| `idle_seconds` | `5` | How long the server lets a transaction wait for the app |
| `transaction_seconds` | `10` | The longest a save's transaction may last. The server ends it then, which frees its lock |
| `write_seconds` | `30` | The limit for a whole save, tries included: more than twice `transaction_seconds` |
| `read_seconds` | `30` | The limit for a whole read |
| `reconnect_after_idle_seconds` | `240` | A connection idle this long is opened again before it is used, since some networks drop idle connections without a word |
| `on_unknown_kept` | `refuse` | What an instance does once a save it reported as failed turns out to have been kept: `refuse` every call until it is restarted, or `exit` with status 75, so that whatever runs it starts it again |

</details>

## The address

`postgresql://user:password@host:port/database`, with one host. The port is 5432 and the database is
the user's name unless you give them. Write special characters in the password as `%XX` (`@` is `%40`).

- **TLS is checked unless you turn it off.** `sslmode` may be `require`, `verify-ca` or `verify-full`,
  and all three are checked in full, which is stricter than libpq for the first two. `disable` also
  needs `tls = "off"`.
- **`channel_binding`** may be `prefer` (the default), `require` or `disable`. With TLS, and a server
  that offers it, the login is bound to the server's certificate (SCRAM-SHA-256-PLUS), so a server in
  the middle with a certificate of its own is refused. Addresses in the form Neon gives them
  (`?sslmode=require&channel_binding=require`) are accepted; Neon itself has not been tested.
- **`pgbouncer=true`** says a transaction pooler stands between the app and Postgres that answers only
  the first of several statements sent together while no transaction is open, as Supabase's
  transaction pooler (port 6543) does. Each statement is then sent on its own until a transaction
  begins, which costs a round trip each. PgBouncer itself and Supabase's session pooler do not need it.
  [Using Supabase](docs/supabase.md) walks through the address, the CA file and what to watch for.
- **Any other parameter is refused.**
- **Only SCRAM-SHA-256 logins work,** with a password of printable ASCII characters. IAM logins and
  client certificates are not supported (see the [roadmap](ROADMAP.md)).

## When something goes wrong

A save whose connection is lost is looked up by its token and tried again at most once, so it is never
kept twice. If its result can't be found out in time, the call fails and says that it "may or may not
have been kept". If it turns out that it was kept, **the instance refuses every call and says "restart
this instance"**: neojac would otherwise show the same new node twice. The data in Postgres is whole.
[Running an app on pgstore](docs/operations.md#when-a-saves-result-is-unknown) has the details, and what
each message means.

- **"To start empty, move that directory aside":** neojac adds this to every message about data that
  can't be opened. Ignore it. Neither that nor `--fresh` empties Postgres.
- **409 replies:** when instances change the same data at once, neojac runs a call again, up to 4 runs
  in all, and then answers 409. Part of that call's work may have been kept, or done twice. So can part
  of a call that succeeds after running again.
  [Make calls safe to repeat](docs/operations.md#make-calls-safe-to-repeat). This is how neojac works
  with any `store` plugin, and `sqlite` shared by two instances does it too.
- **`undefined hidden symbol` from a build:** build again with `NEOJAC_STORE_DIR` set to a new, empty
  directory ([neojac#123](https://github.com/jaseci-labs/neojac/issues/123)).

## What it does not do

pgstore shares the graph only. Accounts, rate limits, files and scheduled functions each have a plugin
of their own in neojac, and the ones neojac ships keep their data on one machine or in one process. This
repository has shared ones for those too, released in 0.2.0: `pgauth`, `pglimits`, `pgschedule` and
`pgfiles`, and a place, `place/`, that provides them all with pgstore. [The other plugins, and a
place](docs/plugins.md) says what each does and what has been tested.

It does not cover a failover to a server that had not received a save.

## What has been tested

On Linux x86_64, in native and cpython spaces. The results below were measured with neojac 0.5.8 on earlier releases. For 0.3.0, the check, client, store, app, limits, auth, files, schedule and place suites ran again with neojac 0.6.9 and 0.6.14, 373 checks each, 0 failed; the others did not. A contributor checked that it builds on macOS (aarch64) with neojac 0.6.12 and 0.6.13; the suites have not run there. The tests make their own servers,
certificates and passwords, and are in `tests/`.

| What | Postgres |
|---|---|
| TLS, logins, channel binding, a server in the middle, time limits, misbehaving servers, replies out of step, connections cut at COMMIT | 17.12, 18.6, 19.0 |
| The same calls as neojac's `sqlite` plugin gets, with the same replies | 17.12, 18.6, 19.0 |
| Saves cut at each step, a lock left behind, saves left unknown | 17.12, 18.6, 19.0, and PgBouncer 1.25.1 |
| 2, 4 and 8 writers on separate rows and on one row, reads of one moment, 20 starts at once, a frozen connection, a store behind its reader | 17.12, 18.6, 19.0, and PgBouncer 1.25.1 |
| A restart, a hang, ended connections, a read-only server and no free connections while saving; a role with only the rows' rights; 100,000 rows in one save | 17.12, 18.6, 19.0, not through PgBouncer |
| 8 writers for 10 minutes (50,474 saves, each seen by two readers), Postgres killed with `kill -9`, the network cut for 30 s, idle connections dropped by a NAT, a table locked, a long reader, a password rotated, a full disk, a failover to a synchronous standby, 1,100,001 rows and a node with 100,000 edges | 18.6, not through PgBouncer |
| Apps that install it from git: two instances that write at once, restarts, the same replies as with `sqlite`, an unknown save, a backup restored under a running instance, one root per user, 256 calls at once | 18.6 |
| Supabase: an app built for `place/`, as two instances, call by call against one instance on the standard plugins, kept after a restart, TLS checked against Supabase's CA; through the session pooler, and through the transaction pooler with `pgbouncer=true` | Supabase 17.12 |

PgBouncer was in transaction mode with 2 server connections. Each safeguard is also taken out in turn,
to see that the test named for it fails: 23 of 23 were caught, and the one added for `pgbouncer=true`
was caught on its own.

Kubernetes, with pods on kind and Postgres outside the cluster, is tested in
[neojac-kubernetes](https://github.com/MusabMahmoodh/neojac-kubernetes)'s place.

**Not tested:** other providers (RDS, Aurora, Neon, Cloud SQL), Supabase's direct address (IPv6 only on
its free plan), a cloud Kubernetes cluster, days of steady use, a major-version upgrade, more than
1,100,001 rows, other poolers, other systems, signing in across machines, and a host name with several
addresses. The [roadmap](ROADMAP.md) says when each is planned.

## Speed and memory

**Every call asks Postgres at least once, so keep the app close to its database.** Saves and loading many
nodes take several round trips. Calls take turns in one instance's store, so distance also limits how
many calls a second one instance can answer.

Each figure is the middle of 3 rounds, with the stores in turn, on one 8-core machine. Postgres 18.6 was
on the same machine with its data **in memory, so saves to a real disk take longer**. TLS was off. "5 ms
added" is 5 ms more for each round trip, by a proxy. Rounds differed a lot under load, so small
differences mean nothing. `bench` and `appbench` show the least and the most too.

| Native space, time in ms | `sqlite` | pgstore | pgstore, 5 ms added |
|---|---|---|---|
| See whether others have written (each call's first step) | 0.01 | 0.25 | 6.1 |
| Save 1 row | 0.07 | 2.6 | 21 |
| Save 100 rows | 0.8 | 5.0 | 24 |
| Save 10,000 rows | 74 | 221 | 314 |
| Load 100 nodes one after another | 8 | 115 | 1,388 |
| Load one node and its 100 neighbours | 1.0 | 6.0 | 18 |

| Saves a second, 8 instances, TLS, Postgres on a disk (not in memory) | pgstore |
|---|---|
| 0.5 ms each round trip | 170 |
| 2 ms | 168 |
| 20 ms | 72 |

Saves to one schema take turns, so this is for the whole fleet. Making saves faster is first in the
[roadmap](ROADMAP.md).

| Calls a second, each reading 20 nodes that are in memory | `sqlite` | pgstore | pgstore, 5 ms added |
|---|---|---|---|
| Native app, 1 client | 939 | 543 | 123 |
| Native app, 10 clients | 1,233 | 588 | 132 |
| Native app, 50 clients | 785 | 754 | 162 |
| cpython app, 1 client | 733 | 506 | 129 |
| cpython app, 10 clients | 682 | 573 | 134 |
| cpython app, 50 clients | 638 | 469 | 136 |

**Memory of a native app** grows with how many calls it answers at once, since neojac's server uses more
threads: in these tests, about 4 MB for each. Calls that wait for Postgres keep more of them busy. With one
client, both stores used 24 MB. With 50, the most in use was 53 MB with `sqlite` and 222 MB with pgstore, in
the runs above. In a run of 800 reconnects, memory rose by 4 to 5 MB in the first 100 and then stayed
the same, with and without TLS. Plan for this when you set an instance's memory limit. The memory of
cpython apps was not measured in a way to rely on.

## Run the tests

<details>
<summary><b>How to run the Jac test suites</b></summary>

The tests are in Jac, in `tests/`. They need `openssl` 3.5, `git` and a Postgres's programs, and start
servers of their own on 127.0.0.1, on the 34 ports from `PORT` (55900).

```sh
cd tests
export NEOJAC=/path/to/neojac PGBIN=/usr/lib/postgresql/18/bin
WORK=/tmp/pgstore-1 neojac run pgstoretests -- check client store
```

| Suite | What it does |
|---|---|
| `check` | Formats, wiring, checks, and the tests that need no database |
| `client`, `store` | The client and the store, with real servers. Set `PGBOUNCER` to its program to test through it too |
| `app` | Installs the plugin from `GIT` (this repository unless set) at the commit `REV`, and runs apps |
| `breaks` | Takes out each safeguard in a copy. It takes about an hour |
| `bench`, `appbench` | Speed and memory. `appbench` needs `REV`, as `app` does |
| `limits`, `schedule`, `auth`, `files` | `pglimits`, `pgschedule`, `pgauth` and `pgfiles`, each against neojac's standard plugin, with real servers |
| `place` | An app built for `place/`, as two instances, against the same app on the standard plugins |

`WORK` must not exist yet. The tests leave it there, and it holds that run's passwords and keys,
readable by you alone. Delete it when you are done. If a run is stopped halfway, its Postgres may still
be running: stop it with `pg_ctl -D <its directory in WORK> stop`.

</details>

## License

[MIT](LICENSE). Parts are adapted from neojac: see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
