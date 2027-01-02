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
  The NHL 94-95 teams now have sharp logos from real files too, with their own version for the dark jersey, instead of the
  original game's small pictures enlarged (1 January 2027).
- **Players, goalies and the referee drawn live in 3D** (from 25 December). The stick follows the
  puck, and shots, saves, checks, falls and faceoffs have their own movements. Players differ in
  size by role and weight.
- **Goal moment** (26 December): goal lamp, close camera, a card with the scorer's name, and
  celebrations.
- **Live benches, penalty boxes and Stanley Cup ceremony** (26 to 30 December).
- **Real faces** (30 December) for 94 players, made from photos. The scorer's photo is on the goal
  card. Since 1 January 2027 the faces on the ice look like the photos, with the player's own eyes, skin and beard in soft
  light, not like drawings with large white eyes. Hair and shadows in a photo no longer leave dark marks on the face.
  Players without a photo have a lifelike face too.
- **Real goalie masks** (1 January 2027). The best goalies of NHL 94-95, 86-87 and 95-96, ten or eleven of each season, wear their own masks,
  made from photos, or the helmet and cage that they had. A roster pack can have masks of its own goalies.
- **Part of the game** (1 January 2027). HD is on from the start, with a switch in Options > Screen & sound. There is no download
  to choose or zip file to install. The browser version fetches the pictures by itself, 7 MB for NHL 94-95, and those of a roster
  pack when you or your opponent first picks one of its teams.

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
- **Leagues of up to 64 teams** (1 January 2027), such as all 32 of NHL 26-27 with 84 games each. A custom league had room for 26 teams and
  1092 games. Add all in the league setup takes every team of a roster set at once. Older leagues go on as they are.
- **Roster sets are separate packs** (31 December). NHL 2026-27, International 2026-27 and the two SM-Liiga sets
  are no longer part of the game itself and are installed beside it. The game on the site has all four. Without
  them the game offers NHL 94-95, and a league or saved game tells which pack it needs.
- **Play online with any team you have** (1 January 2027). The other player no longer needs your roster pack: the team comes
  along with its players, lines and jerseys. The scoreboard shows the team's short name where there is no logo, offline too.
- **Get a friend's roster pack with one key** (2 January 2027). In a room, "Get Harbor League from Anna" brings the other player's own
  league straight from their browser, with all its teams, logos and faces, in a few seconds. Then both of you can choose its teams, and
  you keep it for playing offline. "My pack: my friend can get it" turns it off for your own. It needs a direct connection
  between two browsers.
- **Install roster packs in the game** (1 January 2027). Extras > Roster packs opens a pack's zip file, replaces an older version and
  removes packs, on a computer and in the browser. Leagues and saved games tell which pack they need when it is gone.
- **Roster packs that anybody can write** (1 January 2027). A pack can now be made in a text editor or a spreadsheet: a list of teams, a
  list of players and their logos. The game makes the rest, and says in which row a mistake is. A newer version of a pack that came with
  the game can be installed over it, and removed again.
- **League maker** (1 January 2027). A web page beside the browser game where you make your own league or change a pack that you have:
  teams, players, ratings, statistics, lines, jerseys, logos, and faces and goalie masks from photos, which
  never leave your computer. It can also make only new looks for teams that you have, NHL 94-95 too, or a whole real season,
  with its statistics and ratings made from them, out of free files that you download yourself.
  It lists what is left to do, shows every mistake, and saves a zip file for Extras > Roster packs. A button on every page puts
  the pack straight into the game to try it. Extras > Roster packs > League maker opens it.
  Its guide goes from the first team to the finished pack in the game, and tells how to update, replace and remove one.
- **What a roster pack holds** (1 January 2027). Extras > Roster packs tells how many of a pack's teams have a logo and jerseys,
  and how many of its players have statistics, a face or a goalie mask, such as "582/704".
- **Faces in roster packs** (1 January 2027). With the HD graphics, a pack can have faces of its own players, for its teams only. So a
  player can look younger in an older season. One whose only photo is small or from the side has it on the goal card, and the drawn
  face on the ice. NHL 86-87, 95-96 and 26-27 have faces for most of their players.
- **Logos of every team in the classic graphics** (1 January 2027). Teams of the roster packs now have a small logo in the style of
  1994 at centre ice, on the scoreboard, and on the line-up and summary pages. Before, those that are not in NHL 94-95 had none.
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

