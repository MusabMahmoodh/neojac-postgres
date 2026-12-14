"""pgstore: the store plugin that keeps an app's graph in Postgres, as rows that several instances share."""

import os;
import secrets;
import struct;
import sys;
import time;
import from common.contract { DataError, Host, Secret }
import from pgclient.address { Address, parse_address }
import from pgclient.connection { Connection, Result }
import from pgclient.errors { Lost, Refused, SqlError }
import from pgclient.wire { Param, Statement, bigint, bigints, text, texts }
import from store.contract { Changed, Row, Store, StoreConflict, Writing }

glob LAYOUT: int = 1,
     OLDEST: int = 170000,
     KEPT_GONE: int = 4096,
     KEPT_TOKENS: str = "1 hour",
     TOKEN_KNOWN: float = 3000.0,
     BATCH_ROWS: int = 1000,
     BATCH_BYTES: int = 262144,
     BATCH_IDS: int = 5000,
     BATCH_SECONDS: float = 1.0,
     COLUMNS: str = "id, kind, type, data, src, dst, ord, version";

obj StoreError(DataError) {}

obj Step {
    has statement: Statement,
        wanted: list[str] = [],
        places: list[int] = [],
        unwanted: bool = False,
        size: int = 0;
}

obj Batch {
    has rows: list[Row] = [],
        places: list[int] = [],
        ords: list[int] = [],
        size: int = 0;
}

obj PgStore(Store) {
    has url: Secret = Secret(variable="DATABASE_URL"),
        schema: str = "pgstore",
        tls: str = "verify",
        ca_file: str = "",
        connect_seconds: float = 5.0,
        silence_seconds: float = 8.0,
        lock_seconds: float = 2.0,
        statement_seconds: float = 5.0,
        idle_seconds: float = 5.0,
        transaction_seconds: float = 10.0,
        write_seconds: float = 30.0,
        read_seconds: float = 30.0,
        on_unknown_kept: str = "refuse",
        reconnect_after_idle_seconds: float = 240.0;

    has address: Address | None postinit,
        conn: Connection | None postinit,
        pending: str postinit,
        pending_since: float postinit,
        stopped: bool postinit;

    def postinit;

    def kept_as -> str;

    def open(host: dyn Host);

    def types -> dict[str, int];

    def shapes -> dict[str, str];

    def of_type(type_name: str) -> list[Row];

    def rows(ids: list[str]) -> list[Row];

    def edges(id: str) -> list[Row];

    def mark -> int;

    def since(mark: int) -> Changed | None;

    def write(w: Writing) -> int;

    def every -> Iterator[Row];

    def root_of(user: str) -> str;

    def roots -> list[str];

    def shared_root -> str;

    def checked;
    def lay_out;
    def tables -> list[str];
    def at(table: str) -> str;

    def connected(until: float) -> Connection;
    def limits(lock: float, statement: float, transaction: float) -> Statement;
    def begun(until: float, transaction: float) -> Connection;
    def undo(c: Connection);

    def ask(sql: str, params: list[Param] = []) -> list[list[str]];
    def one_moment(groups: list[list[Statement]], large: bool) -> list[Result];
    def many(sql: str, params: list[Param], large: bool) -> list[list[str]];
    def read(limit: float, work: Callable[[float], list[Result]]) -> list[Result];

    def planned(w: Writing, token: str) -> list[Step];
    def inserting(b: Batch, fresh: int) -> Step;
    def updating(b: Batch) -> Step;
    def removing(b: Batch) -> list[Step];
    def save(steps: list[Step], until: float) -> int;
    def find(token: str, until: float) -> int;
    def look_up(token: str, until: float) -> int;
    def settled;
    def unknown(token: str) -> StoreError;
}

def failed_with(said: str) -> StoreError;
def number(s: str) -> int;
def row_of(r: list[str]) -> Row;
def first_error(got: list[Result]) -> SqlError | None;
def flights(steps: list[Step]) -> list[list[Step]];
