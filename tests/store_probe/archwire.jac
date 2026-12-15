graph layers {
    main;
}

graph spaces {
    space nat: native { entry main; }
    space py: cpython { entry main; }

    app storenative { run nat; }

    app storepython { run py; }
}
