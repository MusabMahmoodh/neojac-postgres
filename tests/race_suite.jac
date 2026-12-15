"""Writers at once on separate rows and on one row, and readers of one moment, against the store."""

import os;
import signal;
import threading;
import time;

obj Job {
    has s: StoreSuite,
        program: str,
        args: list[str],
        port: int,
        url: str = "",
        limit: float = 120.0,
        got: Ran | None postinit,
        thread: any postinit;

    def postinit;

    def work;

    def start -> Job;

    def result -> Ran;
}

def name_of(program: str) -> str;

def make(s: StoreSuite, program: str, schema: str);

def note(s: StoreSuite, program: str, ok: bool, what: str, detail: str);

def in_order(s: StoreSuite, program: str);

def many_writers(s: StoreSuite, program: str);

def one_moment(s: StoreSuite, program: str);

def starts(s: StoreSuite, program: str);

def token_kept(s: StoreSuite, program: str);

def ahead(s: StoreSuite, program: str);
def frozen_read(s: StoreSuite, program: str);
def waits_to_start(s: StoreSuite, program: str);
def races(s: StoreSuite);

def refused_starts(s: StoreSuite, program: str);

def live(
    s: StoreSuite,
    program: str,
    what: str,
    act: Callable[[str], None],
    seconds: float = 9.0,
    port: int = 0,
    longest: float = 6.5,
);

def backends(s: StoreSuite) -> list[int];

def faults(s: StoreSuite);
