# Running an app on pgstore

This page is for whoever runs the database and the app. How to install pgstore, and every setting, is
in the [README](../README.md).

## The database and its role

Use Postgres 17 or newer with a UTF-8 database. pgstore refuses anything else as the app starts. It
needs 17 for `transaction_timeout`, which frees the lock of an app that stopped in the middle of a save.

**One role that owns its schema** is the simplest. With a role `app` in a database `app`:

```sql
grant create on database app to app;
```

The first instance to start makes the schema and its tables. Others that start at the same time wait
for it.

**A role with fewer rights** works once the tables exist. Start the app once as the schema's owner, then
give the app's own role this, here for a schema `my_app` and a role `my_app_user`:

```sql
grant usage on schema my_app to my_app_user;
grant select, insert, update, delete on all tables in schema my_app to my_app_user;
```

- **Only roles you trust may own or change the schema.** pgstore uses the tables it finds under its
  schema's name. A role that can make a schema in your database could make that one first. Make the
  schema yourself, or give the right to make schemas to no one else.
- **Each app has a schema of its own,** and every instance of one app uses the same one.
- **Each instance uses one connection.** Allow a few more, for instances that restart.

## TLS

By default pgstore checks the server's certificate and that it is for the host in the address. It
never goes on without TLS when that fails.

- **A provider with its own CA:** download its CA certificate and set `ca_file`, or
  `JAC_STORE_CA_FILE` where the app runs. The path is read on the machine the app runs on.
- **On Linux,** a native app uses the system's OpenSSL 3 and its CA certificates. Container images
  often leave these out.
- **`tls = "off"`** sends your data as plain text, and does not check who the server is. Anyone on the
  network between the two can read and change it. pgstore does not check that the host is local, so use
  this only on a network you trust, such as one machine.
- **Channel binding** (SCRAM-SHA-256-PLUS) is used where the server offers it over TLS, unless the
  address says `channel_binding=disable`. With `require`, a server or a pooler that does not offer it is
  refused. PgBouncer ends TLS itself, so the binding is to PgBouncer's certificate.
- **Only SCRAM-SHA-256 password logins work.** `trust`, `cert`, `peer`, MD5 and plain passwords are
  refused. The password must be printable ASCII.
- **The role's password must be stored with 4096 to 100000 SCRAM rounds.** Postgres uses its
  `scram_iterations` (4096 by default) as the password is set, so set the password again after you
  change it.

## Time limits

Saves to one schema take turns, as with neojac's `sqlite`. A save locks one row first, so a slow
connection slows every instance's saves.

| What | Limit |
|---|---|
| A save waits for another | `lock_seconds` at a time, until `write_seconds` |
| A lock left by an app that stopped in the middle of a save | Postgres frees it within `transaction_seconds` |
| A whole save, with its one repeat and the search for its token | `write_seconds` |
| One read, with its one repeat | `read_seconds` |
| The server sends nothing | `silence_seconds`. A read that may be large waits up to half of its limit, so that it can be tried again. A first start waits up to `write_seconds` |
| Connecting, looking up the host's name included | `connect_seconds` |

- **A large save or read has more time:** one second more for each batch after the first in
  `transaction_seconds` and `read_seconds`, and two in `write_seconds`. A batch of a save is about 1,000
  rows or 256 KB, and one of a read by ids is 5,000 ids. So a lock left by a large save lasts that much
  longer, and other saves may fail meanwhile. They say that nothing was saved.
- **Some work is outside these limits.** When a save's result is unknown, the next call looks it up
  first, for up to `write_seconds`. Ending a failed transaction can take up to `silence_seconds`.
- **A hung name lookup** does not hold the app past `connect_seconds`, but its thread stays until the
  system gives up on it.
- **Calls take turns in one instance's store,** so a slow database slows every call of that instance.
- **Reads that may be large** are of every row, of a type, of what others changed, of every caller's
  root, and of more than 1,000 ids.
- pgstore checks the limits of a save against each other as the app starts, and says how they must be
  ordered. Keep `read_seconds` above twice `silence_seconds`, so that a read can be tried again.

## PgBouncer

pgstore is made for transaction pooling: each operation is one transaction, and each limit is set for
that transaction alone. It uses no session locks, `LISTEN`, temporary tables or named statements. The
README says what has been tested.

