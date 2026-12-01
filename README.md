# neojac-postgres

A `store` plugin for [neojac](https://github.com/jaseci-labs/neojac) that keeps an app's graph in
Postgres, so that several instances of the app can share it.

**Status: in development. There is nothing to install yet, so do not use it for real data.**

This is a community plugin. It is not part of neojac and is not an official neojac plugin.

## What it is for

A neojac app says `root` and `++>`, and never which database keeps its graph. By default, the graph is
kept in a SQLite file on one machine. This plugin, named `pgstore`, will keep it in Postgres instead,
with no change to the app's modules.

## What it will not do

It will share the graph only. Accounts, rate limits, files and scheduled functions each have a plugin
of their own in neojac. An app that runs as several instances needs shared plugins for those too.

## License

[MIT](LICENSE)
