"""A probe the schedule suite builds: each step it is given runs pgschedule's scheduler."""

import os;
import sys;
import threading;
import time;
import from common.contract { Host, Secret }
import from schedule.contract { Scheduled }
import from pgschedulelib.schedule { PgSchedule }

obj Here(Host) {
    def data_dir -> str;
    def upgraded(what: str);
    def secret(s: Secret) -> str;
}

def said(word: str);
def beat;
def slow;
def in_thread(f: Callable[[], None]);

with entry {
    s = PgSchedule(
        schema=sys.argv[1],
        tls="off",
        hold_seconds=3,
        connect_seconds=1.0,
        call_seconds=2.0,
        silence_seconds=2.0,
    );
    s.open(Here());
    work = [Scheduled(name="probe.beat", every=2.0, run=beat)]
        if sys.argv[2] == "beat"
        else [Scheduled(name="probe.slow", every=1.0, run=slow)];
    s.start(work, in_thread);
    time.sleep(float(sys.argv[3]));
}
