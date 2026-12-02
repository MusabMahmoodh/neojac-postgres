# Security

pgstore is a community plugin, kept by one person. It is not part of neojac.

## Reporting a problem

Please do not put the details of a security problem in a public issue.

- If this repository's **Security** tab has **Report a vulnerability**, use it. Only the maintainers can
  see what you send.
- If it does not, open an issue that asks for a private way to send a report, with no details of the
  problem.

Say which commit of pgstore you use, with your neojac and Postgres versions, and how to show the
problem. Never send a real password, address or data.

## Which versions get fixes

Fixes go to `main`, and to a new release. Use the newest release.

## What pgstore relies on

[Running an app on pgstore](docs/operations.md) says what TLS checks, which logins work, and which
roles must be trusted.
