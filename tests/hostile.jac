"""A server that speaks Postgres's protocol wrongly on purpose, to test how the client refuses it."""

import base64;
import hashlib;
import hmac;
import secrets;
import socket;
import struct;
import threading;
import time;

glob SETTING: bytes = b"client_encoding\x00UTF8\x00",
     COMPLETE: bytes = b"C\x00\x00\x00\x0dSELECT 0\x00Z\x00\x00\x00\x05I";

obj Hostile {
    has port: int,
        mode: str,
        password: str,
        listener: any postinit;

    def postinit;

    def start;

    def stop;

    def serve;

    def need(c: any, n: int) -> bytes;

    def said(c: any) -> bytes;

    def auth(c: any, code: int, body: bytes = b"");

    def ready(c: any);

    def error(c: any, body: bytes);

    def done(c: any, rows: bytes = b"");

    def answer(c: any);

    def statement(c: any);

    def scram(c: any);
}
