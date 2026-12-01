impl add(name: str) -> int {
    root.shared ++> Item(name=name);
    return len([root.shared --> [?:Item]]);
}

impl names -> list[str] {
    return [i.name for i in [root.shared --> [?:Item]]];
}

impl hit -> int {
    found = [root.shared --> [?:Counter]];
    if len(found) == 0 {
        root.shared ++> Counter(n=1);
        return 1;
    }
    found[0].n += 1;
    return found[0].n;
}

impl hits -> list[int] {
    return [c.n for c in [root.shared --> [?:Counter]]];
}
