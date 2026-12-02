graph layers {
    layer probe { main; }
}

graph spaces {
    space nat: native { entry main; }
    space py: cpython { entry main; }

    app filesnative { run nat; }

    app filespython { run py; }
}
