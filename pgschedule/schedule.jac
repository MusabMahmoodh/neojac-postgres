"""pgschedule: the schedule plugin that keeps whose turn each scheduled function is, so one instance runs it."""

import os;
import secrets;
import socket;
import threading;
import time;
import from common.contract { DataError, Host, Secret }
import from schedule.contract { Scheduled, Scheduler }
import from pgclient.address { Address, parse_address }
import from pgclient.connection { Connection, Result }
import from pgclient.errors { Lost, Refused, SqlError }
import from pgclient.wire { Statement, text }

glob NAME_CHARS: str = "abcdefghijklmnopqrstuvwxyz0123456789_";

obj Turn {
    has mine: bool,
        after: float;
}

obj PgSchedule(Scheduler) {
    has url: Secret = Secret(variable="DATABASE_URL"),
        schema: str = "pgschedule",
        tls: str = "verify",
        ca_file: str = "",
        connect_seconds: float = 5.0,
        silence_seconds: float = 5.0,
        call_seconds: float = 5.0,
        hold_seconds: int = 30,
        tick: float = 0.25,
        reconnect_after_idle_seconds: float = 240.0;

    has conn: Connection | None postinit,
        turn: any postinit,
        me: str postinit;

    def postinit;
    def open(host: dyn Host);
    def checked;
    def connected(until: float) -> Connection;
    def asked(statements: list[Statement]) -> list[Result];
    def lay_out;
    def claim(s: Scheduled) -> Turn;
    def renew(s: Scheduled, running: bool) -> bool;
    def keep(s: Scheduled, stop: list[bool]);
    def turn_of(s: Scheduled, waiting: list[bool], at: int) -> Callable[[], None];
    def keep_time(work: list[Scheduled], on_loop: Callable[[Callable[[], None]], None]);
    def start(work: list[Scheduled], on_loop: Callable[[Callable[[], None]], None]);
}

def wait_of(row: list[str], every: float) -> float;
def run_once(s: Scheduled);
