"""pglimits: the limits plugin that keeps the times of each counted use in Postgres, by Postgres's clock."""

import threading;
import time;
import from common.contract { DataError, Host, Secret }
import from limits.contract { Limits }
import from pgclient.address { Address, parse_address }
import from pgclient.connection { Connection, Result }
import from pgclient.errors { Lost, Refused, SqlError }
import from pgclient.wire { Statement, bigint, text }

glob SWEEP_EVERY: int = 1000,
     NAME_CHARS: str = "abcdefghijklmnopqrstuvwxyz0123456789_";

obj PgLimits(Limits) {
    has url: Secret = Secret(variable="DATABASE_URL"),
        schema: str = "pglimits",
        tls: str = "verify",
        ca_file: str = "",
        connect_seconds: float = 5.0,
        silence_seconds: float = 5.0,
        call_seconds: float = 5.0,
        when_down: str = "refuse",
        down_seconds: int = 5,
        reconnect_after_idle_seconds: float = 240.0;

    has conn: Connection | None postinit,
        turn: any postinit,
        calls: int postinit,
        said: str postinit;

    def postinit;
    def open(host: dyn Host);
    def checked;
    def connected(until: float) -> Connection;
    def asked(statements: list[Statement], until: float) -> list[Result];
    def lay_out;
    def counted(key: str, limit: int, seconds: int) -> int;
    def down(why: str) -> int;
    def consume(scope: str, actor: str, limit: int, seconds: int) -> int;
}

def wait_of(times: list[float], tried: float, seconds: int) -> int;
def parsed_times(said: str) -> list[float];
