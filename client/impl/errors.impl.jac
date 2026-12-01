impl Refused.__str__ -> str {
    return self.why;
}

impl Lost.__str__ -> str {
    return f"{self.why} ({self.code})" if self.code != "" else self.why;
}

impl SqlError.__str__ -> str {
    return f"{self.said} ({self.code})";
}
