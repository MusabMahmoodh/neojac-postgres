"""Signing in with SCRAM-SHA-256, and the certificate hash that channel binding needs."""

import base64;
import hashlib;
import hmac;

glob MECHANISM: str = "SCRAM-SHA-256",
     PLUS: str = "SCRAM-SHA-256-PLUS",
     FEWEST_ROUNDS: int = 4096,
     MOST_ROUNDS: int = 100000;

obj Scram {
    has password: str,
        nonce: str,
        user: str = "",
        header: str = "n,,",
        binding: bytes = b"",
        signature: bytes postinit,
        checked: bool postinit;

    def postinit;
    def __repr__ -> str;
    def bare -> str;
    def first -> bytes;
    def answer(said: bytes) -> bytes;
    def check(said: bytes);
}

def ascii_text(said: bytes) -> str;
def der_length(der: bytes, at: int) -> tuple[int, int];
def end_point_hash(der: bytes) -> bytes | None;
def decoded(s: str) -> bytes;
