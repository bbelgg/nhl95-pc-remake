# HD graphics

HD is part of the game: Options > Screen & sound > HD graphics turns it on or off, and it is on for a new player. The choice is each player's own and kept in `user://hd.cfg`. `-- --classic` starts without it, and G switches graphics during a match. The first switch from a cold classic start loads the pictures synchronously. Switching back retains them until match exit so further toggles are fast. Headless runs default to classic unless explicitly started with `-- --hd`.

## What is where

| Pictures | Source | In a build |
|---|---|---|
| Shared: rink, arena, the 3D players, the referee | [hd/](../hd/README.md) and a few enlarged from your own game files | the root of the HD folder |
| NHL 1994–95: faces, the goalies' masks, logos, and what teams wear on the chest in place of a logo | `private/faces`, `private/masks`, `private/logos` | `faces/`, `masks/`, `logos/` |
| A roster pack: its logos, faces and masks | the pack's own `logos/`, `faces/` and `masks/` | `packs/<id>/logos/`, `packs/<id>/faces/`, `packs/<id>/masks/` |

Each picture is in one place. A pack is whole by itself, and its kits and small logos are in its `pack.json` and `classic.json` ([PACKS.md](PACKS.md)). The HD folder holds pictures of the packs only because pictures stay out of the game's own file; `HdAssets.pictures()` looks in the pack's folder first.

