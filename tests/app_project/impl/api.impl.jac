impl add(name: str) -> int {
    if name not in names() {
        root.shared ++> Item(name=name);
    }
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

impl tie(a: str, b: str) -> list[str] {
    items = {i.name: i for i in [root.shared --> [?:Item]]};
    items[a] ++> items[b];
    return ties(a);
}

impl ties(name: str) -> list[str] {
    items = {i.name: i for i in [root.shared --> [?:Item]]};
    return [i.name for i in [items[name] --> [?:Item]]];
}

impl drop(name: str) -> list[str] {
    for i in [root.shared --> [?:Item]] {
        if i.name == name {
            remove(i);
        }
    }
    return names();
}

impl twice(name: str) -> list[str] {
    root.shared ++> Item(name=name + " 1");
    commit();
    root.shared ++> Item(name=name + " 2");
    return names();
}

impl swept -> int {
    return sweep();
}

impl mine -> int {
    return len([root --> [?:Item]]);
}
