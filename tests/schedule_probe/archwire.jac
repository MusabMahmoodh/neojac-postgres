graph layers {
    layer probe { main; }
}

graph spaces {
    space nat: native { entry main; }
    space py: cpython { entry main; }

    app schedulenative { run nat; }

    app schedulepython { run py; }
}
