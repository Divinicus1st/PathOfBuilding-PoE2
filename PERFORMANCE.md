# Performance improvements

- Start Lua garbage collection earlier and adjust its pace as the Lua heap grows or shrinks.
- Stop redrawing a static passive tree on Windows as soon as pending updates finish.
- Reuse the drawing commands for groups, paths and nodes while jewel rings rotate or the search cursor blinks. Clear them on input or pending work.
- Skip animation for jewel radius rings outside the tree view.
- Refresh the idle tree search box only when its cursor blinks.
- Draw search highlights without creating temporary colour and position tables.
- Reuse base player and enemy modifiers during Show Node Power calculations.
- Reuse skill stats within a node power calculation while their inputs stay the same.
- Reuse skill modifier lists when a gem has a single stat set with unchanged inputs and no dynamic multipliers.
- Skip redundant skill setup for other weapon sets during Show Node Power. Keep mine effects that can affect the enemy.
