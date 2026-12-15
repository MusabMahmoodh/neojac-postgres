"""A probe the store suite builds: each step it is given is one thing done to the store."""

import os;
import sys;
import time;
import from common.contract { DataError, Host, Secret }
import from pgstorelib.store { PgStore }
import from sqlitelib.store { SqliteStore }
import from store.contract { Changed, Row, Store, StoreConflict, Writing }

obj Here(Host) {
    def data_dir -> str;
    def upgraded(what: str);
    def secret(s: Secret) -> str;
}

def opened -> dyn Store;
def nd(id: str, version: int = 0, data: str = "{}", kind: str = "T") -> Row;
def ed(id: str, src: str, dst: str, version: int = 0, place: int = -1) -> Row;
def shown(r: Row) -> str;
def say(what: str, rows: list[Row], sort: bool = True);
def wrote(s: dyn Store, what: str, w: Writing);
def changes(s: dyn Store, what: str, mark: int);
def contract(s: dyn Store);
def quick -> dyn Store;
def attempt(what: str, work: Callable[[], int]);
def saves(s: dyn Store);
def add(s: dyn Store, name: str, count: int);
def bump(s: dyn Store, count: int);
def follow(s: dyn Store, count: int, seconds: float);
def swap(s: dyn Store, seconds: float);
def torn(s: dyn Store, kind: str, seconds: float);
def live(s: dyn Store, seconds: float);
def large(s: dyn Store, count: int);
def idle(schema: str, after: float);
def scale(schema: str);
def adds(schema: str, name: str, seconds: float);
def timed(what: str, count: int, work: Callable[[], any]);
def bench(s: dyn Store);

with entry {
    try {
        if len(sys.argv) > 3 and sys.argv[3] == "bench" {
            bench(opened());
        } elif sys.argv[1] == "saves" {
            saves(quick());
        } elif sys.argv[1] == "edges" {
            s = quick();
            attempt("edges", lambda -> int { return len(s.edges("none")); });
        } elif sys.argv[1] == "make" {
            quick();
        } elif sys.argv[1] == "idle" {
            idle(sys.argv[2], float(sys.argv[3]));
        } elif sys.argv[1] == "adds" {
            adds(sys.argv[2], sys.argv[3], float(sys.argv[4]));
        } elif sys.argv[1] == "scale" {
            scale(sys.argv[2]);
        } elif sys.argv[1] == "ahead" {
            s = quick();
            s.write(Writing(rows=[nd("a")]));
            print("ahead", s.since(s.mark() + 1) is None, s.since(s.mark()) is None);
        } elif sys.argv[1] == "add" {
            add(quick(), sys.argv[3], int(sys.argv[4]));
        } elif sys.argv[1] == "bump" {
            bump(quick(), int(sys.argv[3]));
        } elif sys.argv[1] == "follow" {
            follow(quick(), int(sys.argv[3]), float(sys.argv[4]));
        } elif sys.argv[1] == "swap" {
            swap(quick(), float(sys.argv[3]));
        } elif sys.argv[1] == "torn" {
            torn(quick(), sys.argv[3], float(sys.argv[4]));
        } elif sys.argv[1] == "live" {
            live(quick(), float(sys.argv[3]));
        } elif sys.argv[1] == "large" {
            large(quick(), int(sys.argv[3]));
        } else {
            contract(opened());
        }
        if sys.argv[1] not in ["add", "adds", "bump", "follow", "swap", "torn"] {
            print("done");
        }
    } except DataError as e {
        print("DataError:", e);
    }
}
