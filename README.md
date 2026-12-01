# neojac-postgres

`pgstore` is a `store` plugin for [neojac](https://github.com/jaseci-labs/neojac). It keeps an app's
graph in Postgres, so that several instances of the app can share it. The app's modules do not change.

**Status: in development. Try it with data you can lose, and not in production.** See
[What has been tested](#what-has-been-tested). There is no release yet, so install a commit.

This is a community plugin. It is not part of neojac and is not an official neojac plugin.

## Install it

It needs Postgres 17 or newer, with a UTF-8 database, and neojac 0.5.7 (older ones have not been tried).
In the app's `jac.toml`, with the full hash of a commit of this repository as the `rev`:

```toml
[packages]
pgstore = { git = "https://github.com/MusabMahmoodh/neojac-postgres", rev = "<commit>" }

[store]
plugin = "pgstore"

[store.pgstore]
schema = "my_app"
```

Then, for an app named `api`:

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

## Settings

Each is a key of `[store.pgstore]`, and `JAC_STORE_<NAME>` overrides it where the app runs.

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

## The address

`postgresql://user:password@host:port/database`, with one host. The port is 5432 and the database is
the user's name unless you give them. Write special characters in the password as `%XX` (`@` is `%40`).

- **TLS is checked unless you turn it off.** `sslmode` may be `require`, `verify-ca` or `verify-full`,
  and all three are checked in full, which is stricter than libpq for the first two. `disable` also
  needs `tls = "off"`.
- **Any other parameter is refused,** `channel_binding` included. Some providers add it to the address
  they give you. pgstore does not support channel binding, so it can't do what `require` asks for.
- **Only SCRAM-SHA-256 logins work,** with a password of printable ASCII characters.

## When something goes wrong

- **A save whose connection is lost** is looked up by its token, and is tried again at most once. It is
  not kept twice.
- **"may or may not have been kept":** the lookup could not finish in time. The next call looks it up
  again. If the save was not kept, the app goes on.
- **"restart this instance":** that save was kept, or it is too late to find out. The instance refuses
  every call until you restart it, because neojac would otherwise show new nodes twice in its memory.
  The data in Postgres is whole.
- **"To start empty, move that directory aside":** neojac adds this to every message about data that
  can't be opened. It does not apply here: neither that nor `--fresh` empties Postgres.
- **`undefined hidden symbol` from a build:** build again with `NEOJAC_CACHE_DIR` set to a new, empty
  directory ([neojac#123](https://github.com/jaseci-labs/neojac/issues/123)).

## What it does not do

It shares the graph only. Accounts, rate limits, files and scheduled functions each have a plugin of
their own in neojac, and the ones neojac ships keep their data on one machine or in one process. So an
app that runs on several machines needs shared plugins for those too, sign-in included.

It does not cover a failover to a server that had not received a save.

## What has been tested

On Linux x86_64, with neojac 0.5.7 and Postgres 18.6, in native and cpython apps:

- The client's TLS, logins, time limits, misbehaving servers, and connections cut at COMMIT.
- The same calls to the store as neojac's `sqlite` plugin gets, with the same replies.
- Saves cut at each step, a lock left behind, and saves left unknown, with short time limits.
- Two instances of an app on one machine that share a graph and write at once, and a restart of both.

Not tested yet: PgBouncer or any other pooler, Postgres 17 and 19, a server that stops or restarts
while an app runs, a role without the right to create the schema, large graphs, long runs, and speed.
Expect calls to be slower than with `sqlite`, since each one asks the server at least once.

## Run the tests

`neojac test client/address.jac` (and `client/wire.jac`, `client/login.jac`) need no database.
`tests/client/run.sh`, `tests/store/run.sh` and `tests/app/run.sh` each start a Postgres of their own.
The top of each says what it needs.

## License

[MIT](LICENSE). Parts are adapted from neojac: see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
