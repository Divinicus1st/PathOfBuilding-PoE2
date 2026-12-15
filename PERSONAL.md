# Personal changes

The `personal` branch builds on `optimize-tree`. The fork's `master` tracks the community release. Check it against the upstream `master` when an update is requested.

## Personal additions

### Show Best exclusions

With **Show Node Power** and **Show Best** active, right-click an unallocated passive to exclude it and restart the search. A red **X** appears over the passive, leaving its power colour visible. Right-click it again to allow it. You can exclude several passives, including **Mind Over Matter** and **Chaos Inoculation**.

The search avoids excluded nodes even as travel points. It can reach a destination by another route if the budget allows. Exclusions stay active when you change the stat, range or **Per Point** setting. They clear when you end Show Best, apply a suggestion or switch trees. They are never saved in the build. **Shift + right-click** still edits a build note.

### Allocate Best to a weapon set

After **Show Best** finishes, **As Set 1** and **As Set 2** allocate the same green nodes, including travel nodes, as points for that weapon set. **Allocate Best** still spends normal points. Each action can be undone with **Ctrl+Z**. If the preview includes a keystone or jewel socket, right-click it to exclude it before using a set button.

### Increased Skill Effect Duration

Select **Increased Skill Effect Duration** under **Show Node Power**. The selected control and Power Report use **Inc. Duration %**. The value is the sum of increases and reductions to skill effect duration for the selected skill, in percentage points. For example, taking an 8% increase and a 4% reduction adds 4 percentage points. The stat works with **Per Point**, **Show Power Report** and **Show Best**.

### Skill Duration

For skills with a duration, the sidebar shows **Skill Duration** in seconds above the attack or cast rate. It uses the same primary duration as **Calcs**. Comparison tooltips show changes in seconds and percent, including the per-point change for a path.

### Blessing of the Moon

Set **Calcs → View Skill Details → Enemies Frozen (8s)** to the number of different enemies you froze in the last eight seconds. This shares a value with **Configuration → When In Combat** and works before you allocate the passive. In combat, each enemy adds 8% increased Skill Effect Duration, up to 40% at five enemies. Leave it blank for zero.

## Inherited tree tools

| Tool | What it does |
| --- | --- |
| Per Point | Colours passives by the average gain along the path needed to reach them. |
| Show Best / Allocate Best | Suggests a connected group of passives in green and lets you allocate it in one step. |
| Optimize tree / Apply | Previews shorter routes in green and refunds in red. Keeps major passives and minor bonuses. Refunding travel nodes can cost attributes. |

## Updating on Windows

Close PoB2 and run [Update-PoB2.ps1](Update-PoB2.ps1) from this branch. It defaults to `personal` and the folder `%APPDATA%\Path of Building Community (PoE2) - My Fork`.
