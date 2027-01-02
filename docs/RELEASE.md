# Publishing a new version

To a server of your own: set it up as in [WEB.md](WEB.md#the-site) first.

The online game is two things that must fit together: the **page** (`build/web`) that the players load, and the
**pack** (`build/server/nhl95.pck`) that the match server runs. Both contain the same match code. If they differ,
the two sides play different matches.

## Before

1. **GAME_VERSION** in `net/LobbyClient.gd` goes up when the match itself or the messages between the players
   change: rules, settings, computer players, rosters, `net/`. Menus, HD graphics and texts do not need it. Players
   with a page of the old version are told to reload.
2. **[CHANGELOG.md](../CHANGELOG.md)** tells of every change a player can see.
3. The tests: `tools/check.sh` (seconds), `tools/test.sh` (minutes), `private/test.sh` (the same with the real roster packs) and those of [WEB.md](WEB.md#tests-in-a-real-browser).
4. **Commit.** The release script refuses a tree with changes, so that the site's version can always be found in git.
   That goes for `private/` too ([PACKS.md](PACKS.md#private)), whose roster packs, logos and faces are in the builds.

## The release

```bash
tools/web/release.sh --build --dry-run     # prints every step on the server and does none (nor the builds)
```

```bash
tools/web/release.sh --build
```

It makes both builds, checks that they have the same GAME_VERSION and roster packs and are of this commit, and sends the pack and then
the page. It changes nothing while a match runs on the server (`--now` overrides that), nor before the new pack has
started there once. If the page fails, the old pack comes back. Players who have the page open play on with it until
they reload.

`tools/web/deploy.sh` publishes the page alone. It is for changes that keep GAME_VERSION, and refuses others.

Which version is out: `version.json` on the site and `/opt/nhl95-server/nhl95.version.json` tell the commit, that of
`private/`, the roster packs, the date and GAME_VERSION.

## Back to the version before

```bash
tools/web/release.sh --rollback
```

It takes the page and the pack one step back together, or the page alone when `tools/web/deploy.sh` published last. There is one step:
a second time is refused. The files of before the first release with this script have no
`version.json`, so going back to them needs `--force`.

## Once, on the server

`tools/web/install-site.sh` puts the site's nginx configuration there. Run it again after `tools/web/nhl95-web.nginx`
or the script itself has changed: the script is what makes nginx take a renewed certificate, and what renews the
players' invites at each visit. It touches no other site.

## The lobby server

It is another repository (`recomp-net-server`, [ONLINE.md](ONLINE.md#server-side)) and is not part of a release.
NHL 95 has its own, the service `nhl95-lobby`: only the invite-only site leads to it. `tools/web/install-lobby.sh`
made it. Run it again to give it the program that is in `NHL95_LOBBY_FROM` by then, or after the script has changed; it
refuses while a match runs, because it restarts the lobby.
