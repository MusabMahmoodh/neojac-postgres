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

    def call(function: str, args: dict[str, any] = {}) -> Reply;
}

obj Tally {
    has names: list[str] = ["first"],
        hits: int = 1,
        replies: dict[str, int] = {},
        turn: threading.Lock = threading.Lock();

    def note(function: str, name: str, got: Reply);
}

def work(one: Instance, k: int, tally: Tally);

def holds(both: list[Instance], tally: Tally, checks: Checks, when: str);

def write_both(both: list[Instance], tally: Tally, checks: Checks);

def installed(w: Work, checks: Checks, host: str, git: str, rev: str) -> str;

def app_tests(w: Work, checks: Checks, port: int, git: str, rev: str);
