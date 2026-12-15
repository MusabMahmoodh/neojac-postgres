"""Outages and long runs: Postgres killed, the network cut, a full disk, a failover, and writers for minutes."""

import os;
import shutil;
import signal;
import subprocess;
import threading;
import time;

def ops_tests(w: Work, checks: Checks, port: int);
def killed(s: StoreSuite, program: str);
def network_cut(s: StoreSuite, program: str);
def idle_dropped(s: StoreSuite, program: str);
def locked_table(s: StoreSuite, program: str);
def long_reader(s: StoreSuite, program: str);
def rotated(s: StoreSuite, program: str);
def slot_left(s: StoreSuite, program: str);
def big_graph(s: StoreSuite, program: str);
def failover(s: StoreSuite, program: str);
def disk_full(s: StoreSuite, program: str);
def fleet(w: Work, checks: Checks, port: int, program: str);
def long_writers(s: StoreSuite, program: str);
def in_background(s: StoreSuite, sql: str) -> threading.Thread;
