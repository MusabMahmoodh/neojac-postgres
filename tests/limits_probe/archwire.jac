graph layers {
    layer probe { main; }
}

graph spaces {
    space nat: native { entry main; }
    space py: cpython { entry main; }

    app limitsnative { run nat; }

    app limitspython { run py; }
}
