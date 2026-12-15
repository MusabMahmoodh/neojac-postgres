"""A probe the files suite builds: each step it is given writes, reads or drops files with pgfiles."""

import hashlib;
import os;
import sys;
import from common.contract { Host, Secret }
import from files.contract { Files, Kept }
import from localfileslib.files { LocalFiles }
import from pgfileslib.files { PgFiles }

obj Here(Host) {
    def data_dir -> str;
    def upgraded(what: str);
    def secret(s: Secret) -> str;
}

glob step: list[int] = [0];

def opened -> dyn Files;
def made(n: int, seed: str) -> bytes;
def size_of(n: int) -> str;
def kept_line(k: Kept | None) -> str;
def tried(what: str, work: Callable[[], str]);
def sequence(f: dyn Files);
def split(f: dyn Files, part: str);

with entry {
    f = opened();
    step[0] = f.piece();
    if sys.argv[3] == "sequence" {
        sequence(f);
    } else {
        split(f, sys.argv[3]);
    }
}