- **PgBouncer has limits of its own,** such as `transaction_timeout`, `idle_transaction_timeout` and
  `query_timeout`. They are off by default. If you set one, make it longer than the longest
  transaction: the largest of `transaction_seconds`, `read_seconds` and `write_seconds`, and the more
  time that large saves and reads have. `query_wait_timeout` is how long a call waits for a server
  connection. Keep it above `silence_seconds`.
- **Each instance needs at most one server connection at a time.** A small pool makes calls wait.
- TLS from the app ends at PgBouncer. Set up TLS from PgBouncer to Postgres there.

## When a save's result is unknown

A connection can be lost after the app asked Postgres to commit and before it heard the answer. Each
save has a token, stored with it, so pgstore connects again and looks for it:

| It finds | What happens |
|---|---|
| The token | The save was kept, and the call goes on |
| No token | The save was not kept. It is tried again, once |
| Nothing, since it can't reach Postgres in time | The call fails. Its message says the save "may or may not have been kept" |

In the last case, the next call looks again. If the save was not kept, the app goes on. **If it was
kept, the instance refuses every call and says "restart this instance".** Restart it. It then reads the
graph from Postgres, with that save in it once.

- The failed call's caller got an error although its work was kept. If it calls again, the work is done
  twice, unless the app checks for that.
- Tokens are kept for an hour. After 50 minutes without an answer, the instance asks to be restarted
  and no longer looks.
- The other instances go on as usual.

