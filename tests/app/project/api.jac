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
