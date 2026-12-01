import base64;
import hashlib;
import hmac;

glob MECHANISM: str = "SCRAM-SHA-256",
     FEWEST_ROUNDS: int = 4096,
     MOST_ROUNDS: int = 100000;

obj Scram {
    has password: str,
        nonce: str,
        user: str = "",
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
def decoded(s: str) -> bytes;
