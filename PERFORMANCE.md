# Performance improvements

- Start Lua garbage collection earlier to lower peak RAM use.
- Stop redrawing a static passive tree on Windows as soon as pending updates finish.
- Skip animation for jewel radius rings outside the tree view.
- Refresh the idle tree search box only when its cursor blinks.
- Draw search highlights without creating temporary colour and position tables.
- Reuse base player and enemy modifiers during Show Node Power calculations.
- Reuse skill stats within a node power calculation while their inputs stay the same.
