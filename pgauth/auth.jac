"""pgauth: the auth plugin that keeps accounts, sessions, device codes and mailed links in Postgres."""

import secrets;
import threading;
import time;
import from common.contract { DataError, Secret }
import from auth.contract { AuthHost }
import from pgaccountbook { AccountsAuth, Book }
import from pgclient.address { Address, parse_address }
import from pgclient.connection { Connection, Result }
import from pgclient.errors { Lost, Refused, SqlError }
import from pgclient.wire { Param, Statement, bigint, text }

glob NAME_CHARS: str = "abcdefghijklmnopqrstuvwxyz0123456789_";

obj BookError(Exception) {}

obj PgBook(Book) {
    has conn: Connection,
        schema: str,
        connect_seconds: float,
        call_seconds: float,
        reconnect_after_idle_seconds: float;

    has turn: any postinit,
        key: bytes postinit;

    def postinit;
    def at(table: str) -> str;
    def connected(until: float) -> Connection;
    def asked(statements: list[Statement]) -> list[Result];
    def rows(sql: str, params: list[Param] = []) -> list[list[str]];
    def lay_out;

    def session(key: str) -> tuple[str, float] | None;
    def begin(key: str, user: str, expires: float, now: float);
    def end(key: str);
    def account(name: str) -> tuple[str, str] | None;
    def add(username: str, email: str, password: str, now: float) -> bool;
    def known(provider: str, external_id: str) -> str;
    def identity(provider: str, external_id: str, user: str, now: float) -> str;
    def identities(provider: str) -> list[str];
    def away_key -> bytes;
    def expect(code: str, key: str, expires: float, now: float) -> bool;
    def decide(code: str, user: str, now: float) -> bool;
    def collect(key: str, now: float) -> tuple[bool, str] | None;
    def address(user: str) -> tuple[str, bool];
    def give_address(user: str, email: str) -> bool;
    def link(key: str, user: str, purpose: str, expires: float, now: float);
    def check(key: str, now: float) -> str;
    def reset(key: str, password: str, now: float) -> str;
}

obj PgAuth(AccountsAuth) {
    has url: Secret = Secret(variable="DATABASE_URL"),
        schema: str = "pgauth",
        tls: str = "verify",
        ca_file: str = "",
        connect_seconds: float = 5.0,
        silence_seconds: float = 8.0,
        call_seconds: float = 10.0,
        reconnect_after_idle_seconds: float = 240.0;

    def open_book(host: dyn AuthHost) -> dyn Book;
}

def num(value: float) -> Param;
