"""A TCP proxy between the client and Postgres that delays, stalls, cuts or forgets a connection on cue."""

import queue;
import socket;
import threading;
import time;

obj Proxy {
    has port: int,
        server_port: int,
        mode: str,
        dark: float = 0.0,
        armed: bool = True,
        delay: float = 0.0,
        stalled: bool = False,
        forget_after: float = 0.0,
        ready: bool = False,
        idle: bool = False,
        listener: any postinit,
        turn: threading.Lock postinit,
        broken_at: float postinit,
        held: list[any] postinit,
        log: list[str] postinit;

    def postinit;

    def start;

    def stop;

    def accept;

    def end(s: any);

    def deliver(due: queue.Queue[tuple[float, bytes]], client: any);

    def back(server: any, client: any, cut: threading.Event);

    def first_save(data: bytes) -> int;

    def serve(client: any);
}
