"""A small app the app suite builds on pgstore: items added, changed and removed, and counted."""

import from stdjac { commit, remove, sweep }

node Item {
    has name: str;
}

node Counter {
    has n: int = 0;
}

def:pub add(name: str) -> int;
def:pub names -> list[str];
def:pub hit -> int;
def:pub hits -> list[int];
def:pub tie(a: str, b: str) -> list[str];
def:pub ties(name: str) -> list[str];
def:pub drop(name: str) -> list[str];
def:pub twice(name: str) -> list[str];
def:pub swept -> int;
def:prot mine -> int;
