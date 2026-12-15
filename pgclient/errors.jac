"""What the client raises: a server that refuses, a connection that is lost, and an SQL error."""

obj Refused(Exception) {
    has why: str;

    def __str__ -> str;
}

obj Lost(Exception) {
    has why: str,
        code: str = "";

    def __str__ -> str;
}

obj SqlError(Exception) {
    has code: str,
        said: str;

    def __str__ -> str;
}
