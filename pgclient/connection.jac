"""One connection to Postgres: it connects, signs in, sends statements and reads their
results."""

import base64;
import secrets;
import socket;
import ssl;
import struct;
import time;
import from jaclang.comptime { target }
import from concurrent.futures { ThreadPoolExecutor, TimeoutError as Late }

glob CHUNK: int = 65536;

obj Result {
    has rows: list[list[str]] = [],
        tag: str = "",
        error: SqlError | None = None;
}

obj Connection {
    has address: Address,
        ca_file: str = "",
        silence: float = 8.0,
        patience: float postinit,
        sock: any postinit,
        incoming: Incoming postinit,
        encoding: str postinit,
        certificate: bytes postinit,
        state: str postinit,
        commit_sent: bool postinit,
        used_at: float postinit;

    def postinit;
    def open(until: float);
    def close;
    def run(statements: list[Statement], until: float, patience: float = 0.0) -> list[Result];
    def commit(until: float);

    def reach(until: float);
    def encrypt(until: float);
    def mechanism(offered: list[bytes], scram: Scram) -> str;
    def login(until: float);
    def allow(until: float);
    def send(data: bytes, until: float);
    def next(until: float) -> tuple[str, bytes];
    def replies(until: float) -> Result;
    def noted(kind: str, body: bytes) -> bool;
    def caught_up;
}

def look_up(host: str, port: int, until: float) -> list[any];
def keep_alive(s: any);
def failed(body: bytes) -> SqlError;
