"""The store suite's parts: the probe programs it builds and runs, and how it reads their answers."""

import os;

glob MAYBE: str = "the connection was lost during a save, which may or may not have been kept",
     STOPPED: str = "restart this instance: a save that it reported as failed was kept, or may "
         "have been, so the graph in its memory can't be trusted. The stored graph is whole",
     SAVED: str = "first: 1\nmark: 1\nsecond: 2\ndone\n",
     BOTH: str = "first,second|2|2";

obj StoreSuite {
    has w: Work,
        checks: Checks,
        port: int,
        front: int postinit,
        tag: str postinit,
        pg: Postgres postinit,
        programs: list[str] postinit;

    def postinit;

    def plain(port: int) -> dict[str, str];

    def kept(schema: str) -> str;

    def same_replies;

    def broken(what: str, mode: str, want: str, kept: str, dark: float = 0.0, pause: str = "0");
}
