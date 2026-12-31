# Changelog

The main changes to the game since 14 December 2026, when this project continued from the
NHL 95 PC Mod by khlsvr.

- **Starting point** tells what the mod already had by then, and what state it was in.
- **Part 1** lists what we have changed in how the original 1994 game works.
- **Part 2** lists what we have added around it, and the bugs of the remake we have fixed. None of it changes
  how the original plays.

## Starting point (14 December 2026)

### What had been done

The game was already a complete remake of the DOS game in the Godot engine. The match was
translated routine by routine from the original program, and graphics, sounds, music, speech and
rosters are read from the original game files. On top of that, khlsvr had built the mod between
8 October and 1 December 2026.

New controls and presentation in every match by default:

- Manual goalie: hold B to take the goalie. It can be set to Auto.
- A short press of A dumps the puck, and the new X button shoots or gets ready for a one-timer.
- Widescreen cameras and player names under the players. The original camera can be chosen.

Match options that are off, or set to Original, until somebody changes them:

- Bigger goalie coverage and custom goalie rebounds.
- Harder shots, faster skating and passes, drop passes, and shots and passes on button release.
- More kinds and rates of injuries, position lock, fewer skaters, and automatic line changes.

Around the match:

- Menus for keyboard and gamepad, controller profiles, and a line editor before and during matches.
- Custom leagues with schedules, play-offs, statistics, and injuries that last several games.
- Central Registry for editing, creating and moving players.
- Four roster sets besides NHL 1994-95: NHL 2026-27, International 2026-27, SM-Liiga 1992-93 and
  SM-Liiga 2026-27. The home and away teams can come from different sets.

The [README](README.md) describes these features in more detail.

### What state it was in

- **Playable from start to finish**, for one or two players at the same computer. There was no
  online play, no browser version and no HD graphics.
- **Tried only on Linux.** The Windows and macOS setup had been written but never run, and there was
  no ready-made app: the game was started through Godot.
- **New players had no keys.** Controller profiles started empty and had to be filled in first.
- **Tests partly out of date.** There was a large automated test suite, but 22 drop-pass checks
  failed because the option had since been turned off by default. Another 24 failed for other
  reasons: old menu layouts, random results, and a few that may be real bugs in the manual goalie,
  the release-timed passes and the rebounds. Most of these 24 are still open, see
  [KNOWN_FAILURES.md](tests/KNOWN_FAILURES.md).
- **Hard to maintain.** Much of the code sat in a few very large files. It was split up first,
  without changing how the game plays.

## 1. Changes to the original game

### Match rules

- **A player hurt for one period comes back** (30 December). The original announces that a player
  is gone for one period, but then treats him as out for the whole game, so he never returned. Now
  he gets his places in the lines back at the start of the next period, and the teammates who
  covered for him return to theirs. Changes you made in Edit Lines meanwhile are kept. This applies
  offline and online.

This is the only change to the match rules since the starting point. Skating, shooting, checking,
goalies, penalties and the computer's play have not been changed.

### Presentation

- **Three stars** (30 December). The information board covered the stars while they skated their
  laps. It now hangs at the right side during the ceremony.

## 2. Added features

### Online play

- **Two players over the internet** (20 December), or practice against the computer. Create a room or join
  one from the list, and stay in it for a rematch. Each player chooses their own team (21 December).
  A copy of the game without a server for it has no Online in the menu (31 December).
- **Play a friend** (31 December). A browser version without Online can still play over the internet. You send your friend a
  code in any chat, paste the reply, and your browsers connect straight to each other. Some networks do not allow it.
- **All offline match settings work online** (22 December). The room's creator sets the rules. Each
  player has their own team, jersey, lines, cursor and position lock.
- **Player names, Ready button and room invite links** (23 December).
- **Direct matches** (24 December). Two browsers can connect straight to each other. The game picks
  this way when it is faster than the server.
- **Play that feels like offline** (20 and 24 December). Your own player reacts without waiting for
  the network.
- **Lost connections come back** (31 December). If your connection to the server drops during a match, the game
  connects again by itself and the match goes on.
- **Leaving a match** (31 December). Esc asks first, and the other player is told. If the other player leaves,
  you are told and can leave too.
- **Clearer rooms** (31 December). Whoever joins while a match is on waits for the next one, and both players
  see it. The Online page says why it could not connect and can try again, and rooms of another version of the
  game say that the page must be reloaded.

### Play in a browser, and on a Mac

- **Browser version** (20 December). The whole game runs in a desktop browser with nothing to
  install, on an invite-only site. Saved games and settings stay in the browser.
- **A page that tells what is wrong** (31 December): a download that has stopped, a browser that cannot show
  the game, or a phone without a keyboard or controller. Exit leads to a page with Play again, and the browser
  asks before you close it during a match.
- **One tab at a time** (31 December), because two tabs could take away each other's saved games.
- **macOS app** (14 December).

### HD graphics

Optional. G switches between HD and the classic graphics during a match. Online it works when the match
began in HD.

- **HD rink, kits and logos for all 98 teams** in the five roster sets (23 December).
- **Players, goalies and the referee drawn live in 3D** (from 25 December). The stick follows the
  puck, and shots, saves, checks, falls and faceoffs have their own movements. Players differ in
  size by role and weight.
