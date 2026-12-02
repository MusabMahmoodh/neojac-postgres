test "a pod that did not get the turn looks again when the next is due, or when the holder's hold "
    "runs out" {
    assert abs(wait_of(["100.0", "100.0", "false", "30.0", "110.0"], 60.0) - 50.0) < 0.001;
    assert abs(wait_of(["100.0", "150.0", "true", "30.0", "170.0"], 60.0) - 10.0) < 0.001;
    assert abs(wait_of(["100.0", "100.0", "true", "30.0", "140.0"], 60.0) - 20.0) < 0.001;
    assert wait_of(["100.0", "100.0", "false", "30.0", "200.0"], 60.0) == 0.05;
}
