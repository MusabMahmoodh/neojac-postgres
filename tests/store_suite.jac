"""The store against real servers: saves cut at each step, unknown saves, conflicts, and the same replies as sqlite."""

import os;
import shutil;
import signal;
import subprocess;
import time;

def shipped(w: Work) -> str;

def all_broken(s: StoreSuite);
def through_bouncer(s: StoreSuite);
def prepared(w: Work, checks: Checks, port: int) -> StoreSuite;
def store_bench(w: Work, checks: Checks, port: int);
def store_tests(w: Work, checks: Checks, port: int);
