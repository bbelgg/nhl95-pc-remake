# Golden regression tests (Tier 2) — local setup

The project's test runner (`tests/run_tests.gd`) has two tiers.

## Tier 1 — routine tests

- Everything except the `*_golden` suites.
- Needs **no** emulator-derived data. It runs on a normal checkout.
- Some Tier 1 suites (sprite banks, audio, databases, fonts) additionally read your own
  original NHL 95 game files via `assets/original_gamefiles/` or `NHL_GAME_DIR`; those are
  your own legally owned files and are never distributed. The pure-logic Tier 1 suites
  (parsing, rules, menus, sorting, the OPL2 native-vs-GDScript comparison, …) need neither
  game files nor golden data.
- A Tier 1 failure fails the run.

Run the whole suite (Tier 1 + whatever Tier 2 data you have locally):

```
tools/test.sh
```

Run a single suite file or one test entry by name (examples, Tier 1):

```
tools/test.sh AssetAudioTests
tools/test.sh opl2_tests
```

(`tools/test.sh` wraps `TEST_ONLY=<name> godot --headless --path . --script tests/run_tests.gd`.)

## Tier 2 — optional local golden-regression tests

The `*_golden` suites assert **exact parity** with the original game: the port's RNG, AdLib
and PC-speaker drivers, match physics, AI state handlers, league simulation, statistics
sorting, awards, trades and the create-player form are compared field-for-field and
byte-for-byte against outputs captured from an original `HOCKEY.EXE`.

- The comparison data lives in `tests/golden/` (`*.json` / `*.json.gz`). It is
  **emulator-derived**: it was produced by running an original copy of `HOCKEY.EXE` inside a
  DOS emulator and recording what its routines did. It is therefore derivative of EA's
  copyrighted executable, and the project's policy is to treat it as **local-only**: it is
  not regenerated, refreshed, or shipped as a maintained artifact.
- Each Tier 2 suite **self-gates**: if its dataset is missing, the suite prints a
  `SKIP [tier2] ...` line and is counted as a **skip**. A skip is **not** a pass and
  **not** a failure, and it does **not** affect the exit status. The final summary reports
  `tier2 executed: N, tier2 skipped: M` so a skipped suite is never mistaken for a
  successful one.
- Historical note: a set of EA-derived golden files was briefly committed in 2026-10
  and **removed from the repository and its Git history** in 2026-11. **No golden data
  file is tracked today.** `tests/golden/` is gitignored, nothing under it is in version
  control, and the public repository ships **no** EA-derived golden data. Any
  `tests/golden/*` files present on your machine are locally generated, untracked, and
  must not be committed.

### What Tier 2 requires

1. Your own original NHL 95 installation (for `HOCKEY.EXE` and, for some suites, the game
   data files). The project does not and cannot supply these.
2. The emulator harness that generates the data. **It is not in this repository**, neither the
   generator (`golden.py`) nor the MS-DOS emulator core it imports (`le.py`, `leemu.py`,
   `omflib.py`, `ledisasm.py`), which is third-party GPL-2.0 code (the `mzretools` project by
   neuviemeporte). The generator also needs the Python `unicorn` package.

> Regenerating golden data is therefore a local, opt-in operation for developers who own the
> original game and have the separate emulator core. A clean checkout runs whatever Tier 2
> datasets are present and reports a `SKIP [tier2]` for any that are not; routine development
> and CI rely on Tier 1.

### Regenerating the golden data locally

With a copy of the generator, the emulator core on `PYTHONPATH`, `unicorn` installed, and your
original game directory (containing `HOCKEY.EXE`, `TEAMS.DB`, `SCHEDULE.DB`,
`CARTEAMS.DB`, …):

```
PYTHONPATH=/path/to/mzretools/tools python3 /path/to/golden.py <your_game_dir> <output_dir>
```

Write to a scratch folder and copy the files you want into `tests/golden/`. The generator is
deterministic (fixed seeds, pinned gzip metadata). Do **not** commit anything it makes, nor the
GPL emulator core.

### Interpreting a Tier 2 skip

There are two skip kinds for the golden suites, printed differently:

```
SKIP [tier2] statistics sorts: missing golden data (sorts).
SKIP [game files] ai state handlers: needs the original game files (assets/original_gamefiles or NHL_GAME_DIR), which are absent here.
```

- `SKIP [tier2]` — the suite's **golden dataset** is not in `tests/golden/`. Its assertions
  **did not run**. It is neither a pass nor a failure (the exit status ignores skips). To run
  it, generate the data locally as above.
- `SKIP [game files]` — the suite runs, but it needs your **original game files** (it reads
  `HOCKEY.EXE`-side data such as `teams.db`/`scor2b.vfn`), which are absent. This is a
  different prerequisite from the golden data: the suite may have its golden dataset but still
  cannot run without the game files. Supply the game files (Tier 1 needs some of them too) to
  run it.

Neither skip kind is a pass or a failure. A **missing** golden dataset (`SKIP [tier2]`) and a
**malformed / incomplete** one (empty primary key, or a present-but-empty `ai` base world) are
treated differently, though: the latter are reported as **failures**, because silently
treating a corrupt/empty dataset as "nothing to compare" would mask regressions. If you see
`tier2 skipped: 7` and `tier2 executed: 0`, no golden assertions ran at all — the run only
covered Tier 1.

## Reading the result

A healthy run ends with `failures: 0`. Failures that are known and documented print `KNOWN` instead of
`FAIL` and are listed in [KNOWN_FAILURES.md](KNOWN_FAILURES.md). Any `FAIL` line is new.

## Why the original executable and regenerated outputs are not distributed

`HOCKEY.EXE` and the game data are EA's copyrighted property. The golden datasets are
captured outputs of that executable and are therefore derivative of it. Distributing either
from this repository would redistribute EA copyrighted material, so the project keeps them
local and does not ship or maintain them. The port itself ships none of it: at runtime it
reads your own game files, and in a clean checkout it renders with coloured placeholders.
