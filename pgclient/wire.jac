"""Postgres's wire protocol: the messages the client sends, and the ones it reads."""

import struct;

glob PROTOCOL: int = 196608,
     SSL_REQUEST: int = 80877103,
     TEXT: int = 25,
     BIGINT: int = 20,
     TEXTS: int = 1009,
     BIGINTS: int = 1016,
     BYTEA: int = 17,
     MOST: int = 1073741823,
     MOST_OTHER: int = 1048576,
     MOST_LOGIN: int = 65536;

obj Param {
    has type_id: int,
        value: bytes;
}

obj Statement {
    has sql: str,
        params: list[Param] = [];
}

obj Incoming {
    has held: bytes = b"",
        at: int = 0,
        login: bool = True;

    def add(more: bytes);
    def wanted -> int;
    def take -> tuple[str, bytes] | None;
}

def packed(layout: str, n: int) -> bytes;
def cstring(s: str) -> bytes;
def message(kind: bytes, body: bytes) -> bytes;
def ssl_request -> bytes;
def startup(user: str, database: str) -> bytes;
def text(s: str) -> Param;
def bigint(n: int) -> Param;
def bytea(data: bytes) -> Param;
def unhexed(said: str) -> bytes;
def array(type_id: int, of: int, items: list[bytes]) -> Param;
def texts(items: list[str]) -> Param;
def bigints(items: list[int]) -> Param;
def encode(s: Statement) -> bytes;
def row(body: bytes) -> list[str];
def fields(body: bytes) -> dict[str, str];
def status(body: bytes) -> tuple[str, str];
def readable(text: str) -> str;
