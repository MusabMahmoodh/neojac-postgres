node Item {
    has name: str;
}

node Counter {
    has n: int = 0;
}

def:pub add(name: str) -> int {
    root.shared ++> Item(name=name);
    return len([root.shared --> [?:Item]]);
}

def:pub names -> list[str] {
    return [i.name for i in [root.shared --> [?:Item]]];
}

def:pub hit -> int {
    found = [root.shared --> [?:Counter]];
    if len(found) == 0 {
        root.shared ++> Counter(n=1);
        return 1;
    }
    found[0].n += 1;
    return found[0].n;
}

def:pub hits -> list[int] {
    return [c.n for c in [root.shared --> [?:Counter]]];
}
