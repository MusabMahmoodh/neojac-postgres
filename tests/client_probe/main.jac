"""A probe the client suite builds: each step it is given is one thing done with a connection."""

import os;
import sys;
import time;
import from pgclient.address { parse_address }
import from pgclient.connection { Connection }
import from pgclient.errors { Lost, Refused, SqlError }
import from pgclient.wire { Statement, bigints, text, texts }

def soon -> float;
def one(c: Connection, s: Statement) -> str;
def values(c: Connection);
def large(c: Connection);
def errors(c: Connection);
def saved(c: Connection);

with entry {
    began = time.monotonic();
    try {
        c = Connection(
            address=parse_address(os.environ["PROBE_URL"], os.environ.get("PROBE_TLS", "verify")),
            ca_file=os.environ.get("PROBE_CA", ""),
            silence=2.0,
        );
        c.open(time.monotonic() + 4.0);
        print("open");
        step = sys.argv[1];
        if step == "values" {
            values(c);
        } elif step == "large" {
            large(c);
        } elif step == "errors" {
            errors(c);
        } elif step == "commit" {
            saved(c);
        } elif step == "two" {
            for _ in range(2) {
                c.run([Statement(sql="select")], soon());
                print("answered");
            }
        } elif step == "batch" {
            got = c.run(
                [
                    Statement(sql="begin"),
                    Statement(sql="select 1"),
                    Statement(sql="select 2"),
                    Statement(sql="commit"),
                    Statement(sql="select 3"),
                ],
                soon(),
            );
            print("batch", " ".join([r.tag for r in got]));
        } elif step == "sleep" {
            one(c, Statement(sql="select pg_sleep(20)"));
        }
        c.close();
    } except Refused as e {
        print("refused:", e);
    } except Lost as e {
        print("lost:", e);
    } except SqlError as e {
        print("sql error:", e);
    }
    print("in time" if time.monotonic() - began < 7.0 else "TOO LATE");
}
