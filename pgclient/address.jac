"""A database's address: what a postgresql:// URL names, and how TLS and channel binding are asked for."""

import from urllib.parse { unquote_to_bytes }

glob HEX: str = "0123456789abcdefABCDEF",
     HOST_CHARS: str = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_",
     KNOWN: list[str] = [
         "application_name",
         "channel_binding",
         "client_encoding",
         "connect_timeout",
         "dbname",
         "gssencmode",
         "host",
         "options",
         "password",
         "pgbouncer",
         "port",
         "sslcert",
         "sslkey",
         "sslnegotiation",
         "sslrootcert",
         "target_session_attrs",
         "user",
     ];

obj Address {
    has host: str,
        port: int,
        user: str,
        password: str,
        database: str,
        encrypted: bool,
        binding: str = "prefer",
        pooled: bool = False;

    def __str__ -> str;
    def __repr__ -> str;
}

def plain(part: str, what: str) -> str;
def host_port(text: str) -> tuple[str, int];
def asked(query: str) -> dict[str, str];
def ssl_wanted(mode: str, tls: str) -> bool;
def binding_wanted(mode: str, encrypted: bool) -> str;
def parse_address(url: str, tls: str) -> Address;
