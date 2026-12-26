# Performance improvements

- Start Lua garbage collection earlier and adjust its pace as the Lua heap grows or shrinks.
- Stop redrawing idle Tree, Items, Skills, Configuration and Calcs tabs on Windows once pending work, including item and gem sorting, finishes.
- Reuse the drawing commands for groups, paths and nodes while jewel rings rotate or the search cursor blinks. Clear them on input or pending work.
- Skip animation for jewel radius rings outside the tree view.
- Refresh idle text fields only when the cursor blinks.
- Draw search highlights without creating temporary colour and position tables.
- Reuse base player and enemy modifiers during Show Node Power calculations.
- Reuse skill stats within a node power calculation while their inputs stay the same.
- Reuse skill modifier lists when a gem has a single stat set with unchanged inputs and no dynamic multipliers.
- Skip redundant skill setup for other weapon sets during Show Node Power. Keep mine effects that can affect the enemy.
