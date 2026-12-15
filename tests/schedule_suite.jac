"""pgschedule against real servers: whose turn each scheduled function is, so one instance runs it."""

import os;
import shutil;
import signal;
import subprocess;
import time;

def started(program: str, schema: str, step: str, seconds: str, env: dict[str, str]) -> any;
def heard(procs: list[any], word: str) -> list[list[str]];
def schedule_tests(w: Work, checks: Checks, port: int);
