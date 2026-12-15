"""The place: an app built for it, on two instances that share only Postgres."""

import json;
import os;
import re;
import shutil;
import time;

def place_build(w: Work, name: str, place: str) -> str;
def call(s: Server, function: str, args: dict[str, any], token: str = "") -> str;
def data_of(reply: str) -> any;
def place_story(a: Server, b: Server) -> list[str];
def timed(s: Server, token: str, count: int) -> str;
def place_tests(w: Work, checks: Checks, port: int);