**Or let it end itself:** with `on_unknown_kept = "exit"`, the instance writes why and ends with status
75. Whatever runs it (Kubernetes, systemd, a container's restart rule) starts it again, and it reads the
graph afresh. Otherwise, a health check that makes a call that reads the graph sees the refusal; look
for `restart this instance` in the app's log.

## Rotating the password

A password is read as an instance starts. To change it with no downtime, use two roles:

1. Make a second role that is a member of the first: `create role app_b login password '...'; grant app to app_b;`
2. Restart the instances one at a time with `DATABASE_URL` naming `app_b`.
3. Change the first role's password, or drop its `login`. Next time, go back the other way.

An instance whose password is changed under it goes on with the connection it has, and is refused at its
next login with `password authentication failed`.

## Locks, vacuum and long transactions

- **`VACUUM FULL`, `REINDEX` without `CONCURRENTLY`, `CLUSTER` and most `ALTER TABLE`** lock a table so
  that saves wait. A save waits `lock_seconds` at a time, until `write_seconds`, and then fails with
  "nothing was saved". Run them while the app is stopped, or use `REINDEX CONCURRENTLY`.
- **A long transaction of another client** (an analytics query, `pg_dump`) does not stop saves, but
  vacuum can't clear rows that changed while it runs, so tables grow until it ends.
- **A replication slot that nothing reads** keeps every WAL file, so the disk fills. Set
  `max_slot_wal_keep_size`, and drop slots that are no longer used.
- **Transaction ids:** each save is one transaction. Let autovacuum run; watch
  `age(datfrozenxid)` in `pg_database`.

## What to watch

| Watch | In |
|---|---|
| Lock waits on the `meta` row and on `rows` | `pg_stat_activity` (`wait_event_type = 'Lock'`), `pg_locks` |
| Slow statements | `pg_stat_statements`, `log_min_duration_statement` |
| Connections in use, and the limit | `pg_stat_activity`, `max_connections` |
| Table and index sizes, dead rows | `pg_stat_user_tables` (`n_dead_tup`), `pg_total_relation_size` |
| WAL kept and slots | `pg_ls_waldir()`, `pg_replication_slots` |
| Transaction-id age | `age(datfrozenxid)` |
| The app's own messages | `nothing was saved`, `may or may not have been kept`, `restart this instance` |

## Make calls safe to repeat

When instances change the same data at once, neojac runs the calls in flight again. A save takes
everything an instance has in memory, with what a call still running has changed so far. So if that call
runs again, part of its work can be done twice, and if it ends with a 409, part of it can be kept
([An app's data](https://github.com/jaseci-labs/neojac/blob/main/docs/apps/data.md)). This is so with
every `store` plugin. In our tests of two instances, it happened with pgstore, and with `sqlite` on a
shared file in 1 of 20 rounds.

- **Look before you add.** Give what a call makes a key of its own, such as a request's id, and make it
  only if it is not there. The call that runs again then finds it.
- **Two instances can each add the same key at the same time.** neojac's store has no unique keys, so
  looking first does not stop it: in our test, two instances asked to add one key at once both added it
  in 96 to 98 runs of 100. Where a key must be unique, have one instance make it, or check for doubles
  when you read.
- **Adding to a number can count twice, and a number many calls change makes many of them conflict.**
  In our test of a counter that every call raised, 15 to 64% of calls were answered 409, with 2 to 8
  instances. Where that matters, keep one item with its own key for each thing counted, and count those.
- **What a call does outside the graph is done again,** such as a letter or a payment. Give it a key
  that the other service recognises as a repeat.
- **After a 409, look before you try again.** Use the same key.

## Backups

Back up the whole schema at one moment, and restore it whole. `pg_dump` does this. Give it Postgres's
own address, not a pooler's:

```sh
pg_dump --schema=my_app --format=custom --file=my_app.dump 'postgresql://user@host/database'
```

Stop every instance before you restore. An instance that keeps running has a newer graph in memory than
the one you restored. Do not restore some of the tables, and do not change rows by hand: the counts,
the marks and the rows must agree.

`neojac run --fresh` and "To start empty, move that directory aside" do not touch Postgres. To start
empty, stop every instance and drop the schema. **This deletes its data:**

```sql
drop schema my_app cascade;
```

## Restores and failovers under running instances

An instance knows how far it has read: a count of saves. If the database is restored from a backup, or
fails over to a server that lacks the last saves, that count can be higher than the database's. pgstore
then makes neojac read everything it holds again, so the instance serves what the database holds.

This is not enough when, by the time the instance next calls, the database has as many saves again as
the instance last saw: different saves under the same count look like nothing changed. So after a restore
or a failover, still **restart every instance**, or stop them before you restore.

## Failover

A server that takes over must have every save that was confirmed. With asynchronous replication, it may
lack the last ones. pgstore can't tell: an instance may hold a newer graph than the database, and a
save that was reported as kept can be missing. After such a failover, restart every instance. With
synchronous replication (`synchronous_standby_names` set, and `synchronous_commit` at `on` or
stronger), a confirmed save has reached a standby that was named. Fail over only to such a standby.

## Upgrades

- **pgstore:** change the `rev` to another commit or tag, run `neojac install`, build and test. An older
  pgstore refuses tables that a newer one has laid out, so go back only to one that knows your layout.
  There is one layout so far, 1.
- **neojac:** a neojac whose `store` interface has another version refuses to build with this plugin
  (E2230). Wait for a pgstore made for it.
- **Your own types:** neojac compares what is kept with your node and edge types as the app starts, and
  refuses data that no longer fits. Two versions of an app with different types must not run on one
  schema at once. During a rolling deploy, one could refuse what the other wrote. Stop the old version
  first, or make only changes that both can read.

## What the messages mean

| Message | What to do |
|---|---|
| `has no address` | Set the variable it names |
| `could not be reached`, `took too long` or `closed the connection` | Check the host, the port, the firewall and that Postgres is up |
| `the graph could not be read` | As the app starts or runs. The rest says why, and the data is not damaged by it. Ignore the advice to start empty |
| `SCRAM rounds, which must be` | Set `scram_iterations` in Postgres within the limits above, then set the role's password again |
| `the server's certificate was refused` | Check the host's name, the certificate's dates and `ca_file` |
| `the server does not offer TLS` | Turn on TLS in Postgres. Use `tls = "off"` only on a network you trust |
| `the server refused the login` | Check the user, the password, the database and `pg_hba.conf` |
| `does not ask for a SCRAM-SHA-256 password` | Use `scram-sha-256` in `pg_hba.conf`, and set the password again if it was stored as MD5 |
| `permission denied` | Give the role the rights above |
| `nothing was saved` | The save was not kept. The rest of the message says why |
| `may or may not have been kept` | See [above](#when-a-saves-result-is-unknown) |
| `restart this instance` | Restart it. See [above](#when-a-saves-result-is-unknown) |
| `is laid out as a newer pgstore writes it` | Use that version of pgstore, or a newer one |
