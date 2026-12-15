"""A TLS relay in the middle with a certificate of its own, to test that checked TLS and channel binding refuse it."""

import socket;
import ssl;
import struct;
import threading;
import time;

obj Middle {
    has port: int,
        server_port: int,
        cert: str,
        key: str,
        strip: bool = False,
        listener: any postinit,
        log: list[str] postinit;

    def postinit;

    def start;

    def stop;

    def need(s: any, n: int) -> bytes;

    def serve;

    def relay(client: any, server: any);
}
