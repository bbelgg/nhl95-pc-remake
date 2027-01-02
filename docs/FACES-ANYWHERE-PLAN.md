# Faces without a Mac (2027-01-01)

Goal: anyone makes a player's face from a photo in the browser, on Windows, Linux or a Mac, much like those that `tools/faces.sh` makes today.

**The page finds faces in the same way on every computer, a Mac too**, as a page cannot reach macOS's Vision anyway. So everyone gets nearly the same face from the same photo: browsers enlarge pictures a little differently. The Mac tool stays for the commands, and is
what the new way is measured against. It goes when the new one is as good or better.

Status: the trial is done (2027-01-01) and [the new way is good enough](#what-the-trial-showed): faces are found by themselves and corrected by hand. Steps A to C are built: the page *Faces and masks* of the [league maker](PACK-MAKER-PLAN.md) makes them. Step D, the commands without a Mac, is open.

| Part | Where |
|---|---|
| Painting, points by hand, what of a photo is kept | `maker/core/face.js` |
| MediaPipe, loaded when the first photo comes | `maker/page/finder.js`, its files in `maker/finder/` (`tools/get-face-finder.sh`, checked by their sums, not in git) |
| The window of a face, many at once, hair and beard from an answer | `maker/page/faces.js` |

Without the files of the finder the page works too: the player draws a box around the face and drags the points. Of each photo only the head is kept, at most 640 pixels wide, in the browser and in *Save to go on later*.

## What needs a Mac today

Less than it looks. macOS finds the face; the rest of `tools/faces/faces.swift` is arithmetic on pixels.

| Part | Where | Needs macOS for | Instead |
|---|---|---|---|
| Where the face is, and how far it is turned | `find` | Vision | A face finder in the browser |
| Pupils, mouth, line of the jaw, eyelids, brows | `find` | Vision | The same finder, or points set by hand |
| Levelling, painting, skin, hair, beard, proportions | `mask`, `paint`, `sharpen`, `add` | Nothing | The same arithmetic in JavaScript |
| Cutting the photo for the goal card | `find` | Drawing only | The browser's canvas |
| Which of many photos is the best | `look`, for `tools/face-photos.py` | Vision's own mark for quality | Size of the face, how far it is turned, and sharpness, measured by us |
| The name printed on a card | `read` | Vision's text reader | Tesseract, where it is installed. Without it every card is marked `name?` and looked at by a person |
| Sheets of heads to look at | `sheet` | Drawing only | A page in the browser |

The last three are for whole seasons by command. The maker page does not need them: there a person picks each photo.

## The face finder

**MediaPipe Face Landmarker**, in the browser. It finds faces, gives 478 points on each and tells how the head is turned
([guide](https://developers.google.com/edge/mediapipe/solutions/vision/face_landmarker)). All that the Mac tool takes from Vision can be worked out from those points.

| Other ways | Why not |
|---|---|
| Detectors with five points (eyes, nose, corners of the mouth) | No jaw, brows or eyelids. Good only for finding a small face in a large photo |
| The 68 points of dlib | Its usual model was trained on photos that are for research only |
| A service on the internet | Photos would leave the computer |
| Points by hand only | Works always, but takes a minute or two for each man. It is the second way, not the first |

Known weak spots, which the trial has to measure:

- **Small faces.** Its detector is made for faces near the camera. Players on today's cards are 55 pixels wide in a large picture. Then the page looks at parts of the photo,
  enlarged, and the player can draw a box around the head.
- **Helmets, visors and turned heads**, as in most photos from 1994 on.
- **The line of the jaw** is not at the same places as Vision's. Its oval goes around the whole face; only the part from ear to ear below is taken.

### Photos stay on the computer

Program and model are served by us, at one fixed version. The page's rules (`Content-Security-Policy`) allow no connection to any other address, so neither this program nor another part of the page can
send anything out. A test watches the network while a face is made.

These rules are needed: the program sends **statistics of its use** to Google (`odml.pa.googleapis.com`), though never the pictures, as its own privacy notice says. Under the site's rules the browser blocked that in the trial, and faces were
made all the same. The public page needs the same rules: GitHub Pages sends none of its own, so they are in the page itself (`<meta http-equiv>` in `maker/index.html`).

## By hand

Always there, also to correct what was found. A larger view of the face with points to drag:

| Points | For |
|---|---|
| Two pupils, middle of the mouth | Place, size and level. With these three alone there is a face already |
| Chin, jaw at the height of the mouth, ears: five points | The line of the jaw, the width of the face |
| Inner and outer end of each brow | Their height and slope |
| Upper and lower lid, corners of the eyes | The eyes. Left out, they are as usual |

The result beside it changes while a point is dragged. When nothing was found, the points start in their usual places in the box that the player draws.

## The same face as before

- **One core**: `maker/core/face.js` takes pixels and points and gives the 128 x 128 picture, the photo for the goal card and the row of `faces.json`. It knows nothing of MediaPipe, of the page or of files. The same
  points give the same face, whoever found them.
- **Painting is checked apart from finding.** `tools/faces.sh` gets a command that writes down its points. With those points the new core has to paint what the Mac tool painted, but for the
  last digits: browsers enlarge pictures a little differently.
- **Proportions are measured anew.** `USUALS`, the average face that each man is compared with, comes from Vision's points. It is measured again with the new ones, from the same photos.
- Faces that are there already stay as they are. Nothing is made again unless somebody asks for it.

## The trial

Before the page is built, in `tmp/`. It decides whether faces are found or set by hand, and whether the Mac tool is still needed.

1. Get MediaPipe's program and model, pinned. Read the licenses of both, and whether the program reports its use to anyone; note them where the project lists those of others.
2. Take 120 photos that have been used: 40 each of NHL 86-87, 95-96 and 26-27. Among each 40 are portraits, helmets and visors, turned heads, small faces, beards, and light and dark skin.
3. Run them through Chrome without a window, as `tests/web` does, and compare them with what Vision found.
4. Port the painting and make the same 120 faces in both ways.
5. Lay them side by side without saying which is which, large and in the size of a match, for a person to judge.
6. Repeat ten of them in Firefox and Safari.

| | Good enough |
|---|---|
| Finds the face that Vision found | 95 of 100, and never another man's |
| Distance between the pupils | Within 4 % for half of them, within 10 % for nine in ten |
| Mouth and width of the face | Within 6 % for half of them |
| Turned more than 30 degrees, or not | The same answer for 9 in 10 |
| Side by side | As good or better for 9 in 10 |
| One photo | Under two seconds on an ordinary computer |

These limits are a first guess; the side-by-side look counts most.

**What comes of it**

| Result | Then |
|---|---|
| Good | Found by itself, corrected by hand |
| Good for portraits only | The same, and the page opens the points at once for helmets, small and turned faces |
| Poor | Points by hand for everybody. Nothing else in this plan changes |

## What the trial showed

MediaPipe 1.5.0 (`@mediapipe/tasks-vision`, Apache 2.0) with `face_landmarker.task`, in Chrome without a window, under the site's rules. 120 photos that were in use, 40 from each of three sets, more
than half of them hard on purpose: turned heads, small faces, darker skin or shadow.

| | Wanted | Found |
|---|---|---|
| Finds a face | 95 of 100 | 118 of 120. In three of these it was the wrong place (a knee, a glove, another player), in one a better portrait on the same card |
| The same on 200 easier photos | | 197 |
| Distance between the pupils, half / nine in ten | 4 % / 10 % | 2.0 % / 9.6 % |
| Mouth, width of the face, half | 6 % | 5.7 %, 2.2 % |
| Turned or not | 9 in 10 | 93 % |
| Painting, from the same points | The same | 2.7 of 255 apart on average, 73 faces |
| One photo | Two seconds | 0.3 seconds |
| Safari's engine, ten photos | The same | Eight within 6 %. Two with eyes 12 and 13 pixels apart differ, one of them by finding another man |
| Side by side, 24 pairs, without knowing which is which | As good or better for 9 in 10 | 20 of 24: 18 the same, 2 better, 4 worse. Corrected since, see below |

- **Where the two disagree, the new one is nearly always right.** Seen with both sets of points drawn on the photo: on coarsely printed cards, under helmets and behind visors the Mac often found no points at all.
- So **more men get a face on the ice**: 12 of the 47 whose photo the Mac tool could use for the goal card only. Two went the other way.
- It takes the wrong place mostly in photos of a whole man. Looking twice from near by did not tell a knee from a face for certain. So the page shows what it found, and a tap chooses another place.
- The jaw of a turned head has to be taken from the outline of all points, or it cuts through the cheek.
- The average face was measured anew from 191 photos. The slope of the brows is counted differently by the two and needs a correction of its own.
- **Why four were worse**: they differed by about a pixel. The new points for eyes, brows and mouth lie 3 to 4 % of the distance between the eyes lower than the Mac's, for which the painting was made. This was measured on the 200 other
  photos and is now corrected. 60 of 71 faces came nearer to the Mac's, the usual difference from 15.9 to 9.2 of 255; three of the four came nearer, too. Nobody has judged them side by side again.
- Firefox was not tried. The program and model are 14 MB and 4 MB, about 7 MB to download, once, and only when Faces is opened.

The code of the trial is in `tmp/face-trial/` (not in git). `maker/core/face.js` is its painting, and gives the same pictures.

## Order

| | Step | Size | Afterwards |
|---|---|---|---|
| A | The trial. Done | Small | It is known how faces are found |
| B | The core: painting, tests with an invented face. Done | Medium | The same points give the same face as on the Mac |
| C | The Faces page of the maker, with points to drag. Done | Medium | Anyone makes a face, on any computer |
| D | The commands use the core through Chrome or Edge: `faces.sh` first, then `face-photos.py` | Medium | Whole seasons without a Mac. Until the new way is as good, a Mac keeps using `faces.swift`; then that goes |

A can be done at any time. B and C are in step 4 of the maker. D is not needed for the page, and starts only if somebody wants to make seasons on another system. The commands are
shell scripts, so on Windows they need WSL or a rewrite in Python; that is part of D.

Until C is there, everything but new faces can be made without a Mac, and a man without a face has the usual one.

## Tests

- No real photos in this repository. The tests draw an invented face with known points, as `mask_tool_tests` does for masks, and look for the same points, colors and proportions.
- With real photos: only in `private/tests`.
- In Chrome: a photo is dropped in, a point is dragged, the zip has the face, and nothing was sent anywhere.