`tools/web/pack-hd.py` writes the finished folder to `build/hd-web/pack`, which the editor reads; setup runs it. A large pack in `hd_pack/`, where there is one, comes first (see [the large pack](#the-large-pack)). The macOS app has the folder inside, in `Contents/Resources/hd_pack`. Another desktop export reads `hd_pack` beside the program. The original game data is still required. The finished folder and the builds hold pictures of the original game: they are private, like the game files.

There is one HD look, the illustrated one, which file and folder names call Stage 5. The older Stage 4B look is gone, but its bake is still an input: goalies, and about 8 % of what skaters show, use its cels with the new paint. A missing, damaged or mismatched pack leaves the classic graphics.

## In the browser

Nothing is asked and nothing has to be installed. The page opens first, and the pictures come while the menu is there, in this order (`HdDownload._wants`):

1. the logos of the roster packs that somebody has picked, also with HD off, since the menus show them,
2. the shared part, 5 MB,
3. the faces of NHL 1994–95, 2 MB,
4. the faces of the picked roster packs, some 3 MB for a pack that has them.

A pack counts as picked when a menu stays on one of its teams for a moment, so an opponent's choice in an online room brings it too. A pack that nobody picks is never downloaded. Turning HD off stops all but the logos.

- `tools/web/pack-hd.py`, run by `tools/build-web.sh` and `tools/build-macos.sh`, makes the folder. `tools/web/hd-originals.gd` makes the enlarged pictures of the original game. The live 3D players cover nearly every painted man, so `hd/pack` has the measures of all painted cels (poses, feet and shadows come from these) and the pixels of only those that are seen: the bench doors and some 37 pictures of the referee. Pictures are WebP, whose quality `LOSSY` sets (without `cwebp`, those made here stay PNG), and logos are at most 512 pixels.
- Such a folder has version 3 in its manifest (`HdAssets.slim`). Without the 3D players (`NHL_NO_LIVE=1`, `?nolive`) it is no use, and matches are classic; the large pack, version 2, shows the older pictures then. `tests/hd/slim.gd` plays with the folder and looks for a man who is seen and has no pixels. Run it after a change to what the live players cover.
- `NHL95_HD_FACES=0` leaves out all faces and masks made from photos, for a copy that goes anywhere else than the private site.
- It also cuts the files into parts of 2 MB named by their SHA-256, in `build/hd-web/site`. The site serves that as `hd/`, and `index.json` lists the files and the set that each belongs to: `core`, `nhl9495`, `<id>/logos` or `<id>/faces`. Masks belong to the set of the faces.
- `tools/web/hd.js` fetches the sets that the game wants, checks the parts and keeps them in the browser's cache storage. That is outside the saved games and the game's memory. Text and measures travel packed with gzip. A new version brings only the parts that changed. A connection that breaks is tried again by itself, later and later. With a full disk matches stay classic until the next visit.
- `view/hd/HdDownload.gd` copies the files into the engine's memory: what the menus show when it is here, the rest before a match. A match waits up to 6 seconds for what is still on its way, and then starts without it: in classic graphics without the shared part, else with letters for a missing logo and a painted face for a missing one.
- `tools/web/screen.js` and `view/TruePixels.gd` keep an HD match at 2560x1440 pixels or fewer, however fine the screen is, and the browser enlarges the picture. A 5K screen has four times as many: that took an M2 three times the graphics memory (2.7 GB instead of 0.9) and left little to spare for 60 pictures a second. When many pictures come late all the same, the match goes down in steps to a third of the pixels; if a step does not help, it goes back.

`node tests/web/hd.mjs` tests all of this in headless Chrome against `build/web`, and leaves pictures in `tmp/web/hd-test`.

The web engine is trimmed (`tools/web/engine_profile.py`). `Image.create` and SVG do not exist there, although they work on the desktop.

## Online

HD is each player's own choice. It reads the match and never writes to it, so one player can use HD and the other classic. After a correction ([online play](ONLINE.md), rollback) or a frame with no step or with several, the poses go on from the picture shown before. A browser waits at most 6 seconds for the files and then plays the match in classic. G does not open the pack during an online match, because that would stop this player for seconds.

- `"$(tools/find-godot.sh)" --headless --path . --script tests/hd/online.gd` plays HD over a simulated network and compares it with the same match in classic, and with HD without corrections. About 40 seconds.
- `node tests/web/online.mjs` plays HD against classic for a minute through the real lobby and match server on this computer, with 40 to 60 ms of delay each way. With `desktop` the HD player is the desktop game. Pictures and logs are in `tmp/web/online-test`.

## Teams, kits and logos

Every team of NHL 1994–95 and of the roster packs has a kit. `view/hd/wardrobe.gd` turns a team, its roster set and its jersey into a kit name.

- `view/hd/styles.gd` holds the 28 kits of 1994–95. Most returning clubs in NHL 2026–27 wear them too.
- The other 46 are in the packs (`kits` in `pack.json`, [PACKS.md](PACKS.md)), generated from the classic palettes: eight colors for each jersey, plus the goalie's pads. `view/hd/recipes.gd` reads them. `tests/hd/colors.gd` compares them with the palettes. The NHL pack also has today's kits for Anaheim, Dallas, Florida, Tampa Bay, Vancouver and Winnipeg in NHL 2026–27, whose classic graphics keep the 1994–95 look.

The 1994–95 teams have files too, `NHL95-BOS.png` and the like in `private/logos`. Where one is missing, the logo is the small one of the original game files, enlarged. Washington's then gets a white edge on the scoreboard, where its blue would disappear. All other teams, including every NHL 2026–27 club, use the files in `logos/` of their pack. They are not in this repository and not for distribution. See `private/logos/PLAN.md` for the format and the names.

- A file is named by set and code, such as `SM27-TAP.svg` or `.png`. `SM94-` teams without a file use the `SM27-` one.
- A `-dark` file, such as `SM27-TPS-dark.svg`, is used on the scoreboard and on dark jerseys. A `-light` file is used on the ice and on the other jerseys.
- An `NHL27-` file for a returning club, such as `NHL27-PIT.svg`, replaces its 1994–95 logo in NHL 2026–27 only.
- A team without a file has no logo. [GET-MORE.md](GET-MORE.md) tells how to find one.
- A `-chest` file, such as `NYR-chest-light.png` and `NYR-chest-dark.png`, is what a team wears on its chest in place of the logo: the Rangers have their name there. It goes by the name of the kit (`NYR`, `SM27-TAP`), is 256 by 192 pixels and keeps its margins. Ice and scoreboard show the logo.
- The team cards of the front menu and the seats of an online room show a player in the chosen jersey (`frontend/KitPreview.gd`): the live 3D skater with HD, who turns round when the jersey changes, and a classic picture without it.
- The team cards of the front menu show the same logos, with or without HD graphics. In the browser those of a roster pack come a moment after one of its teams is first shown.

## Pack format

The `.bin` files hold pairs of pages: colors in BC3 blocks, which stay compressed in graphics memory, and print maps in plain RGB, because the shader reads exact coordinates and part numbers from them. `view/hd/pages.gd` reads and writes them. Every cel starts on a 4×4 block, so its blocks can move between files unchanged.

The bake has a light and a dark set of cels. `tools/pack-players.gd` keeps the light one for both teams, and `tools/pack-stage5.gd` does the same for the poses. A dark cel keeps its own row, which points to the light pixels. A dark cel without a light twin loses its orange dye in `tools/hd_tiles.gd`. The manifests are version 2. The game ignores a version 1 pack and shows classic graphics, so rebuild both.

The bench art holds six seated players in white. `tools/pack-bench.gd` fills the other half of the sheet with their kit map: the part, the light on it and its height on the jersey. `view/hd/seats.gdshader` dyes both benches from it with the colors, shoulder line and stripes that `view/hd/kit.gd` gives the skaters. It shows only without the 3D model: with it, `view/hd/bench.gd` seats live men on both benches.

`view/hd/illustrated.gd` holds the look, and `view/hd/arrival.gd` lets players glide onto their faceoff spots. It runs after the adapter in `view/hd/stage.gd`, reads the displayed sprites, and puts everything back before the next update. Test it with `zsh tests/hd/stage5.command`.

## Live players

Skaters and goalies are drawn from a 3D model during the match. `view/hd/live.gd` takes the pose that `illustrated.gd` picked, blends from the previous ones, and then places the stick: the blade goes to the puck its man carries, and the arms follow the hands. The stick goes from the top hand to that place on the ice, so its drawn length changes a little with the depth. It reads the match and never writes to it. `view/hd/live.gdshader` shapes and paints the model; the stripes, crests and numbers come from `kit.gdshaderinc`, which `illustrated.gdshader` shares. All twelve players are drawn in one small 3D view and shown as sprites in their usual places. The picture has room for the men in view only (`pack()`).

Each man is a mix of up to six poses with their own shares, turned to one common heading and leaned by his change of speed. `TURNED` and `LIKE` in `live.gd` list the match frames that borrow another frame's pose. The referee is the 13th man: `judge()` maps his frames to a skater's and swings his arms. The row of numbers for each man in the `now` texture is written by `poses_row()` and read in `live.gdshader`.

`view/hd/habits.gd` holds what the men do besides playing: celebrations after a goal, the beaten side's gestures, waiting before a faceoff, one hand on the stick at full speed. `wanted()` chooses from the match's state and a hash of the man, the score and the clock, so nothing random is drawn from the match. `hands()` places stick and palms, `sway()` the trunk and head, and `extend()` adds four standing or kneeling bodies to the pose library. The men are ready again well before the puck drops. On the way over the boards at a line change (`HOP`, the four frames from `OVER`) the stick stays low in one hand and the other goes to the boards. In replays only the match's own animations show. At full speed a man without the puck skates with the stick in his top hand and swings the other arm with his strides (`ONEHAND`), also in turns. `in_play()` gives him both hands back when the puck or an opponent is close or a pass is on its way to him. Slow and well away from the puck he takes it easy for a while at a time, the stick low in one hand (`COAST`) or over his thighs in both (`ACROSS`, only from angles where his body does not hide it). With both hands on it the stick sways a little with each push (`reach()` in `live.gd`). How often he skates with one hand, how far he swings his arm and how far out he has the stick go by his position, his speed rating and his name (`habits_of()` in `live.gd`): defenders have both hands on it more and swing less. The match has the carrier's stride in frames 0-39 and everybody else's in 40-79; men who stand use both.

`view/hd/goalie.gd` has the goalies: 38 bodies, two to five looks for every save of the match, and what they do in between. The match's own animation says which kind of save it is and when; the puck's side and a hash choose the look, never the same twice running, and the hand or pad goes to the real puck. `kept` remembers the looks, so a replay shows the save that was. The glove is always on his left hand and the stick in his right. The glove and the blocker are strapped to his hands: the stick may go round or up in his fingers, they do not, and `steady()` lets neither turn on its forearm faster than a wrist. `forced`, `forced_look` and `forced_body` are for tests.

His catching glove is one closed dish with a cuff and the back of the hand (`catcher()` in `tools/live/model.py`), about as big as the rules allow: 45 cm from the heel to the T, 115 cm round, folded from the heel so that the pocket is deep. The palm, the laced web, the T and the seams are not in the model; `catcher()` in `live.gdshader` paints them by the place on the glove, in the colors of the pads. The end of the sleeve is drawn a little further from the camera, or it would show in the pocket.

The men are drawn bigger than the original pictures: skaters and the referee 1.134 times (`SKATER` in `live.gd`), goalies 1.22 (`KEEPER`). The model itself is slim (`tools/live/model.py`); `girth()` narrows a goalie a little more (`PADDED`; `SLENDER` is the skaters'), and `live.gdshader` makes the gloves and the head smaller. The rosters have no height, but a weight of 0 to 15: `heft()` makes a heavy man up to 6 % taller and 5 % thicker, and a light one as much smaller (`TALLER`, `BROADER`). A weight of 0 counts as missing. Everything about a man is worked out in his own coordinates, where he has the model's size; `own()` brings a place on the rink there and `shown()` takes one back, so the blade meets the puck at any size. The match knows nothing of it. The men in the penalty boxes follow the same sizes (`heft_of()` in `box.gd`), and so do those on the benches. A goalie of 1.25 at full width touched some of the pucks that went in. At 1.22 and narrower he covers no more of them than he did at 1.20.

Skating backwards has its own bodies in `habits.gd` (`BACK`, `BACK_L`, `BACK_R`); `backwards()` in `live.gd` picks one from the match's own frame, so each leg pushes when the original's does. `view/hd/box.gd` seats the men in the penalty boxes with the same model. It paints them only when somebody comes, leaves or changes. `view/hd/bench.gd` does the same for both benches: men of the roster who are not on the ice, each with his own number, sit, lean out or cheer as the match's crowd says (`HdArena._bench`), go from one to the next in `TAKES` steps, and glance at the puck every `LOOKS` steps. All 16 share one picture, painted only while somebody moves and only for the seats in view; `stands.gd` draws it below the glass.

`swing()` draws a shot from the side the puck lies on. The match decides between forehand and backhand by the angle between the man's heading and the net alone, and that still sets the power and the aim (`Man.ruled`); the drawn side is `Man.from_left`.

`view/TruePixels.gd` keeps a match at the pixels the screen has. On a Mac with a Retina screen Godot otherwise draws twice as many each way on a plain second screen too.

`view/hd/draw.gd` is the faceoff, and most of it is the sticks. The centers stand exactly where the match has them, one behind the other, and nothing slides them aside: each has his blade out on the side he shoots from (`open` in `hold()`), so that both show beside the near man. The match's own frames choose the stroke (`STROKES`): the blade hovers and taps, goes down on the ice with small jabs, winds back, and at the drop the one whose way the puck goes hooks it and pulls it back over `SWEEP` steps, while the other stick is knocked aside. The bodies only follow, with shoulders that never turn more than `BENDS` against the hips. The live referee holds the puck, bends over the dot, and lets it fall when the match starts his drop animation (`OPENS`, `FALLS`). The others bend their knees after `BRACES` steps. The drop comes 180 to 299 steps after they line up; everything before it goes by the time since then, never by the countdown, so nobody can read the drop earlier than from the match's own referee.

`view/hd/goal.gd` is the goal moment. It starts when the puck rests in the net and the match has lit the goal lamp: the puck lies on the same spot when a goal does not count (after the whistle, an offside). It has the lamp and its light on the ice, the full-picture graphic, the camera on the scorer, the name card that covers the old panel, and the house for a home goal. The camera changes only the picture: `look()` answers `Main._glide_view()`.

The gear follows real sizes: one rink unit is about 6.7 cm, the shaft is 3 by 2 cm and the blade 36 cm. The geometry is in `tools/live/model.py`, so pack the model again after a change. `BLADE_LONG` in `live.gd` must match the blade there. The paint of the stick depends on the shirt number; the blade has black tape, a goalie's white, since white does not show on the ice. About 70 % of the skaters wear a visor: `wears_visor()` in `live.gd` goes by the man's name, so he keeps it through shifts, periods, replays and matches. The hands come from the blade's place, not from the pose.

Skaters have bodies of their own; the exported poses are hardly seen any more. `checks.gd` has the bodies for contact: a check with the shoulder or the hip and what comes after it, a cross-check, hooking and holding, a lunge, blocking a shot, a hit into the boards and getting up. It must come after the presenter in `read()`, who counts on his poses being right behind the signals. The back is not a stiff part: `trunk()` in `live.gdshader` bends the sweater along a curve from the hips to the shoulders, spreads a twist along it and lets the hem hang, and `trunk()` in `stance.gd` places hips, chest, shoulders, neck and head for every body in the same way, so that the back is always round and never hollow. The camera looks down, so from the front a lean brings the head to the chest and the gloves to the shins: `VIEWS` in `stance.gd` gives every stance a straighter body for a man who comes aslant or straight towards the camera (`FACES`, `LEANS`, `RISES`, `LIFTS`, `GRIPS`), and `NEAR` in `habits.gd` does it for skating backwards. `stance.gd` has how tall a man skates (`STAND`, `GLIDE`, `SKATE`, `FAST`; `choose()` goes by his speed and by whether he has the puck, and only a faceoff makes him crouch; `TALL` is the referee's) with a push to each side and a stop. The match has one frame for a heading in a turn, so his legs have a clock of their own there: `turning()` goes on from what they did last, and the outer skate pushes, comes in, steps over the other and opens again, one beat every `BEAT` steps. A push comes quicker than the way back (`PUSHED` and `FIRM` in `live.gd`), and the skate that comes back passes under him before the next one. `fall.gd` has the men who lie flat on the ice: on the front, on the back, hurt, and on the side to block a shot, with a body between for the way down and up. `shots.gd` has the slapshot, the wrist shot and the backhand: their bodies and the path of the stick (`stick()`); a shot let go before the stick is up is a wrist shot (`quick()`). `after()` is the time from the puck on: the stick goes low through it, rises towards the target with the chest to the net, and comes down again before the match has done with him (`EASE`, `EASE_BACK`); a soft shot ends lower. `swing()` in `live.gd` follows the match's own timing and the puck's velocity, and `swung()` is the pass, which starts from where his hands are and sweeps low after the puck. `travel()` in `live.gd` and in `goalie.gd` limits how far a hand and the stick go in a step (`HANDS`, `SWISH`; `QUICK`, `EASY`), so that nothing jumps. `draw.gd` has the two centers from the stick on the ice to the puck won. None of this is read by the match.

The referee has the players' sweater, tucked in: `BELT` in `live.gdshader` is the height of his belt, and what is below it is narrowed into the trousers and painted like them. `view/hd/signals.gd` has his signals and how he picks the puck up: `FRAMES` says where his hands are in each of the match's pictures of a penalty, `AGAIN` which of them he does twice, and `palm()` moves the hands from one to the next. No picture of him is left in play. `view/hd/hands.gd` gives him and the man with the Cup an open hand and a pointing one beside the model's fist; `hand()` in `signals.gd` says which.

A skater can have his own face, made from a photo. `tools/faces.sh add "First Last" photo.png` finds the face with macOS's Vision, levels it, puts the eyes and the mouth where the model has them, takes off the grain of the photo and its light from one side (`calm()`), and makes his eyes, brows and mouth a little stronger; it also takes the colors of his skin, hair and brows. The name must be in one of the rosters. A photo that is turned more than 30 degrees or has less than 24 pixels between the eyes gives no face: such a man has no `file` in `faces.json`, only his photo for the goal card and his colors. It also measures how he differs from the average of 92 photos (width, jaw, chin, eyes, brows), which the game draws larger than life. A beard is never guessed, as a shadow looks the same: `--beard none|stubble|moustache|goatee|full`. `--length short|neck|long` is his hair below the helmet, `--skin` and `--hair` colors where the photo's are wrong. A helmet or a cap in the photo is found by what is above his brows (`top()` in `tools/faces/faces.swift`, a sum fitted to 1,100 photos looked through by eye, and what macOS sees in the picture), and is then painted over as skin: the game's own helmet ends higher than most in photos. Hair on a bare forehead or at the temples is painted over too, and what is darker or lighter on one half of the face only, such as a shadow, is evened out after the other half. With a helmet his brows take his hair's color where the photo shows too little of them. `--helmet yes|no` says it where the tool is wrong, which is about one man in a hundred, and `yes` also helps with a fringe over the brows. `maker/core/face.js` does the same in the League maker, without macOS. `tools/faces.sh all <photo folder> <list>` makes every man of a list, with hair and beard judged by eye (a line is `First Last|photo.png|#3a2414|short|none`). A man with a face wears no visor. When he scores, the goal card shows the photo itself (`-photo.png`) in place of the crest. The result is in `private/faces/`, not in this repository: the photos are not ours. `view/hd/faces.gd` finds a man's face by his full name, first in the roster pack of his team (`faces/`, `tools/faces.sh --pack`), then in `private/faces/`, and `live.gdshader` lays it on the front of the head. On the ice a face is about 20 pixels wide, so `seen_at()` in the shader shows the photo's eyes a fifth larger than life and the brows a little higher, and `features()` draws eyes, lashes and brows of natural size over them in his colors, as some are lost behind a visor. It looks four times at each pixel. The same function paints the whole face of a man without a photo, in his own skin and hair. `flesh()` lights skin softly, without the flat steps of the clothes. Two men with the same name get the same face. For the faces every skater's head is a tenth larger and his chin is up 15 degrees when he faces the stands (`LIFT`); goalies and referees keep theirs upright. He has it on the bench and in the penalty box too. The HD download and the built app have the faces too, unless the pack is made with `NHL95_HD_FACES=0`.

A goalie can have his own mask, also from photos (`view/hd/masks.gd`, `tools/masks.sh`): [GOALIE-MASKS.md](GOALIE-MASKS.md).

A sweater hangs over the trousers and the trousers over the socks, however a man bends: `OVER` in `live.gdshader` pushes what is underneath back in depth. In a wind-up `CLEAR` in `shots.gd` keeps the blade beside the helmet, not on it.

`view/hd/cup.gd` is the Stanley Cup, a real body among the arms of the man who has it (`cup.gdshader`): the captain takes it upright, holds it to his chest and lifts it over his head. `view/hd/presenter.gd` is the man who brings it. In the match he is six pictures in the place of the puck's shadow; here he is the same model in a suit and shoes (`suit` in `live.gdshader`), painted only while he is seen, and he applauds when his hands are free.

Straight towards the camera the puck runs dead ahead of a man, farther than two arms and a stick reach. He stays square all the same (`TWIST` and `HANGING` in `stance.gd` go by the view): `before_him()` in `live.gd` has the top hand high at his side with the elbow out and the stick down past his hip, as in the pictures of 1995 (`Man.over` is how much of it shows). Turning him to the puck, or drawing him nearer to it, was tried and looked worse.

A man who still has the puck keeps his blade at it. Stopped or hit, he can be left with it farther away than the stick is long (`LONGEST`): then the top hand goes out after it as far as the arm does, and the pose of the check (`checks.gd`) takes his arms only when the puck is gone (`Man.keeps`).

The rules for the hands, which `arm()`, `bent()` and `settle_stick()` keep: both thumbs point down the shaft to the blade, a wrist never bends back, hands and stick stay in front of the body, the top hand below the shoulder with the elbow well open, the lower hand of the side he shoots from. They never change places. A blade without the puck lies out in front of him on the side he shoots from, also in the exported poses, which have it between the skates; when he faces away, `reach()` moves it out from behind his body so the stick is seen. The model's gloves are closed round the shaft, and its blade curves to the forehand; `HdAssets.PLAYERS` is the version of that model, and `live/manifest.json` must have the same. A pack with an older one shows classic graphics until it is updated.

`cast.gdshader` lays each man's picture on the ice as his shadow; `shadows()` in `live.gd` lets it fall by how far he is up, so that a man who lies has only a thin edge of it beside him. And `rink.gdshader` whitens the painted ice and adds the lamps' glare.

`hd/pack/live` holds the model and its poses, 1.6 MB. After a change of the model, run `tools/live/model.py` with a Python that has numpy, such as Blender's: it takes the poses from `hd/players/poses.tar.xz`. After a change of the poses, export them first with `tools/live/poses.py` in Blender (one run for each pose set; the start of the file shows how) and pack that folder anew. The model is tied to the pack by a stamp.

The browser needs an engine with 3D in it: `disable_3d` is off in `tools/web/engine_profile.py`. It makes the engine 0.4 MB larger.

`view/hd/ice.gd` draws snow from the skates, their marks, faint reflections, and the net and glass that give way. It keeps no state that the match can see.

## The large pack

`hd_pack/` is the pack of 260 MB that `hd/pack` was made from, with every painted player of before the 3D ones. The game does not need it. Its parts are not in this repository, since it holds many pictures of the original game. With it `NHL_NO_LIVE=1` shows the painted players, and `tests/hd/stage5.command` can run.

Who has the parts makes it with `tools/pack-hd.py <bake> <demo>`, which runs `tools/pack-bench.gd` and `tools/pack-players.gd`, and then

```sh
"$(tools/find-godot.sh)" --headless --path . --script tools/pack-stage5.gd -- <folder of the pose sets>
python3 tools/web/pack-hd.py refresh hd_pack     # hd/pack anew, without what is the original game's own
```

`tools/build-macos.sh` puts the finished folder inside the app and signs the app again.

The loader checks a versioned manifest, file hashes and atlas layout before activating HD. Missing or incomplete files fall back to classic. Use a trusted local bake. The checks detect accidental damage and do not authenticate the publisher.

## Rendering and tests

Main selects artwork from the displayed teams and jersey choices, including temporary highlights. The adapter in view/hd/stage.gd follows the existing sprites after interpolation. It has no simulation clock. The goalie save replacements preserve the blocker anchor. The first draw waits for a position sample before interpolating.

The HD code reads the match and what is drawn of it from `game.picture` (`view/DrawnScene.gd`), and `view/hd/studio.gd` is the one 3D setup for all live men, with what a browser gets less of. A tool that steps a match by hand calls `stage.sync()` or `settle_view()` before it reads the sprites. `tests/hd/pictures.gd` takes pictures of the same seeded moments before and after a change and compares them pixel by pixel; how is at the top of the file.

Run the following checks after importing the project and packing the art. The final two require a graphical display. Inspect logs for engine errors and compare the reported jersey choices, active player counts and cleanup results. Outputs stay in tmp/hd-review.

```sh
mkdir -p tmp/hd-review
godot="$(tools/find-godot.sh)"
zsh tests/hd/matches.command
zsh tests/hd/stage5.command
python3 tools/web/pack-hd.py
"$godot" --headless --path . --audio-driver Dummy --script tests/hd/slim.gd -- "$PWD/build/hd-web/pack" frames
"$godot" --headless --path . --audio-driver Dummy --script tests/hd/slim.gd -- "$PWD/build/hd-web/pack" 3 14
"$godot" --headless --path . --audio-driver Dummy --log-file "$PWD/tmp/hd-review/colors.log" --script tests/hd/colors.gd
"$godot" --headless --path . --quit-after 200 --log-file "$PWD/tmp/hd-review/fallback.log" --script tests/hd/fallback.gd
"$godot" --path . --audio-driver Dummy --resolution 1440x810 --quit-after 600 --log-file "$PWD/tmp/hd-review/views.log" --script tests/hd/views.gd -- "$PWD"
NHL_FRONTEND=1 NHL_SHOW_INTRO=0 "$godot" --verbose --path . --resolution 1440x810 --audio-driver Dummy --position 16,26 --quit-after 12000 --log-file "$PWD/tmp/hd-review/live.log" --script tests/hd/live.gd -- "$PWD" --menu --smoke
```
