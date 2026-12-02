impl Proxy.postinit {
    self.listener = None;
    self.turn = threading.Lock();
    self.broken_at = -1.0;
    self.held = [];
    self.log = [];
}

impl Proxy.start {
    self.listener = socket.create_server(("127.0.0.1", self.port));
    threading.Thread(target=self.accept, daemon=True).start();
}

impl Proxy.stop {
    self.end(self.listener);
    self.listener.close();
    for s in self.held {
        self.end(s);
        s.close();
    }
}

impl Proxy.accept {
    try {
        while True {
            (c, _where) = self.listener.accept();
            if self.broken_at >= 0.0 and time.monotonic() - self.broken_at < self.dark {
                c.close();
                continue;
            }
            threading.Thread(target=self.serve, args=(c,), daemon=True).start();
        }
    } except OSError {}
}

impl Proxy.end(s: any) {
    try {
        s.shutdown(socket.SHUT_RDWR);
    } except OSError {}
}

impl Proxy.deliver(due: queue.Queue[tuple[float, bytes]], client: any) {
    try {
        while True {
            (at, data) = due.get();
            if len(data) == 0 {
                break;
            }
            time.sleep(max(0.0, at - time.monotonic()));
            client.sendall(data);
        }
    } except OSError {}
    self.end(client);
}

impl Proxy.back(server: any, client: any, cut: threading.Event) {
    due: queue.Queue[tuple[float, bytes]] = queue.Queue();
    if self.delay > 0.0 {
        threading.Thread(target=self.deliver, args=(due, client), daemon=True).start();
    }
    try {
        while True {
            data: bytes = server.recv(65536);
            if self.mode == "pooler" {
                ready_at = data.rfind(b"Z\x00\x00\x00\x05");
                if ready_at >= 0 and ready_at + 5 < len(data) {
                    self.ready = True;
                    self.idle = data[ready_at + 5:ready_at + 6] == b"I";
                }
            }
            if len(data) > 0 and cut.is_set() {
                self.log.append("dropped" if b"COMMIT\x00" in data else "dropped another answer");
            }
            if len(data) == 0 or cut.is_set() {
                break;
            }
            while self.stalled {
                time.sleep(0.05);
            }
            if self.delay > 0.0 {
                due.put((time.monotonic() + self.delay, data));
            } else {
                client.sendall(data);
            }
        }
    } except OSError {}
    if self.delay > 0.0 {
        due.put((0.0, b""));
    } else {
        self.end(client);
    }
}

impl Proxy.first_save(data: bytes) -> int {
    mark = b"set mark = mark + 1" if self.mode in ["begun", "hold"] else b"\x00commit\x00";
    at = data.find(mark);
    with self.turn {
        if at >= 0
            and (self.mode in ["begun", "hold"] or at == 5)
            and self.armed
            and self.broken_at < 0.0
        {
            self.broken_at = time.monotonic();
            return at;
        }
    }
    return -1;
}

impl Proxy.serve(client: any) {
    server = socket.create_connection(("127.0.0.1", self.server_port));
    for s in [client, server] {
        s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1);
    }
    cut = threading.Event();
    threading.Thread(target=self.back, args=(server, client, cut), daemon=True).start();
    last = time.monotonic();
    pending = b"";
    try {
        while True {
            data: bytes = client.recv(1048576);
            if len(data) == 0 {
                break;
            }
            if self.mode == "pooler" and self.ready {
                pending += data;
                sent = b"";
                idle = self.idle;
                dropping = False;
                while len(pending) >= 5 {
                    size = int.from_bytes(pending[1:5], "big");
                    if len(pending) < 1 + size {
                        break;
                    }
                    message = pending[:1 + size];
                    pending = pending[1 + size:];
                    if dropping {
                        self.log.append("dropped after a Sync");
                        continue;
                    }
                    sent += message;
                    if message[:1] == b"S" and idle {
                        self.log.append("pooled");
                        dropping = True;
                    }
                }
                if len(sent) > 0 {
                    server.sendall(sent);
                }
                continue;
            }
            if self.forget_after > 0.0 and time.monotonic() - last > self.forget_after {
                self.log.append("forgot");
                cut.set();
                self.held.append(client);
                self.held.append(server);
                return;
            }
            last = time.monotonic();
            while self.stalled {
                time.sleep(0.05);
            }
            if self.mode == "mute" and b"repeatable read" in data and "muted" not in self.log {
                self.log.append("muted");
                self.held.append(client);
                self.held.append(server);
                return;
            }
            at = self.first_save(data);
            if at < 0 {
                server.sendall(data);
                continue;
            }
            if self.mode == "late" {
                self.log.append("late");
                time.sleep(1.5);
                server.sendall(data);
                continue;
            }
            cut.set();
            if self.mode == "hold" {
                if data[-5:] != b"S\x00\x00\x00\x04" {
                    self.log.append("the batch did not end with a Sync");
                    break;
                }
                server.sendall(data[:-5]);
                self.held.append(server);
                self.log.append("held");
                self.end(client);
                return;
            }
            start = at - 5;
            if self.mode == "part" {
                server.sendall(data[:start + 7]);
            } elif self.mode == "reply" {
                server.sendall(data);
            } elif self.mode == "before" and start > 0 {
                server.sendall(data[:start]);
            }
            self.log.append("cut");
            time.sleep(0.4);
            break;
        }
    } except OSError {}
    self.end(client);
    self.end(server);
}
