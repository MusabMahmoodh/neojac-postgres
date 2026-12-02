impl Middle.postinit {
    self.listener = None;
    self.log = [];
}

impl Middle.start {
    self.listener = socket.create_server(("127.0.0.1", self.port));
    threading.Thread(target=self.serve, daemon=True).start();
}

impl Middle.stop {
    try {
        self.listener.shutdown(socket.SHUT_RDWR);
    } except OSError {}
    self.listener.close();
}

impl Middle.need(s: any, n: int) -> bytes {
    data = b"";
    while len(data) < n {
        more: bytes = s.recv(n - len(data));
        if len(more) == 0 {
            raise ConnectionResetError("closed");
        }
        data += more;
    }
    return data;
}

impl Middle.serve {
    try {
        (raw, _where) = self.listener.accept();
        self.need(raw, 8);
        raw.sendall(b"S");
        mine = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER);
        mine.load_cert_chain(self.cert, self.key);
        client = mine.wrap_socket(raw, server_side=True);
        up = socket.create_connection(("127.0.0.1", self.server_port));
        up.sendall(struct.pack("!II", 8, 80877103));
        if self.need(up, 1) != b"S" {
            self.log.append("the server has no TLS");
            return;
        }
        theirs = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT);
        theirs.check_hostname = False;
        theirs.verify_mode = ssl.CERT_NONE;
        server = theirs.wrap_socket(up);
        self.log.append("in the middle");
        self.relay(client, server);
    } except OSError {}
}

impl Middle.relay(client: any, server: any) {
    until = time.monotonic() + 8.0;
    client.settimeout(0.05);
    server.settimeout(0.05);
    while time.monotonic() < until {
        for (src, dst, up) in [(client, server, True), (server, client, False)] {
            data = b"";
            try {
                data = src.recv(65536);
                if len(data) == 0 {
                    return;
                }
            } except TimeoutError {
                continue;
            } except ssl.SSLWantReadError {
                continue;
            }
            if not up and self.strip and b"SCRAM-SHA-256-PLUS\x00" in data {
                at = data.find(b"R");
                old: int = struct.unpack("!I", data[at + 1:at + 5])[0];
                data = data.replace(b"SCRAM-SHA-256-PLUS\x00", b"", 1);
                data = data[:at + 1] + struct.pack("!I", old - 19) + data[at + 5:];
                self.log.append("stripped");
            }
            dst.sendall(data);
        }
    }
}
