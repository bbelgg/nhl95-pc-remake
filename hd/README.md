# HD graphics: the art

What the HD graphics are made of, in a form that a checkout can use. [docs/HD.md](../docs/HD.md) explains the rest.

| Folder | What | Made with |
|---|---|---|
| `pack/live/` | The 3D players with all their poses | `tools/live/model.py`, from `players/poses.tar.xz` |
| `pack/art/`, `pack/materials/` | Ice, goals, crowd, jersey cloth, leather | An image generator; the lines of the rink are drawn by code |
| `pack/official.webp`, `pack/stage5/` | The referee and the few painted men still seen | Rendered from our own Blender model |
| `pack/baked/*.json`, `pack/shortstick/`, `pack/bowl/` | Measures: where feet, sticks and seats are; the glass | Our own tools, the near glass `tools/rink-glass.gd` |
| `pack/baked/shared-0.webp` | Rings, star, puck and nets. The other places on the sheet are empty | Drawn by code |
| `pack/src/inventory.json` | Which picture belongs to which movement, with the original game's own order and times of them | Read from the original game |
| `players/poses.tar.xz` | Every pose, as Blender gave them | `tools/live/poses.py` |
| `players/source/` | The scripts and measures that `tools/live/poses.py` runs in Blender | Our own |

`tools/web/pack-hd.py` puts the finished graphics in `build/hd-web/pack`. It adds enlarged pictures of the original
game, made from your own game files (`tools/web/hd-originals.gd`): the men with the Cup, broken glass, arrows and a few
others. They are never in this folder; `tools/check.sh` looks. Team logos and players' faces are not here either.