In the Central Registry (1 January 2027):

- Changes to the players of a roster pack were saved, but no game or league used them. Now they count in single games
  and new leagues. Online, everyone still plays with the original players.
- Changes to NHL 94-95 reached single games only after the game had been started again. They count at once.
- In some roster packs a jersey number was compared with the players of the pack's first team, so that a free number
  could be refused and one in use taken. It is compared with the player's own team.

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
- In a new custom league with a very long season, January now follows December. The dates of its saved highlights went on to a 13th month
  (1 January 2027).
- In the playoffs of a custom league the announcer no longer names conferences of the original game. He names only the final
  (1 January 2027).
- Letters such as ä and ö could not be typed in names. They are shown as a and o.

With the HD graphics:

- The glass along the bottom of the HD rink had no posts or top rail behind the goal. They now run the whole way across, and in
  the corners the glass goes up the boards as it comes down them at the top, as in the original. It no longer turns the yellow strip
  orange, and a thin rail goes along the sides up to the benches (1 January 2027).
- The blue lines, the red line and the goal lines now go up the boards, and centre ice has its blue dot, as in the original.
  The dot lies on top of the home team's logo, and the red line no longer runs through the logo (1 January 2027).
- The blue behind the goal lines has round corners again, the referee's crease reaches the boards, and two pairs of faint red dashes
  beside the centre circle are gone (1 January 2027).
- Ten NHL 94-95 teams had wrong colors on some part of the jersey, such as Calgary's black pants and Detroit's red sleeves. They now
  follow drawings of the real jerseys, and St. Louis's white jersey has only blue at the bottom (1 January 2027).
- The players on the benches turned their heads away from the play: up the ice when the puck was down the ice, and the other way
  round. They now follow the puck (1 January 2027).
- A player whose photo shows him in a helmet or a cap had a strip of it on his forehead, such as a red or black band in Philadelphia of
  NHL 95-96, and sometimes brows of its color. The strip is gone, in all rosters with faces and in the League maker. Four players also had
  the face or photo of another man (1 January 2027).

With roster packs and the League maker (2 January 2027):

- While two players were connected directly, a changed page at the other end could overwrite the game's memory with a message that was
  too long. Such a message is now thrown away.
- A damaged or badly made roster pack could freeze the game, or make a league that could not be opened again. It is now refused, and
  says why. A play-off game between teams that never score ends too.
- Removing the update of a pack threw away your changes to the players of the version before it. They now come back with it.
- In the League maker, the face and mask of a player with letters such as š or č in his name did not reach the game, two teams with
  the same code lost a logo, and a click on a page's button right after typing did nothing. Work that was not saved could be
  replaced without a question.
- A new league starts with a name, such as LEAGUE1, which you can change. Without one, the last step went back and made no league.

With the newer rosters (31 December):

- Seventeen NHL 26-27 teams wore wrong or old jersey colors, such as Utah in blue and white instead of black. They now follow this
  season's jerseys, home and away. So do Calgary and Chicago of NHL 86-87, and Canada, Finland, Russia and Switzerland. Utah's name is
  now Mammoth (1 January 2027).
- Both SM-Liiga sets have their original jersey colors again, home and away. Twenty-four teams had other ones since 1 January
  (2 January 2027).
- NHL 26-27 players had empty statistics, and some of the best were rated as average, such as Connor Hellebuyck. The cards now show their
  real 2025-26 season and play-offs, and the ratings follow their last three seasons. The same players have the same numbers in the
  national teams. Statistics: MoneyPuck.com and Wikipedia (1 January 2027).
- About half of the NHL 26-27 teams started their backup goalie, such as Boston and Dallas. The goalie with the most games now starts,
  and in the national teams the best one (1 January 2027).
- The other players of the national teams all had the same stick handling, 60. It is now estimated from their other ratings, the way
  they go together in the original game (1 January 2027).
- A team of a roster pack that keeps its 1994-95 logo had a small, coarse one with the HD graphics. It now has the
  same as in NHL 94-95, and the Rangers their lettering (1 January 2027).
- After an exhibition with a team of a roster pack, the summaries, scratches and statistics had the names of other teams and
  players, those of NHL 94-95. The scoreboard could also have the 1994-95 logo of a club that looked different in its own season (1 January 2027).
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
