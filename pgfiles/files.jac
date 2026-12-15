"""pgfiles: the files plugin that keeps a file's bytes in Postgres, in pieces."""

import threading;
import time;
import from common.contract { DataError, Host, Secret }
import from files.contract { Files, Kept }
import from pgclient.address { Address, parse_address }
import from pgclient.connection { Connection, Result }
import from pgclient.errors { Lost, Refused, SqlError }
import from pgclient.wire { Param, Statement, bigint, bytea, text, texts, unhexed }

glob NAME_CHARS: str = "abcdefghijklmnopqrstuvwxyz0123456789_",
     COLUMNS: str = "id, size::text, ctype, made::text, whole::text";

obj FilesError(Exception) {}

obj PgFiles(Files) {
    has url: Secret = Secret(variable="DATABASE_URL"),
        schema: str = "pgfiles",
        tls: str = "verify",
        ca_file: str = "",
        piece_kib: int = 1024,
        connect_seconds: float = 5.0,
        silence_seconds: float = 15.0,
        call_seconds: float = 30.0,
        reconnect_after_idle_seconds: float = 240.0;

    has conn: Connection | None postinit,
        turn: any postinit;

    def postinit;
    def checked;
    def at(table: str) -> str;
    def connected(until: float) -> Connection;
    def asked(statements: list[Statement]) -> list[Result];
    def rows(sql: str, params: list[Param] = []) -> list[list[str]];
    def lay_out;

    def open(host: dyn Host);
    def kept_as -> str;
    def piece -> int;
    def begin(id: str, ctype: str);
    def append(id: str, offset: int, piece: bytes) -> int;
    def finish(id: str) -> Kept;
    def stat(id: str) -> Kept | None;
    def read(id: str, start: int, most: int) -> bytes;
    def drop(ids: list[str]);
    def every -> Iterator[Kept];
}

def kept_of(r: list[str]) -> Kept;
