impl add_note(text: str) -> int {
    root ++> Note(text=text);
    return len([root --> [?:Note]]);
}

impl my_notes -> list[str] {
    return sorted([n.text for n in [root --> [?:Note]]]);
}

impl keep_file(text: str) -> str {
    f = File(text.encode("utf-8"), "text/plain");
    return f.url();
}

impl ticks -> int {
    found = [root.shared --> [?:Tick]];
    return found[0].n if len(found) > 0 else 0;
}

impl ping -> str {
    return "pong";
}

impl tick {
    found = [root.shared --> [?:Tick]];
    if len(found) == 0 {
        root.shared ++> Tick(n=1);
    } else {
        found[0].n += 1;
    }
    print("TICK " + str(os.getpid()) + " " + str(time.time()));
    sys.stdout.flush();
}