- **Goal moment** (26 December): goal lamp, close camera, a card with the scorer's name, and
  celebrations.
- **Live benches, penalty boxes and Stanley Cup ceremony** (26 to 30 December).
- **Real faces** (30 December) for 94 players, made from photos. The scorer's photo is on the goal
  card.
- **Small download** (30 December). The browser version gets HD from the menu, about 10 MB. The
  desktop game installs the same graphics from a zip file. Who sets the game up from its source gets
  HD from the setup, without the added logos and faces (31 December).

### Menus and controllers

- **New menus** (23 December). One "locker room" look for the front menu, leagues, statistics,
  settings and in-game menus. All of them work with the keyboard, mouse or a controller. The shows
  between periods and after a game keep the original look.
- **Controllers work without setup** (23 December). Buttons are shown by their real names, and they
  can be changed with the controller itself.
- **Starting keys** for new players (22 December): arrows, Z, X, C and V.
- **How to play** (31 December). The keys are shown before your first game, and later under Extras and in the
  pause menu. Controllers tells what each key does, offers to swap a key that is already in use, and can go back
  to the starting keys. Arrows, Enter and Esc always work in the menus.
- **Shorter pause menu** (31 December). Lines, goalies, statistics and settings have pages of their own. A new
  period length counts from the next period.
- **Your choices are remembered** (31 December): teams, jerseys and options are the same the next time you
  start.
- **Pause when you look away** (31 December). A match that is not online pauses when you go to another window or
  tab.
- **Teams of every roster set in a custom league** (31 December), now also NHL 2026-27 and International.
- **Roster sets are separate packs** (31 December). NHL 2026-27, International 2026-27 and the two SM-Liiga sets
  are no longer part of the game itself and are installed beside it. The game on the site has all four. Without
  them the game offers NHL 94-95, and a league or saved game tells which pack it needs. Online, both players need
  the same version of a pack.
- **Jersey preview** (26 December). The menu shows a player in the jersey you choose. The choice
  itself was in the mod already, and now works online too.

### Smooth picture

- **Smooth motion** (22 December) on big screens and at any refresh rate, also with the classic
  graphics. The original moves everything in whole pixels of its small picture.

### Bugs fixed in the remake

These are faults of the remake, not of the original game.

In a match (31 December):

- A pass back up or down the ice waited until the button was let go, although Drop Pass was off. It leaves at
  once again, as in the original. With Pass Hesitation on, such a pass was not made at all.
- A team set to play with fewer skaters gained an extra man when a penalty ended.
- A Bigger or Exaggerated goalie did not take the puck from a player who skated into him.
- Two people on the same team disturbed each other's held buttons. In a penalty shot, the wrong team's goalie
  could be set to be moved by hand.
- A highlight of another game between periods changed your injury setting.
- A click on the pause menu or the box score could end the match without asking.
- The keys for the sound effects (S), the music (M) and the players' numbers (Tab) did nothing online.

In leagues and saved games (31 December):

- A saved game went on with the settings and teams of the menu instead of its own, and was deleted as soon as
  it was opened. It now keeps them, and stays until the game has been finished.
- Season statistics of goalies could go to the next player in leagues with the newer rosters. Such a league is
  put right when it is opened, where it can be told for certain.
- Simulated games between teams of NHL 26-27, International 26-27 and both SM-Liiga sets always ended 0-0, and
  their play-offs could freeze the game. They now have goals, shots and penalties by the players' ratings, also
  in a league that is already going on. Games that ended 0-0 before stay as they are.
- Goals of a simulated game were not counted for the teams when a player was injured.
- In a custom league, a play-off game that was continued from a save could end tied, play-off games left no
  summary and did not count towards injuries, and the Stanley Cup was not given in a small play-off.
- A league's speed and shot settings stayed on after you left it.
- Leagues and saved games survive a closed browser or a full disk during saving, and you are told if saving
  fails. Replacing a league keeps the old one until the new one is ready.
- Leaving a league or play-off game asks first, and league setup asks before it throws your choices away.
- Letters such as ä and ö could not be typed in names. They are shown as a and o.

With the newer rosters (31 December):

- Lines saved for a team were also offered to the team in the same place of every other roster set. Each team
  now has its own. "Use original lines" during a match brought back the lines of an NHL 94-95 team.
- The announcer called teams of the newer rosters by the name of an NHL 94-95 team. He now names the clubs that
  he has recordings of, and leaves the name out for the others.
- The scouting report showed 0 for the goaltending and the overall rating of seven NHL 26-27 clubs, and the same
  numbers for most others. The ratings of the newer rosters now come from the players.
- When two players of a SM-Liiga 92-93 team have the same number, the right one's name and face are shown.
- An online match or a saved game with a roster set that your game does not have was played with other teams. You
  are now told that the set is missing, and the match does not start.

Earlier:

- A controller that worked in the menus could be dead on the ice. The controller that starts a game
  now plays in it (25 December).
- Holding Esc opened the in-game menu and closed it again at once (20 December).
- After a game that ended in regular time, the scoreboard and the summaries showed an overtime
  (30 December).
- An injury could change the lines saved for the next game, and a saved game lost the line changes
  made during the match (30 December).
- The title of the league leaders page named the wrong column (23 December).
