# Personal changes

The `personal` branch combines the [tree tools](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2/pull/3032) with the personal features below. The fork's `master` tracks the community release.

## Personal additions

### Background calculations

**Show Node Power**, **Power Report**, **Show Best**, **Offense** and **Defense** share a pool of background workers. Small reports can finish on the main thread. **Pathing** uses the tree connections directly.

On 64-bit Windows, PoB checks available memory at startup. Below 8 GiB it runs on the main thread. From 8 to under 12 GiB it uses up to four helpers. At 12 GiB and above it uses one fewer helper than the number of physical cores available to PoB. Windows schedules the work.

By default, PoB preloads the helpers and keeps them available between searches. Enable **Options → Use less RAM** to start them on demand and release them when all calculations finish or are cancelled.

### Optimize: Pathing, Offense and Defense

**Pathing** looks for a shorter route and may refund attribute points.

**Offense** and **Defense** redistribute points already spent on that role. Both keep the point count, every attribute travel node and its chosen attribute. They leave the other role, weapon-set branches, ascendancies, sockets and special allocations in place. A passive that improves both scores follows the majority of its directly linked, allocated small passives with a clear role. Ties default to Offense. Small passives that only connect a branch can move with it.

The search uses Show Best to compare combinations and PoB to recalculate each candidate. It can miss improvements. Green shows additions and red shows refunds. Hover **Apply** to check the trade-offs, including any loss on mixed passives. Click to apply, press **Esc** to discard or **Ctrl+Z** to undo the swap.

### Defence score

**Defense** maximises the blue part of **Offence/Defence**. **Offense** maximises Combined DPS. **Show Best** with **Offence/Defence** still ranks Combined DPS first and uses defence to break ties. At equal defensive scores the searches prefer reinforcing existing layers.

The heatmap and both searches retain PoB's weights for Life, Energy Shield, Armour, Evasion and regeneration. They also credit the fraction of previously incoming damage prevented by capped resistances and effective block, including block effect. Resistances and recoup use the same 40% physical, 40% elemental and 20% chaos mix. Each additional 1%/s of usable recoup adds one displayed score point. Life recoup requires Life recovery, ES recoup requires an ES pool and Mana recoup requires damage taken from Mana before Life.

The displayed defence gain is the change in PoB's score multiplied by 100. Use it to compare allocations. The tooltip shows the actual changes to the character's stats.

### Required and excluded passives

While **Show Best**, **Pathing**, **Offense** or **Defense** is running or showing a preview, click a passive to change the search. Node clicks only edit the preview, even with attribute keys held down. Press **Esc** to return to manual allocation, including weapon-set shortcuts.

- **Left-click** to require a passive (green tick). On an allocated passive this protects it from refunds.
- **Right-click** to exclude an unallocated passive (red X), including as a travel point.
- Click again with the same button to clear a mark. Using the opposite button replaces it.

The search fits as many required nodes as possible within its point budget and normal rules, then optimises its usual objective. The preview reports how many required nodes it couldn't include. A requirement can cost DPS or defence, or lead to a Pathing swap that saves no points. Check the preview before applying.

Marks carry over when switching searches, filters or ranges. Applying the preview, closing it with **Esc** or switching trees clears them. Marks are never saved with the build. **Shift + right-click** still edits a build note.

### Allocate Best to a weapon set

The Show Best bar shows how many points the green passives cost and the total change from allocating them with normal points. **Offence/Defence** shows the Combined DPS gain, or the defence score change if DPS stays the same. Press **Esc** to close the preview and keep the heatmap.

Hover **Allocate Best**, **As Set 1** or **As Set 2** to preview the total changes and the average per point for all green nodes, including travel. The selected stat comes first when it changes. **Offence/Defence** uses **Combined DPS**. Each set button compares the same weapon set before and after the allocation.

After **Show Best** finishes, **As Set 1** and **As Set 2** allocate the same green nodes, including travel nodes, as points for that weapon set. **Allocate Best** still spends normal points. Each action can be undone with **Ctrl+Z**. If the preview includes a keystone or jewel socket, right-click it to exclude it before using a set button.

### Life, Mana and ES Recoup

The sidebar shows nonzero **Phys**, **Elem** and **Chaos** rates under each resource's regeneration. Each rate is a percentage of the damage taken from one hit recovered per second. Hover for the sources, recovery modifiers and duration. If Fire, Cold and Lightning differ, the Elem row shows a range and the hover gives each rate. Passive and item comparisons show the changes in %/s.

For example, 49% general recoup plus 20% physical recoup gives 69% over 8 seconds, or **8.63%/s** for a physical hit. With 25% increased speed of Recoup Effects, the same 69% takes 6.4 seconds, or **10.78%/s**. Sacrosanctum copies Life Recoup to Energy Shield before applying each resource's own recovery modifiers.

**Show Node Power**, **Power Report** and **Show Best** offer one filter per resource. Each uses the unrounded rate for a hit that's 40% physical, 40% elemental and 20% chaos. The elemental portion is split equally between Fire, Cold and Lightning.

### Increased Skill Effect Duration

Select **Increased Skill Effect Duration** under **Show Node Power**. The selected control and Power Report use **Inc. Duration %**. The value is the sum of increases and reductions to skill effect duration for the selected skill, in percentage points. For example, taking an 8% increase and a 4% reduction adds 4 percentage points. The stat works with **Per Point**, **Show Power Report** and **Show Best**.

### Skill Duration

For skills with a duration, the sidebar shows **Skill Duration** in seconds above the attack or cast rate. It uses the same primary duration as **Calcs**. Comparison tooltips show changes in seconds and percent, including the per-point change for a path.

### Eye of Winter

**Configuration → Eye of Winter → Shard hit** defaults to **First hit**. Each cast deals 400% more damage on the first hit against each enemy. Select **Subsequent hit** for later hits on that enemy from the same cast. The elemental ground and orb options apply to both.

PoB calculates damage for one shard. The **Projectile Count** in **Calcs** is the number of shards fired per second. How many hit one enemy depends on positioning. With **Advanced Thaumaturgy**, **Calcs** also shows the return chance from gem quality.

### Blessing of the Moon

Set **Calcs → View Skill Details → Enemies Frozen (8s)** to the number of different enemies you froze in the last eight seconds. This shares a value with **Configuration → When In Combat** and works before you allocate the passive. In combat, each enemy adds 8% increased Skill Effect Duration, up to 40% at five enemies. Leave it blank for zero.

## Inherited tree tools

| Tool | What it does |
| --- | --- |
| Per Point | Colours passives by the average gain along the path needed to reach them. |
| Show Best / Allocate Best | Suggests a connected group of passives in green and lets you allocate it in one step. |
| Pathing / Apply | Previews shorter routes in green and refunds in red. Keeps major passives and minor bonuses. Refunding travel nodes can cost attributes. |

## Bug fixes

- **Damage conversion** now applies global conversion and gain to damage gained by the skill ([#2696](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2/pull/2696)). For example, Call of the Brotherhood converts the lightning damage Eye of Winter gains from shocked ground to cold.
- **Undoing weapon-set allocations** now clears the refunded passives' old set assignments. Previously, switching to the other set could make those passives show no benefit in tooltips, the heatmap and Show Best.

## Updating on Windows

Close PoB2 and run [Update-PoB2.ps1](Update-PoB2.ps1) from this branch. It defaults to `personal` and the folder `%APPDATA%\Path of Building Community (PoE2) - My Fork`.
