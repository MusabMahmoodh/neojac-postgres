"""What every suite uses: its own Postgres servers, certificates, a work directory, programs it runs, and checks."""

import os;
import secrets;
import shutil;
import socket;
import subprocess;
import sys;
import time;

obj Ran {
    has code: int,
        out: str,
        err: str,
        took: float;
}

obj Checks {
    has ran: int = 0,
        failed: int = 0;

    def note(ok: bool, what: str, detail: str = "");
}

def needed(name: str) -> str;

def run(
    args: list[str], env: dict[str, str] = {}, cwd: str = ".", limit: float = 300.0, given: str = ""
) -> Ran;

def must(args: list[str], env: dict[str, str] = {}, cwd: str = ".", given: str = "") -> str;

def shown(text: str, secret: str) -> str;

def write_file(path: str, text: str);

def free(port: int) -> bool;

obj Work {
    has neojac: str,
        pgbin: str,
        dir: str,
        repo: str;

    def at(name: str) -> str;

    def library(name: str);

    def build(project: str, app: str) -> str;
}

def authority(w: Work, name: str);

def certificate(w: Work, name: str, names: str, dates: list[str] = ["-days", "1"]);

obj Postgres {
    has w: Work,
        port: int,
        tls: bool = False,
        password: str postinit,
        owner: str postinit,
        data: str postinit,
        sock: str postinit;

    def postinit;

    def tool(name: str) -> str;

    def make;

    def use(name: str);

    def control(args: list[str]) -> Ran;

    def start;

    def reload;

    def stop(mode: str = "fast");

    def sql(database: str, text: str) -> str;

    def ask_app(port: int, text: str) -> str;

    def url(host: str = "127.0.0.1", port: int = 0) -> str;
}
