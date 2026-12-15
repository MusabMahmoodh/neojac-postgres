"""A probe the limits suite builds: each step it is given counts uses with pglimits."""

import os;
import sys;
import time;
import from common.contract { Host, Secret }
import from limits.contract { Limits }
import from memlimitslib.limits { MemoryLimits }
import from pglimitslib.limits { PgLimits }

obj Here(Host) {
    def data_dir -> str;
    def upgraded(what: str);
    def secret(s: Secret) -> str;
}

def opened -> dyn Limits;
def shown(waited: int, seconds: int) -> str;
def sequence(l: dyn Limits);
def many(l: dyn Limits, count: int, limit: int, key: str);
def outage(l: dyn Limits);
def await_file(path: str);

with entry {
    l = opened();
    step = sys.argv[3];
    if step == "sequence" {
        sequence(l);
    } elif step == "many" {
        many(l, int(sys.argv[4]), int(sys.argv[5]), sys.argv[6]);
    } elif step == "outage" {
        outage(l);
    }
}
