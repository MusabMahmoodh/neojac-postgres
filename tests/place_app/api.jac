"""A small app the place suite builds for the place, run as two instances."""

import os;
import sys;
import time;

node Note {
    has text: str;
}

node Tick {
    has n: int = 0;
}

def:prot add_note(text: str) -> int;
def:prot my_notes -> list[str];
def:prot keep_file(text: str) -> str;
def:pub ticks -> int;

@limit(uses=3, per=60.0)
def:pub ping -> str;

@schedule(interval=4.0)
def tick;
