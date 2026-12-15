"""Takes out each safeguard in a copy of the repository, to see that the test named for it fails."""

import os;
import shutil;

obj Edit {
    has path: str,
        old: str,
        new: str,
        times: int = 1;
}

obj Break {
    has name: str,
        suite: str,
        part: str,
        want: str,
        edits: list[Edit];
}

glob CONNECTION: str = "pgclient/impl/connection.impl.jac",
     LOGIN: str = "pgclient/impl/login.impl.jac",
     WIRE: str = "pgclient/impl/wire.impl.jac",
     STORE: str = "impl/store.impl.jac",
     HELLO: str = "    self.allow(until);\n    self.sock.sendall(ssl_request());",
     AFTER: str = "                self.stopped = True;\n            }\n        }\n    }\n",
     NOW: str = "current_setting('pgstore.mark')::bigint";

def safeguards -> list[Break];

def broken_copy(w: Work, b: Break, place: str) -> str;

def break_tests(w: Work, checks: Checks, port: int);
