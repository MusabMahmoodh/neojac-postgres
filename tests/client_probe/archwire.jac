graph layers {
    main;
}

graph spaces {
    space nat: native { entry main; }
    space py: cpython { entry main; }

    app clientnative { run nat; }

    app clientpython { run py; }
}
