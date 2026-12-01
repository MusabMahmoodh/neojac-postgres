import base64;
import secrets;
import socket;
import ssl;
import struct;
import threading;
import time;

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
        sock: any postinit,
        incoming: Incoming postinit,
        settings: dict[str, str] postinit,
        state: str postinit,
        commit_sent: bool postinit;

    def postinit;
    def open(until: float);
    def close;
    def run(statements: list[Statement], until: float) -> list[Result];
    def commit(until: float);

    def reach(until: float);
    def encrypt(until: float);
    def login(until: float);
    def allow(until: float);
    def send(data: bytes, until: float);
    def next(until: float) -> tuple[str, bytes];
    def replies(until: float) -> Result;
}

def look_up(host: str, port: int, until: float) -> list[any];
def failed(body: bytes) -> SqlError;
