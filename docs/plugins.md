# The other plugins, and a place

pgstore shares an app's graph. These share the rest, in the same Postgres, so that several instances of
one app can run anywhere a Postgres is. Each is a package of this repository, beside pgstore, and all of
them use one Postgres client, `pgclient`.

| Package | Fills | Keeps | Same answers as |
|---|---|---|---|
| `pglimits` | `limits` | The times of each counted use, one row for each scope and caller | `memory_limits` |
| `pgschedule` | `schedule` | Whose turn each scheduled function is, so one instance runs it each period | `loop_schedule`, but once across instances |
| `pgauth` | `auth` | Accounts, sessions, device codes and mailed links | `accounts` |
| `pgfiles` | `files` | A file's bytes, in pieces | `local_files` |

**Released in 0.2.0, new.** They have been tested as [below](#what-has-been-tested).

## Using them

A Git package is a whole repository, so these are used from a checkout, by path. pgstore can still be
installed by Git alone.

```sh
git clone https://github.com/MusabMahmoodh/neojac-postgres
```

**The place** in `place/` provides all of them, and neojac's own `process_jobs`, `smtp`, `anthropic` and
`http` for the rest:

```sh
neojac build web --place ../neojac-postgres/place
DATABASE_URL='postgresql://user:password@host/database' dist/web-linux-x86_64
```

Or name one in a project's own `jac.toml`:

```toml
[packages]
pglimits = { path = "../neojac-postgres/pglimits" }

[limits]
plugin = "pglimits"
```

Every instance of one app uses the same database and the same schemas. Each plugin has a schema of its
own (`pglimits`, `pgschedule`, `pgauth`, `pgfiles`), made as the first instance starts.

## Settings

Each is a key of the plugin's table (`[limits.pglimits]`, `[schedule.pgschedule]`, `[auth.pgauth]`,
`[files.pgfiles]`), and `JAC_<ABSTRACTION>_<NAME>` overrides it where the app runs
(`JAC_LIMITS_TLS=off`).

Every one of them has these, as pgstore does:

| Setting | Default | What it is |
|---|---|---|
| `url` | from `DATABASE_URL` | The address. A secret: never write it in `jac.toml` |
| `schema` | the plugin's name | Where its tables are |
| `tls`, `ca_file` | `verify`, the system's | As pgstore's |
| `connect_seconds` | `5` | The longest wait to connect and log in |
| `reconnect_after_idle_seconds` | `240` | A connection idle this long is opened again before it is used |

And their own:

| Plugin | Setting | Default | What it is |
|---|---|---|---|
| `pglimits` | `call_seconds` | `5` | The longest one use may take to count |
| `pglimits` | `when_down` | `refuse` | What a use gets when Postgres can't be reached: `refuse` (the caller is told to wait `down_seconds`) or `allow` |
| `pglimits` | `down_seconds` | `5` | The wait given when a use is refused for that reason |
| `pgschedule` | `hold_seconds` | `30` | How long an instance holds a turn without renewing it. An instance that ends during a turn holds it this long |
| `pgschedule` | `tick` | `0.25` | How often an instance looks at what is due |
| `pgauth` | `rounds` | `600000` | The rounds of a password's hash, as `accounts` has |
| `pgauth` | `call_seconds` | `10` | The longest one step may take |
| `pgfiles` | `piece_kib` | `1024` | The size of a piece, 64 to 16384. A page uploads a file in pieces this size |
| `pgfiles` | `call_seconds` | `30` | The longest one step may take |

`pgauth` also takes `auth`'s own settings, as every `auth` plugin does (`registration`, `session_seconds`,
`origin`, ...).

## What each does not do

- **`pglimits`** counts by Postgres's clock, so instances agree. Uses of one instance take turns on one
  connection. With Postgres down, a use is refused or allowed as `when_down` says, and the app's log says
  so once.
- **`pgschedule`** runs a turn on one instance a period, by Postgres's clock. While Postgres can't be
  reached, no instance runs a scheduled function, and each says so in its log.
- **`pgauth`** is built on a copy of neojac's `accountbook` library, `pgaccountbook`, since a plugin
  outside neojac's tree can't declare the release's own
  ([neojac#149](https://github.com/jaseci-labs/neojac/issues/149)). It goes once that is possible. Two
  accounts given one address at the same moment: one is refused, by a unique index.
- **`pgfiles`** keeps bytes in Postgres, which suits small and middling files. A read comes back as hex,
  twice the bytes on the wire. Large files belong in object storage
  ([roadmap](../ROADMAP.md)).
- **Jobs** in the place are neojac's `process_jobs`: a job runs on the instance that started it, and only
  that instance can follow it. On Kubernetes, the place in
  [neojac-kubernetes](https://github.com/MusabMahmoodh/neojac-kubernetes) runs them as Kubernetes Jobs.

## What has been tested

On Linux x86_64, neojac 0.5.8, Postgres 18.6, in native and cpython spaces, on 0.2. For 0.3.0 these suites, except `breaks`, ran again with neojac 0.6.9 and 0.6.14 on Postgres 18.7. The tests are in `tests/`
(`neojac run pgstoretests -- limits schedule auth files place breaks`).

| What | Result |
|---|---|
| `pglimits`: the same answers as `memory_limits`, use by use; a limit of 10 across two processes asking at once (10 of 40 allowed); Postgres stopped and started | all |
| `pgschedule`: three processes, each turn once; the process holding the turns killed; a turn longer than its hold, renewed; Postgres stopped and started | all |
| `pgauth`: two instances of an app answer as one instance on `accounts`, in 12 steps (register, a name and an address taken, a wrong password, by address, a session on the other instance, sign-out seen on the other); an account kept after every instance restarts | all |
| `pgfiles`: the same 29 answers as `local_files` (empty, 1 byte, a piece, a piece and a byte, an append repeated after a lost reply, a wrong offset, reads at the edges, errors, drop, every, three pieces and five bytes); a file begun in one process, written by a second, read by a third | all |
| The place: two instances of one app answer as one instance on the standard plugins, call by call (an account, notes written on both, a file read on the other, a limit counted across both, a scheduled function once a turn); everything kept after every instance restarts | all |
| A larger app, its source unchanged, built for the place: two instances sharing only Postgres answer as one instance on the standard plugins, status and body, signed out, signed in on either instance, and after every instance restarts | all |
| Supabase (17.12): the place, as two instances, the same as one instance on the standard plugins, through the session pooler and through the transaction pooler with `pgbouncer=true`; TLS checked against Supabase's CA | all |
| Each safeguard taken out in turn: the window of a limit, refusing a use that can't be counted, a turn's period, a turn still running, renewing a turn, an address taken, appending only at the end, pieces read in order, reading only a whole file | 9 of 9 caught |

## Speed and memory

One run, on one 8-core machine with Postgres 18.6 on it (data in memory, TLS off), neojac 0.5.8, a native
app: a signed-in call that reads the caller's nodes, 300 times one after another.

| | p50 | p99 | Memory of the server |
|---|---|---|---|
| One instance on neojac's standard plugins | 2.0 ms | 12.2 ms | 28 MB |
| One of two instances on the place | 3.7 ms | 21.8 ms | 30 MB |

Each call asks Postgres for the session and for what others changed, so a database farther away adds its
distance to every call. pgstore's [README](../README.md#speed-and-memory) has the store's own figures.
Not measured: many callers at once, cpython, files and limits under load.

**Not tested:** PgBouncer for these four, GitHub and Google sign-in across instances, mailed links across
instances, files over a few MB, speed under load, days of use.
