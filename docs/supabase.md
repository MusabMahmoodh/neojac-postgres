# Using Supabase

pgstore and the other plugins run on a Supabase project's Postgres, through either of Supabase's
poolers. This page says which address to use, how to check TLS, and what to watch for. It was tested on
Supabase Postgres 17.12 (see [what has been tested](../README.md#what-has-been-tested)).

## 1. Check the project's Postgres version

pgstore needs Postgres 17 or newer. In the dashboard, **Project Settings > Infrastructure** shows the
version. An older project has to be upgraded first.

## 2. Pick an address

In the dashboard, the **Connect** button lists three connection strings. Use one of the two pooler ones:

| Address | Port | Use it when | Add |
|---|---|---|---|
| Session pooler | 5432 | The usual choice: an app that runs all the time, on any network | nothing |
| Transaction pooler | 6543 | Many short-lived instances that would run out of session connections | `?pgbouncer=true` |
| Direct connection | 5432 | Only where the app can reach IPv6, or with Supabase's IPv4 add-on | nothing (not tested) |

A pooler address looks like this, with your project's reference in the user name:

```
postgresql://postgres.<project-ref>:<password>@aws-<n>-<region>.pooler.supabase.com:5432/postgres
```

- **The transaction pooler needs `pgbouncer=true`.** It answers only the first of several statements
  sent together while no transaction is open, so without it a call waits until `read_seconds` or
  `write_seconds` and fails. With it, each such statement is sent on its own, which costs a round trip
  each. The session pooler does not need it.
- Write special characters in the password as `%XX` (`@` is `%40`).
- The address is a secret. Set it as `DATABASE_URL` (or `JAC_STORE_URL`) where the app runs, never in
  `jac.toml` or in the image.

## 3. Trust Supabase's CA

TLS is always checked, and the system's CA certificates do **not** verify Supabase's server. Download
the CA from the dashboard (**Project Settings > Database > SSL Configuration**, the file is
`prod-ca-2021.crt`) and point the plugins at it:

```toml
[store.pgstore]
schema = "my_app"
ca_file = "/etc/my_app/prod-ca-2021.crt"
```

or, where the app runs, `JAC_STORE_CA_FILE=/etc/my_app/prod-ca-2021.crt`. With the place, give the same
file to each plugin: `JAC_AUTH_CA_FILE`, `JAC_LIMITS_CA_FILE`, `JAC_SCHEDULE_CA_FILE` and
`JAC_FILES_CA_FILE` (see [the other plugins' settings](plugins.md#settings)). Put the file in the image or mount it: it is not a
secret.

## 4. Run

```sh
neojac install
neojac build api
JAC_STORE_CA_FILE=/etc/my_app/prod-ca-2021.crt \
DATABASE_URL='postgresql://postgres.<project-ref>:<password>@aws-<n>-<region>.pooler.supabase.com:5432/postgres' \
  dist/api-linux-x86_64
```

For the transaction pooler, use port 6543 and end the address with `?pgbouncer=true`.

The first start makes the schemas (`my_app`, and `pglimits`, `pgschedule`, `pgauth`, `pgfiles` for
the other plugins). The `postgres` user Supabase gives you may do that.

## Things to know

- **Distance costs time on every call.** Each save and read is at least one round trip to the
  database, and more through the transaction pooler. Run the app in the same region as the project.
  In the test, with the app about 134 ms away, a read took 279 ms at the median.
- **Pool size.** The session pooler holds one database connection for each connection an instance
  opens, and your plan limits how many there are. Count instances times connections before you scale
  out; the transaction pooler is the answer when that runs out.
- **Keep these schemas out of Supabase's Data API.** By default Supabase's REST and GraphQL APIs expose
  only `public`. Don't add pgstore's schemas to **Exposed schemas**: the graph would then be readable
  with the project's API keys, without going through your app.
- **Password logins only.** SCRAM-SHA-256 with a password of printable ASCII characters. Supabase's
  other login methods are not supported.
- **Backups.** Supabase's restores bring every schema back to one moment. Stop every instance before
  you restore, as [Backups](operations.md#backups) says.
- **The direct address was not tested.** On the free plan it is IPv6 only.
