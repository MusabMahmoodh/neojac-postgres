"""pglimits against real servers: uses counted in Postgres, beside the same counts with memory_limits."""

import os;
import shutil;
import subprocess;
import time;

def limits_library(w: Work);
def await_path(path: str, seconds: float) -> bool;
def merged(more: dict[str, str]) -> dict[str, str];
def limits_tests(w: Work, checks: Checks, port: int);
