graph layers {
    layer api { api; }
}

graph spaces {
    space nat: native { api; }
    space py: cpython { api; }

    app appnative {
        run nat;
    }

    app apppython {
        run py;
    }
}
