"""The Postgres client against real servers: TLS, logins, channel binding, time limits and misbehaving servers."""

import os;
import shutil;
import time;

obj ClientSuite {
    has w: Work,
        checks: Checks,
        port: int,
        pg: Postgres postinit,
        programs: list[str] postinit,
        slowest: list[str] postinit;

    def postinit;

    def middle(what: str, want: str, url: str, ca: str, strip: bool);

    def expect(
        what: str,
        want: str,
        step: str,
        url: str,
        ca: str = "",
        tls: str = "verify",
        hostile: str = "",
        cut: str = "",
    );
}

def client_tests(w: Work, checks: Checks, port: int);
