"""pgauth against real servers: an app signs up, signs in and calls, and answers as with neojac's accounts plugin."""

import json;
import os;
import shutil;
import subprocess;
import time;
import urllib.error;
import urllib.request;

obj Server {
    has program: str,
        port: int,
        env: dict[str, str],
        proc: any = None;

    def start(data: str);
    def stop;
    def ask(method: str, path: str, body: dict[str, any] | None = None, token: str = "") -> str;
}

def auth_project(w: Work, name: str, plugin: str, host: str) -> str;
def shown(reply: str, tokens: list[str]) -> str;
def story(a: Server, b: Server) -> list[str];
def auth_tests(w: Work, checks: Checks, port: int);
