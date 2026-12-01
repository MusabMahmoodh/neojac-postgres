import os;
import sys;
import time;
import from pgclient.client.address { parse_address }
import from pgclient.client.connection { Connection }
import from pgclient.client.errors { Lost, Refused, SqlError }
import from pgclient.client.wire { Statement, bigints, text, texts }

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
