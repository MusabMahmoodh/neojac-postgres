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

with entry {
    try {
        if sys.argv[1] == "saves" {
            saves(quick());
        } elif sys.argv[1] == "make" {
            quick();
        } else {
            contract(opened());
        }
        print("done");
    } except DataError as e {
        print("DataError:", e);
    }
}
