# Changelog

## Unreleased

- `pgstore`, a `store` plugin that keeps an app's graph in Postgres 17 or newer, so that several
  instances can share it.
- A Postgres client in Jac: TLS that is always checked unless it is turned off, SCRAM-SHA-256 logins that check
  the server too, and a limit on every wait.
- Saves in one order, kept whole or not at all. A save whose connection is lost is looked up before it is
  tried again.
- Tests in Jac: the client, the store, PgBouncer, outages, races, apps that install the plugin from git,
  speed, and a check that removing each safeguard makes a test fail.
