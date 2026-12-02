test "a use under the limit waits for nothing, and one over it waits for the oldest to leave the "
    "window" {
    assert wait_of([10.0, 20.0, 30.0], 30.0, 60) == 0;
    assert wait_of([10.0, 20.0, 30.0], 35.0, 60) == 36;
    assert wait_of([], 5.0, 60) == 1;
}

test "Postgres's array of times is read back as written" {
    assert parsed_times("{}") == [];
    assert parsed_times("{1764652800.123456,1764652801.5}") == [1764652800.123456, 1764652801.5];
}
