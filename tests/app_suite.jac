"""Apps that install the plugin from git: restarts, instances that write at once, and the same replies as sqlite."""

import json;
import os;
import shutil;
import subprocess;
import threading;
import time;
import urllib.error;
import urllib.request;

obj Reply {
    has status: int,
        data: any;
}

obj Instance {
    has program: str,
        port: int,
        env: dict[str, str],
        log: str,
        process: any postinit;

    def postinit;

    def start -> bool;

    def said -> str;

    def stop;

    def call(function: str, args: dict[str, any] = {}, token: str = "") -> Reply;

    def auth(action: str, body: dict[str, any]) -> Reply;
}

obj Tally {
    has names: list[str] = ["first"],
        refused: list[str] = [],
        hits: int = 1,
        replies: dict[str, int] = {},
        turn: threading.Lock = threading.Lock();

    def note(function: str, name: str, got: Reply);
}

def work(one: Instance, k: int, tally: Tally);

def holds(both: list[Instance], tally: Tally, checks: Checks, when: str);

def write_both(both: list[Instance], tally: Tally, checks: Checks);

def installed(w: Work, checks: Checks, host: str, git: str, rev: str) -> str;

def instance(w: Work, program: str, port: int, name: str, env: dict[str, str]) -> Instance;
def same_app(w: Work, checks: Checks, pg: Postgres, host: str, program: str);
def unknown_save(w: Work, checks: Checks, pg: Postgres, host: str, program: str);
def load(one: Instance, clients: int, seconds: float) -> list[float];
def bench_app(w: Work, pg: Postgres, host: str, program: str);
def sign_up(one: Instance, user: str, password: str) -> str;
def restored(w: Work, checks: Checks, pg: Postgres, host: str, program: str);
def ends_itself(w: Work, checks: Checks, pg: Postgres, host: str, program: str);
def one_root(w: Work, checks: Checks, pg: Postgres, host: str, program: str);
def many_at_once(w: Work, checks: Checks, pg: Postgres, host: str, program: str);
def hot_counter(w: Work, checks: Checks, pg: Postgres, host: str, program: str);
def find_or_add(w: Work, checks: Checks, pg: Postgres, host: str, program: str);
def app_tests(
    w: Work, checks: Checks, port: int, git: str, rev: str, tests: bool, bench: bool, loading: bool
);
