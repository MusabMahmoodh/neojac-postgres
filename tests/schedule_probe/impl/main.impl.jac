impl Here.data_dir -> str {
    return ".";
}

impl Here.upgraded(what: str) {}

impl Here.secret(s: Secret) -> str {
    return os.environ.get(s.variable, "");
}

impl said(word: str) {
    print(word + " " + str(os.getpid()) + " " + str(time.time()));
    sys.stdout.flush();
}

impl beat {
    said("BEAT");
}

impl slow {
    said("SLOW start");
    time.sleep(5.0);
    said("SLOW end");
}

impl in_thread(f: Callable[[], None]) {
    threading.Thread(target=f, daemon=True).start();
}
