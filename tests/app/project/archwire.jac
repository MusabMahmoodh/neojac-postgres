graph layers {
    layer api { api; }
}

graph spaces {
    space web: native { api; }

    app web {
        run web;
    }
}
