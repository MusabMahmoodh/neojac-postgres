# Roadmap

What pgstore does not do yet, or has not been tested for, and when it is planned. What each release
has been tested for is in the [README](README.md#what-has-been-tested). This list follows
[issue #1](https://github.com/MusabMahmoodh/neojac-postgres/issues/1), the production readiness
checklist.

## 0.2: faster saves

Every save to one schema takes one locked row first, so saves take turns across the whole fleet. In 0.1
a save holds that lock for two round trips: one for its rows and one for its COMMIT.

| Measured in 0.1 (8 instances, TLS, Postgres on a disk) | Saves a second |
|---|---|
| 0.5 ms each round trip | 170 |
| 2 ms | 168 |
| 20 ms | 72 |

Issue #1 asks for at least 200 at 2 ms. The plan: send a save's rows and its COMMIT in one message, have
Postgres refuse the whole save when a row is not as it was read, and use the present way only to find
which rows conflicted. A save then takes one round trip and holds the lock for no round trip at all.
Every test of saves, cut connections and unknown results runs again on it.

## 0.2: tested where people run it

These need accounts, a cluster or a machine left running, which the 0.1 tests did not have.

| Item | What is needed | Pass when |
|---|---|---|
| AWS RDS and Aurora | An account, and a database made for the tests | It connects with TLS checked, and the replies match `sqlite` |
| Supabase, directly | A project with an IPv4 address, or IPv6 where the tests run | The same as its poolers. Both poolers are tested: the transaction pooler with `pgbouncer=true` |
| Neon | A project | Its default address connects (0.1 supports the channel binding it asks for) |
| Google Cloud SQL | A project | The same as RDS |
| Kubernetes | A cluster | With `on_unknown_kept = "exit"`, a pod that ends is started again, with the save kept once |
| A day of steady use | A machine left on | Table and index sizes stay bounded, autovacuum keeps up, `writes` and `gone` stay small |
| Transaction-id age under steady writes | The same | Autovacuum freezes the tables long before Postgres warns |
| A real NAT that drops idle connections | A cloud network | The next call works at once (0.1 tests this with a proxy) |
| A managed maintenance restart | A managed database | No lost save, and the app recovers by itself |
| A Postgres major-version upgrade with `pg_upgrade` | Time: 0.1 is tested on 17, 18 and 19 one at a time, not across an upgrade | The data is whole, and the app works on the new one |
| WAL kept by a replication slot that nothing reads | Hours of saves | Disk use is measured, and `max_slot_wal_keep_size` is shown to bound it (0.1 saved for 15 s, too little to show a change) |
| Several apps in one database | Time | How much one busy app slows the others, measured |

## The other plugins: before their first release

| Item | Why |
|---|---|
| `pgschedule` on exojac | exojac's `schedule` interface is version 2: the plugin gives timers that the server's loop runs, and runs no thread of its own. pgschedule must take its turn in Postgres from that loop without holding it up, then be tested again on several instances |
| PgBouncer for `pglimits`, `pgschedule`, `pgauth` and `pgfiles` | Tested with direct connections only. Each statement stands alone, so it should hold |
| Replace `pgaccountbook` with neojac's own `accountbook` | Waits on [neojac#149](https://github.com/jaseci-labs/neojac/issues/149) |
| GitHub and Google sign-in, and mailed links, across instances | Not tested yet |
| `pgfiles` reads in binary | Reads come back as hex today, twice the bytes |
| Large files in object storage | `pgfiles` suits small and middling files; an `s3files` for S3 and S3-like stores is parked with the AWS work |
| Jobs that any instance can follow without Kubernetes | The place uses neojac's `process_jobs`; on Kubernetes, neojac-kubernetes's `kubejobs` does it |

## Later: features

| Item | Why | Plan |
|---|---|---|
| Upgrading the layout | There is one layout, 1, so nothing upgrades yet | The first change of layout comes with its upgrade, run under the start lock, and its tests |
| Metrics and logs of slow saves, conflicts and reconnects | Today only failed calls say anything | A setting that logs each one, in a form to count |
| Deleting one user's graph | Privacy requests | A documented way, with a test that nothing of theirs is left |
| A rolling deploy that changes a node type | neojac refuses rows that do not fit a type as it starts, so two versions with different types can't share a schema | Test which changes both versions can read, such as a new field with a default, and document a procedure |
| `every()` without reading every row first | It holds all rows in memory: about 800 MB for 1,100,000 rows | Read them in pages within one moment, if neojac's `sweep` can use it |
| Rotating a password without a restart | A password is read as an instance starts | Read it again before each login, if neojac's host gives a value that can change |

## Not planned

| Item | Why |
|---|---|
| AWS RDS IAM logins and client certificates | Only SCRAM-SHA-256 passwords are supported. Each would need a way to make or hold credentials, and a test against the real service |
| Reads from replicas | Every call reads from the primary, so that it sees the last save. A replica can be behind |

## What only neojac can change

These come from how neojac uses a store, so they are the same with its `sqlite`. They are written up
for neojac's maintainers.

| Item | What we measured |
|---|---|
| No unique keys ([neojac#133](https://github.com/jaseci-labs/neojac/issues/133), [#134](https://github.com/jaseci-labs/neojac/issues/134)) | Two instances asked at once to add one key both added it in 96 to 98 runs of 100, although each looked first. A lock in the app does not help across instances |
| A value that every call changes | A counter raised by every call: 15 to 64% of calls answered 409, with 2 to 8 instances. No count was lost, but a call that ran again could count twice |
| Work done twice after a conflict | A call that runs again can repeat part of its work, also on `sqlite` shared by two instances. The [operations guide](docs/operations.md#make-calls-safe-to-repeat) says how to make calls safe to repeat |
| A save whose result was unknown and was kept | neojac would show new nodes twice, so the instance refuses calls or ends, as `on_unknown_kept` says, until it is started again |
