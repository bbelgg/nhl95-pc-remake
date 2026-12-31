# NHL Hockey 95 — Code-Grounded Knowledge Base

> **Archived snapshot (November 2026).** File and line references are from before
> the restructuring (see `docs/ARCHITECTURE.md` for the current layout: for
> example `AI.gd` handlers now live in `AIPuck.gd`, `AIGoalie.gd`, `AIFaceoff.gd`
> and `AIOfficials.gd`). The behaviour it describes is unchanged.

Investigation snapshot plus the implemented release-timed dump puck (section H).
Commit `6043e6b` (manual goalie) is the gameplay baseline; the dump work is
uncommitted on top of it.

Conventions: `0x10 / 0x20 / 0x40` are control-byte button bits. This document
uses **Genesis-logical names** `B = 0x10`, `C = 0x20`, `A = 0x40` (the naming
used by the manual-goalie code/tests and by the task brief). The older
`Controls.gd` / `Sim.gd` comments label the same wires `A = 0x10, B = 0x20,
C = 0x40` (PC-physical labels). The wires are identical; only the letters
differ. When in doubt, read the hex bit.

## A. Project overview

- Engine: Godot 4.6, GL Compatibility renderer (`project.godot:20,204-208`).
  Main scene `res://view/App.tscn` (`project.godot:19`); viewport 384x216,
  widescreen match view 384x184 + 32px HUD (`view/Main.gd:21-33`).
- Reimplementation of EA Sports NHL Hockey DOS 1994, ported from the
  disassembly under `assets/original_gamefiles` (`project.godot:18`,
  `view/Main.gd:6-7`). Fixed-point sim conventions are kept (see B/E).
- Key directories:
  - `sim/` — authoritative simulation: `Sim.gd` (state, step loop, physics,
    skating, camera, control dispatch), `PuckLogic.gd` (carry/pickup/pass/
    shot/check/hook), `AI.gd` (state handlers incl. goalie), `Rules.gd`
    (stoppages, faceoffs, clock, goals), `Lines.gd` (lines, changes, energy),
    `Entity.gd` / `Team.gd` (state), `Anim.gd` + `data/Tables.gd` (+
    `data/tables.json`) (animations, vectors, targets), `Controls.gd`
    (input sampling), `MatchSetup.gd`, `Scoreboard.gd`, `InfoPanel.gd`,
    `Crowd.gd`, `Ceremonies.gd`, `Replay*.gd`, `Highlight*.gd`, misc
    (League, SaveGame, Speech, ...).
  - `view/` — rendering + match loop: `Main.gd` (60 Hz step, draw, HUD,
    pause/replay/highlight, hotkeys), `Hud.gd`, `PanelView.gd`, `VcrView.gd`.
  - `loaders/`, `autoload/GameFiles.gd`, `data/` — original asset loading
    (sprite banks, rink, palettes, databases, sound).
  - `frontend/`, `ui/` — menus/front end; `native/` — reference notes;
    `tests/` — `run_tests.gd` (full suite) + `stats.gd` (tuning soak).
- Important files for this study: `sim/Controls.gd` (all 48 lines),
  `sim/Sim.gd:942-1134` (`control_player`, manual-goalie machine, skating),
  `sim/PuckLogic.gd:12-63,614-734,843-971` (puck update, spin, pass, shot),
  `sim/Entity.gd:48-135` (puck/authoritative fields), `sim/AI.gd:905-985,
  1648-1710` (line-change dump-in, goalie dive/save), `view/Main.gd:102-108,
  307-308,741-768` (manual-goalie enable, step-in, puck/shadow draw),
  `project.godot:34-202` (input map), `tests/run_tests.gd:158-206,284-657`
  (shot path, manual-goalie incl. with-puck no-ops).

## B. Runtime architecture

- Startup: `view/Main.gd:_ready` (`view/Main.gd:102-220`) reads settings,
  enables manual goalie from env (`NHL_MANUAL_GOALIE != "0"`,
  `view/Main.gd:106`), loads assets/teams, `assign_users`, optional anthem
  (`Ceremonies.begin_anthem`), optional fast-forward (`NHL_FAST_STEPS`).
- Match init: `Sim._init` (`sim/Sim.gd:279-324`) builds 17 entities (12 players,
  2 nets, puck, shadow, referee), then `new_game` → `MatchSetup.reset_game_state`
  → `MatchSetup.start_match` (or anthem first). `set_teams` loads DB rosters
  (`sim/Sim.gd:475-492`).
- Per-frame: `Main._physics_process` (`view/Main.gd:276-361`) accumulates 100 Hz
  ticks, handles pause/replay/hotkeys, then `controls.step()` →
  `sim.step(c0, c1, pressed0, pressed1)` → `message_frame`, view update, SFX/
  music, intermission/end handling.
- Per-step: `Sim.step` (`sim/Sim.gd:694-728`) → `run_sim_step`
  (`sim/Sim.gd:758-764`): clock (`Rules.game_clock_tick`), rules
  (`Rules.sim_game_state`), players (`sim_update_players`), camera; then
  `replay.record`, `Scoreboard.frame`, end-of-period flow.
- `sim_update_players` order (`sim/Sim.gd:780-844`): blocked-controls decision,
  `update_puck_distances`, per entity: `Anim.advance` → timers → `integrate`
  (friction/gravity/move) → `control_player` (users only) → `AI.dispatch`
  (non-NONE states) → `clamp_goalie_to_crease` → `move_entity` (boards/nets/
  neighbours, draw-order) → hit-strength decay; finally carrier puck clamps.
- Input → action: `Controls.step` samples Godot actions into control bytes
  (see C); `sim_update_players` computes `buttons_changed`, stashes
  `scratch_a/b/ac` (`sim/Sim.gd:910-915`), calls `control_player(e, player)`
  (`sim/Sim.gd:950-1069`), which branches on carrier/possession/button/line
  slot into pass/shot/line-change/skate/hook/dive/save/switch paths.
- Movement/physics/animation: `apply_skating` / `skating_turn` /
  `skating_accelerate` / `stop_skating` / `brake` / `goalie_move`
  (`sim/Sim.gd:1174-1388`); `integrate` + `move_entity` → `collide_boards` /
  `collide_corner` / `bounce_off_boards` / `collide_net` / `collide_neighbours`
  (`sim/Sim.gd:1439-1859`); `Anim.advance` (`sim/Anim.gd:46-94`).
- Sim → rendering: `Main._scene` / `_view_origin` / `_update_view`
  (`view/Main.gd:712-798`); world mapping `sx = xi + 192`,
  `sy = 320 - yi - (zi*3)/2` (`view/Main.gd:769-770`); puck z-order and shadow
  rules (`view/Main.gd:741-768`). View only honors `e.frame` + mirror/team;
  spin is baked into `frame` by the sim (see E).

## C. Controls

### C.1 Logical vs physical (verify in `project.godot`, `sim/Controls.gd`)

- Control byte (`sim/Controls.gd:2-6`): bits 0-3 direction (0 up … 7 up-left,
  8 none, 9 stop), `0x10` logical B, `0x20` logical C, `0x40` logical A
  (= both, i.e. Genesis-style chord). `Controls.read` (`sim/Controls.gd:14-33`):
  `a and b` or `c` → `0x40`; elif `a` → `0x10`; elif `b` → `0x20`.
- Physical P1 (`project.godot:36-81`): arrows + `X` (keycode 88, joypad button 0)
  → bit `0x10`; `C` (67, button 1) → `0x20`; `Z` (90, button 2) → `0x40`.
  P2 (`project.godot:82-127`): `I/K/J/L` + `U` (85, pad1-button 0) → `0x10`;
  `O` (79) → `0x20`; `P` (80) → `0x40`. Plus pause/replay/names/sfx/music/line/
  pull-goalie actions (`project.godot:128-202`).
- How to verify: open `project.godot` `[input]` section, or
  `InputMap.action_get_events("p1_a")` etc. in a running game; sim-level tests
  bypass Godot input and pass control bytes directly to `sim.step`.
- Naming caveat (confirmed): older comments (`sim/Controls.gd:6`,
  `sim/Sim.gd:692,942-949`) call the same bits A/B/C = `0x10/0x20/0x40`;
  manual-goalie code/tests (`sim/Sim.gd:44-46,1088-1134`,
  `tests/run_tests.gd:284-286,395-412`) call them B/C/A. Behavior below is
  stated in Genesis-logical B/C/A (= bits `0x10/0x20/0x40`).

### C.2 Pressed / held / released

- `Controls.step` (`sim/Controls.gd:36-48`): resamples physical input every 3rd
  sim step (`step_in_sample` cycle, 20 Hz sampling of a 100 Hz timer concept);
  per player returns pressed-edge `buttons & ~prev_buttons` alongside the held
  sample. `Main` passes `[control, pressed]` into `sim.step`
  (`view/Main.gd:307-308`).
- In-sim: `sim_update_players` keeps `buttons_prev[2]` per user and
  `buttons_changed = (control & 0x70) ^ buttons_prev`
  (`sim/Sim.gd:815-823`); `_read_control_scratch` sets `scratch_a` = control,
  `scratch_b` = changed-and-down buttons, `scratch_ac` low = changed
  (`sim/Sim.gd:912-915`). `control_player` tests `scratch_b & 0x10/0x20/0x40`
  as press edges, `scratch_a & 0x10` as held (`sim/Sim.gd:1109`).
- Pass (`PuckLogic.pass_button`, `sim/PuckLogic.gd:656-665`): B press arms
  `action_pass`; B release (or held direction) fires `do_pass`. Shot
  (`PuckLogic.shot_control`, `sim/PuckLogic.gd:859-882`): C press starts wind-up
  (`start_shot`); release/jump-to-release logic per skill/frame.
- Manual-goalie B machine (`sim/Sim.gd:1088-1134`): B press arms per-slot hold
  (`b_slot/b_hold`); 17 held steps (`MANUAL_GOALIE_HOLD`, `sim/Sim.gd:46`)
  takes the goalie; short release switches (`switch_to_nearest`); release after
  long hold stays on goalie; B press on goalie only arms (no instant switch).

### C.3 Possession-dependent behavior (`control_player`, `sim/Sim.gd:950-1069`)

Carrier (`puck_carrier == e.slot`):
- B press (`0x10`): arm pass — `pending_dir = facing & 7`, `action_pass = true`
  (`sim/Sim.gd:1007-1011`); subsequent steps run `pass_button` → `do_pass`.
  Applies to goalie carriers too (goalie clear path in `do_pass`).
- C (`0x20`): skater → `start_shot` (`sim/Sim.gd:1019-1021`); goalie carrier with
  manual goalie → skates instead, never shoots (`sim/Sim.gd:1015-1018`); with
  manual goalie off the goalie carrier also returns without shooting.
- A (`0x40`): skater → line-change prompt (`sim/Sim.gd:1012-1014`); goalie
  carrier + manual on → prompt suppressed, skates (`sim/Sim.gd:1012,1015-1018`).
- `action_pass` / `action_shot` in-flight steps run before new presses
  (`sim/Sim.gd:1001-1006`).

Without puck (and not blocked):
- A (`0x40`): skater → hook (`sim/Sim.gd:1026-1031`); manual goalie on the goalie
  → `AI.goalie_dive` (`sim/Sim.gd:1027-1029`).
- B (`0x10`): switch to nearest / lunge (`sim/Sim.gd:1032-1037`, `switch_to_nearest`
  at `sim/Sim.gd:1394-1421`, lunge anim `0x589` in `PuckLogic.lunge_for_puck`);
  with manual on, B press only arms the hold (`apply_skating` + return,
  `sim/Sim.gd:1033-1035`), release/hold handled by `_manual_goalie_step`.
- Goalie without puck: C (`0x20`) + manual on → `AI.goalie_save`
  (`sim/Sim.gd:1039-1041`); otherwise goalie skates (`goalie_move`).
- Pass-target / one-timer / body-check branches (`sim/Sim.gd:1045-1069`).

### C.4 Goalie takeover and return (manual goalie, `opt_manual_goalie`)

- Off by default in `Sim`; enabled in real games unless `NHL_MANUAL_GOALIE=0`
  (`sim/Sim.gd:44-46`, `view/Main.gd:104-106`). Headless tests set it explicitly
  (`tests/run_tests.gd:305`).
- Long B (17 steps) takes `teams[ti].goalie_slot`, resets its state to GOALIE
  (`sim/Sim.gd:1114-1127`); short B release switches back to a skater
  (`sim/Sim.gd:1128-1131`); release after long hold stays (`tests/run_tests.gd:
  358-374`). Movement routes through `goalie_move` with a manual-only accel ramp
  (`_manual_div`, `sim/Sim.gd:1076-1086`); verified by movement/tap/accel/release/
  reversal/bounds tests (`tests/run_tests.gd:413-629`).

### C.5 Dump puck (implemented; was: no user-invoked dump existed)

- A carrier's short A tap now dumps NHL94-style (section H). B with puck still
  arms/throws a pass (`sim/PuckLogic.gd:656-734`); C with puck shoots (skaters)
  or skates (goalie carriers, never shoots); a long A hold keeps the
  line-change prompt. Without the puck A still hooks (skaters) or dives
  (manual goalie); F1–F4 stay immediate; B/C are untouched.
- The only other “dumps the puck in” code is the AI line-change routine
  (`sim/AI.gd:905-930`, see D); it is not bound to any button.
- The pre-dump tree had no `dump_puck`/dump action/state/anim symbol; the new
  symbols are `PuckLogic.dump_puck`/`saucer_target` and the `Sim` A-hold state
  (`DUMP_HOLD`, `a_hold`/`a_slot`, `_prompt_tap_release`).

## D. Player and goalie mechanics

- Skating: `apply_skating` (`sim/Sim.gd:1174-1244`, glide/turn/backwards logic),
  `skating_turn` (`sim/Sim.gd:1250-1286`), `skating_accelerate`
  (`sim/Sim.gd:1296-1340`, skill/weight/stamina/energy cap via
  `Tables.max_speed_sq`, fatigue), `stop_skating`/`brake`
  (`sim/Sim.gd:1342-1367`), `goalie_move` (`sim/Sim.gd:1370-1388`, one-step
  turns, goalie anims, `GOALIE_GET_PUCK` puck-seeking override).
- Action/anim state: `Entity.anim/anim_pos/anim_hold/frame/frame_wait`
  (`sim/Entity.gd:73-76,54,82`); `Anim.set_animation` resets pos/hold
  (`sim/Anim.gd:36-40`); `Anim.advance` steps lists, clears `F_BUSY`/`F2_TURNING`
  at end (`sim/Anim.gd:46-94`). Busy players can still switch on B or aim a
  one-timer (`sim/Sim.gd:980-996`). Shot wind-up is not busy; release sets busy
  (`sim/PuckLogic.gd:843-897`).
- Manual goalie paths: takeover/release machine (`sim/Sim.gd:1093-1134`); save =
  `AI.goalie_save` (save-side selection, `Tables.goalie_save_anims`,
  `sim/AI.gd:1663-1710`); dive = `AI.goalie_dive` (loose-puck dive anim `0x181`,
  `sim/AI.gd:1648-1655`); movement = `goalie_move` via `_manual_div` ramp
  (`sim/Sim.gd:1076-1086`). With-puck C/A are safe no-ops that keep the goalie
  (`tests/run_tests.gd:633-657`; C skips the prompt via `sim/Sim.gd:1012`, A
  arms a pass like any carrier).
- AI goalie paths (`sim/AI.gd`): with-puck cover vs pass-out
  (`AI.goalie_get_puck`/pass logic ~`sim/AI.gd:1528-1544` per reference
  investigation), loose-puck dive/poke, `GOALIE_GET_PUCK` rim criteria; AI skater
  shooting `consider_shot` → `desperation_shot` → `SHOOT` (`sim/AI.gd:905-985`),
  `offense_decision` (`sim/AI.gd:937-977`), `SHOOT` wind-up (`shoot` state).
- Key flags/vars: `F_USER`, `F_BUSY`, `F2_TURNING`, `F2_LINE_CHANGE`,
  `F2_UNSELECTABLE`, `F_BACKWARDS` (`sim/Entity.gd`); `puck_carrier`,
  `pass_target`, `shot_power`, `pending_dir`, `action_pass/action_shot`,
  `one_timer`, `breakaway`, `shot_in_flight` (`sim/Sim.gd:39,111,173-198`);
  `user1_slot/user2_slot`, `buttons_prev`, `b_hold/b_slot`, `skate_hold/slot/dir`.

## E. Puck mechanics

- Authoritative state (`sim/Entity.gd:48-53,122-127`): `x/y/z` 16.16,
  `vx/vy/vz` 16-bit, `pos += 16 * v` per step (`STEP_DT`, `sim/Sim.gd:13`);
  `xi/yi/zi` are the integer words. Rink: half-width 160, half-height 264,
  goal lines ±232, nets ±236 (`sim/Sim.gd:15-20`).
- Integration (`sim/Sim.gd:872-908`): grounded (`zi == 0`) friction
  `v -= v>>shift` (shift 6; 9 if flag bit 0), min ±1, skater clamp
  `MAX_SPEED`; `x += 16*vx`, `y += 16*vy`; air: no xy friction;
  `vz -= GRAVITY` (96), `z += 16*vz`, ground bounce `vz = -vz>>1` + bounce SFX.
- Height: full `z/vz` model. Gated pickups: `zi > 0x10` unplayable
  (`sim/PuckLogic.gd:175-176`); skater catch needs `zi <= 5, vz <= 0x200`
  (`sim/PuckLogic.gd:243-254`); stick-blade path needs `zi < 8`
  (`sim/PuckLogic.gd:267-280`); over-glass (`zi > 0x1d`, or `> 0x12` low-end)
  → out of play + frozen infraction (`sim/Sim.gd:1553-1584`); over-net
  (`zi > 0xd`) skip/roof (`sim/Sim.gd:1659-1677`). Carried puck eases to the
  stick blade and inherits carrier velocity (`sim/PuckLogic.gd:22-32`).
- Spin (presentation-only, confirmed): stored in `Entity.spin`
  (`sim/Entity.gd:131-135`: low byte of heading high word; bit 1 direction,
  bit 2 frame-half, bit 4 flat). Set by `PuckLogic.puck_spin`
  (`sim/PuckLogic.gd:614-621`: rolling anim `0x239` unless nearly stopped) and
  `puck_flat` (`sim/PuckLogic.gd:623-628`: flat-disc dirs); called on hard
  board bounces (`sim/Sim.gd:1629-1631`), post/crossbar (`sim/Sim.gd:1724`),
  player bounces (`sim/PuckLogic.gd:459,488,610`), and slow-puck settle
  (`sim/PuckLogic.gd:60-62`). Consumed only by `Anim.advance` direction
  indexing (`sim/Anim.gd:51-60`); the view draws whatever `e.frame` results
  (`view/Main.gd:773-784`). No angular velocity; spin never affects physics.
- Shots (`sim/PuckLogic.gd:843-971`): `start_shot` aims at net middle;
  `shot_control` aims with held direction, grows power, fakes on A/C early,
  releases at frame `0xe`; `do_shot` always targets the goal line
  (`goal_y = ±0xe8`, `shot_targets` x/z by `pending_dir`), speed
  `k = shot_power * 0x3b`, lift only via target height `az` (capped `0x1800`).
  Sets `shot_in_flight`, `last_shooter`.
- Passes (`sim/PuckLogic.gd:653-835`): aimed (`pending_dir`) receiver search or
  blind pass at `shot_power = pass_skill*4 + 0xa0`, `vz = random(0x1000)`;
  direct (`pass_to_entity`: soft, `vz = 0`) vs led (`pass_lead`: intercept
  solver, `vz` flight byte, pickup timer); goalie clear reflected up-ice
  (`sim/PuckLogic.gd:713-727`). No low long-range dump tuning exists.
- Collisions: boards `bounce_off_boards` — puck keeps 1/4 normal, tangent loses
  `1/64 + 1/128`, hard hits (`vn < -0x3ff`) pop up (`vz = -random(0x800)`) +
  spin + SFX (`sim/Sim.gd:1621-1651`); nets (`sim/Sim.gd:1658-1736` incl. posts
  deflect + spin); players (`puck_player_interaction` → `goalie_save` /
  `puck_hits_player` / `attach_puck_to_stick`, `sim/PuckLogic.gd:203-295`);
  carrier drag clamps (`sim/Sim.gd:839-844`); frozen-puck / icing / offside in
  `puck_update` (`sim/PuckLogic.gd:12-63`).

## F. Testing and development workflow

- Full suite (require zero failures):
  `godot --path . --headless --script tests/run_tests.gd`
- Organization: `tests/run_tests.gd` — boot/faceoff/skate/shot/period/penalty/
  2-user/soak (lines ~37-282), `manual_goalie_tests` (~302-657), asset tests vs
  original files, golden RNG/audio/physics/AI/database/stats suites
  (physics incl. `puck_spin`/boards/pickup/shoot cases; AI groups incl. goalie/
  puck/controls); `tests/stats.gd` — CPU-vs-CPU tuning soak (no asserts).
- Caveats (source/test-backed): sim tests pass control bytes directly (no Godot
  input); manual-goalie tests require `opt_manual_goalie = true` while default
  `Sim` leaves it off; asset tests need `assets/original_gamefiles` or
  `NHL_GAME_DIR`; replay/golden comparisons are camera/state-sensitive;
  `Main` envs (`NHL_HOME/AWAY/USER1/USER2/FAST_STEPS/ANTHEM/SOUND/...`) affect
  only the view harness, not the sim.

## G. NHL94 reference

- Location: `nhl94genslab`, a separate project that is not here. Entry point:
  `94asm/NHL94_Knowledge_Base.md` (input dispatch ~`:307-325`, pass/shot
  ~`:333-335`, shared physics steps 9-12 ~`:233-242`, puck assignment
  ~`:254-276`). Follow into `94asm/NHL94_annotated.lst` (`LST:`),
...[truncated 5386 chars]

## H. Release-timed dump puck (implemented, uncommitted)

Genesis-logical buttons throughout (`A = 0x40`). Verified NHL94 behavior is
quoted as such; everything else is the NHL95 adaptation.

### H.1 A-button state machine (`sim/Sim.gd`)

- Press edge with the puck still opens the line prompt at once
  (`Lines.request_line_change_button`, timing/cycling untouched: first offer
  immediately, next offer every `0x3c` steps, blink every `0xc`) and now also
  arms a per-user hold (`a_slot[t] = slot`, `a_hold[t] = 1`) — but only in
  live play (`not play_stopped and not controls_blocked`). Presses while
  stopped/blocked, stoppage prompts, and F1–F4 flows never arm, so they keep
  the legacy release-selects behavior.
- Threshold `DUMP_HOLD = 15` steps mirrors NHL94's ~15-frame A-hold for the
  line box (`engine/inputx.py: A_HOLD_LINE_FRAMES`, cf. `MANUAL_GOALIE_HOLD
  = 17`); it sits well below the first selector advance (60 steps), so taps
  can never advance the offer.
- While the prompt is open (`F2_LINE_CHANGE` branch) a held armed hold counts
  up (capped at the threshold); a stoppage/blocked/penalty state mid-hold
  taints it (`a_hold = -1`, never recovers).
- Release routing (`_prompt_tap_release`, release edge = changed-but-not-held):
  armed + short + untainted → cancel the prompt (clear `F2_LINE_CHANGE`, team
  UI flag, `lc_show`) and dump — but only still carrying, live, unblocked,
  no penalty shot. Armed + tainted, or possession lost, or blocked →
  cancel with no dump. Armed + long (untainted) → fall through to the
  existing `line_change_bench_step`, which selects the displayed line
  exactly once and never dumps. Unarmed releases select as before.
- No dump fires on the press, while held, without the puck, or on penalty
  shots. Explicit line resolutions (`request_line_change`,
  `cpu_line_change_select`) and the select/faceoff/penalty/non-user/
  blocked/without-puck paths disarm, so stale holds cannot fire later.
- Goalie carriers now open the prompt too (the old manual-goalie
  suppression is gone); without the puck nothing changed (skater hooks,
  manual-goalie dives on press edge; B/C paths byte-identical).

### H.2 Dump launch (`sim/PuckLogic.gd: dump_puck`, `saucer_target`)

- Verified NHL94 shape (`Pass_ChooseTargetSpot` + `Pass_LaunchSaucerPass`,
  `engine/passing.py`): zone-picked target tables by facing in the
  attacking-top frame, `rand($A)` jitter per axis, target-x clamp, flight
  word, `vz = isqrt(12t)`, `v = dist/(vz/3)` by signed divide, puck spin,
  shared dopass tail, no designated receiver.
- Tables ported literally (rink units match the NHL95 rink 160x264):
  own-zone `(±0x74, 0xc2)` by facing half, attack `(-5, 0xab)`, goalie
  centre-ice table (all `t2 = -9`), deep corner (`|y| >= 0x8a`, `|x| <= 0x37`
  → `t2 = 0x103`), skater x-clamp `0x3c` (goalies skip it), flights
  `0x12` attack/goalie vs `0x3a` own-zone; zone gate is NHL95
  `BLUE_LINE_Y` (78) instead of NHL94's `$58`.
- Literal constants are meaningful here because the units match: 16.16
  positions, 16-bit velocities, `pos += 16*v` per step, gravity `6*16` per
  step on both sides (NHL94 NTSC runs `d4 = 17` vs NHL95 `16`, ~6% rate
  difference, inside gameplay tolerance; PAL `22` not modeled).
- Kept dopass tail: fore/backhand pass-release art (`0x389`/`0x3c1` — NHL94
  uses its pass release art here too, so no new artwork), `F_BUSY`
  follow-through, `timer_c = 0x10`, `last_passer`, `pass_target = -1`,
  lifted-pass sfx, goalie up-ice `vy` reflection. No receiver, no control
  handoff (user keeps the goalie), no `shot_in_flight`/`action_shot`.

### H.3 Measured trajectories (rink units; `vz` is post-step, i.e. launch − 96)

- Own-zone skater: `vz` 6657, range ~347, apex `zi` ~57 (far + high).
- Attack-zone skater: `vz` 3666, range ~63, apex ~17 (short + low).
- Goalie: `vz` 3666, range ~193, apex ~18 (low + long, toward centre ice).
- All peaks stay below over-glass (`0x1d`); flight, bounce, friction,
  collisions, pickup gating and settling reuse the existing sim (no parallel
  integrator); nothing becomes a pass or shot.

### H.4 Rotation and animation

- NHL94 starts every saucer spinning (`puckflip`); NHL95's `puck_spin` has a
  slow/negative-velocity flat gate that would ground sideways dumps, so the
  dump sets the same presentation-only spin bus (`(spin ^ (vz & 1)) & 3`)
  and the looping rolling art `0x239` unconditionally. `Anim.advance`
  direction indexing and the view draw it; physics never reads spin.
  Ordinary passes/shots keep the legacy gated visuals.
- No dedicated dump animation exists on either side; the pass-release art
  fires at launch (on release, so no premature pass can escape).

### H.5 Tests (`tests/run_tests.gd: dump_puck_tests`, 13 groups, 16 required items)

- Tap/hold/release state placement (dump on release only, no line switch),
  14-vs-15-step threshold boundary, long-hold select without dump, full
  4-line cycle `[1,2,3,0,1]` + wrap + release-selects-shown, goalie tap
  (exact short-flight `vz`) and hold, hook/dive without puck, immediate
  F1–F4 with/without puck, B/C + targeted-pass/receiver + real-shot
  (`shot_in_flight`) preservation, zone/carrier trajectory bands + landing +
  rolling visuals, and interruption quiet (possession loss, stoppage,
  taint-across-resume, B co-hold, forced takeover).
- Golden refresh: the 11 `sim_steps` replays whose short A-taps the original
  turned into line changes now dump/cancel instead — `ai_runs` cases
  9,26,66,102,103,121,123,126 and `ai_steps` cases 89,126,394. Only their
  compared end-states were regenerated with the harness's own getters
  (inputs untouched; every other case byte-identical). The harness also
  resets the new `a_hold`/`a_slot` per recorded world (test isolation,
  like `seed`).
- Full suite (`godot --path . --headless --script tests/run_tests.gd`):
  zero failures.

### H.6 Deliberate deviations and open points

- The prompt still opens on the press (brief flash on taps) and a short
  release cancels it: this preserves the recorded press timing all press
  goldens pin down. A delayed-open variant was prototyped and rejected
  (25 golden failures vs 11, same required release behavior).
- Presses initiated while stopped/blocked keep legacy select (the dump
  cannot exist there; stoppage line-change UX preserved); only holds armed
  live cancel on release. Taint (stoppage mid-hold) always cancels.
- Goalie flight is always the short word in live play (reference audit
  note); the deep-corner rule applies to skaters only, as in the reference.
- Not manually playtested with real input (no scripted-input path exists);
  automated coverage above plus a graphical boot/render smoke test only.
  Interactive scenarios (tap/hold/cycle dumps, goalie, boards/pickup play)
  remain for the user.
## I. Assisted manual goalie (implemented, uncommitted; automated-only verification)

Applies to `sim/Sim.gd` (assisted/manual mode machine, takeover arming, B-machine
carrier guard) and `sim/AI.gd` (`goalie_arc_target` / `goalie_face_puck` shared
helpers, behavior-identical extraction proven by the unchanged golden suites).

- Takeover (auto-take on goalie possession, long-B takeover) arms assisted path
  mode; B with the puck can no longer yank control off the carrier. Covered by
  `goalie_takeover_tests` (straddle, tap-pass, clear handoff).
- Assisted mode reuses the AI arc geometry (anchor ± 0x18 segment, arc depth
  under held directions, puck-driven facing) with strictly human west-east;
  UP/DOWN or endpoint LEFT/RIGHT holds of 50 sim steps (~0.5 s at 100 steps/s)
  release to fully manual movement; with no directional input the assisted
  goalie holds position inside the fixed home box around the own goal
  (stranded outside it glides back); in fully manual mode releasing all input
  glides back and re-arms assisted.
  Covered by `goalie_assist_tests` (19 groups: lateral both zones, post
  orientation, exact 50-step thresholds, endpoint exactness/beyond, timer
  resets, release settling, manual freedom, return + cross-zone return,
  zone crossing, idle stationary + puck swings, taps without crossing,
  outside-box glide home, AI-unaffected).
- Full suite (`godot --path . --headless --script tests/run_tests.gd`):
  zero failures.

### I.1 Explicitly NOT gameplay-verified (do not describe as verified)

- **Endpoint override passes automated tests but remains unverified in
  interactive gameplay.** The 50-step endpoint hold was proven with scripted
  per-step inputs; whether a human can reach and dwell at an endpoint through
  real input sampling (20 Hz controller sampling over 100 Hz sim steps) and
  feel the transition has not been confirmed on a physical monitor.
- **Automatic return also remains unverified in interactive gameplay.** The
  smooth-glide/no-snap/no-cycle properties hold headlessly; the feel of the
  return (pace, arrival detection while skating live) needs a human check.

## J. Release-ordered B/C puck actions (implemented, uncommitted, opt-in)

Genesis-logical buttons (`B = 0x10` pass, `C = 0x20` shot, `A = 0x40` cancel).
Off by default; enable with `NHL_BC_RELEASE=1`
(`NHL_BC_RELEASE=1 godot --path .`; add `NHL_SHOW_INTRO=1` if you also want
the intro), which sets
`Sim.opt_bc_release` (`view/Main.gd`, same pattern as `NHL_MANUAL_GOALIE`).
Headless tests set the flag directly. With it off, B/C/A behave exactly as
before (pinned by `bc_release_tests`: legacy B arm/fire, C wind-up auto-release
at frame `0xe`, immediate A prompt).

### State machine (`Sim._bc_carrier`, per user side, skater carriers only)

- State: `bc_active` (pending), `bc_last` (most recent release: pass/shot),
  `bc_cancel` (A latched), `bc_slot` (arming carrier). B/C held state is read
  live from the control byte; no extra timers. Goalie carriers keep legacy B/C.
- Arm on any B/C press edge (facing aim, power `0xf`, B-switch disarmed);
  never while stopped/blocked (those steps stay legacy).
- Every B/C release edge refreshes the candidate even when it cannot execute.
  Final release (neither held) executes it via the existing `do_pass`/`do_shot`
  unless cancelled (latched, or A held). Simultaneous B+C releases tiebreak to
  the shot; a same-step A press wins (cancel is the safe action).
- A press with no pending falls through to the legacy dump/line-change path;
  a same-step A+C chord with no B yields to it (legacy line order). A press
  while pending latches cancellation and suppresses the prompt (sticky: later
  A release revives nothing). A held from before (no prompt, e.g. lines off)
  cancels at the final release. A-first with an opened prompt locks B/C out
  until it resolves (legacy dump/select, never a pass/shot).
- Wind-up: C-held shows the shot pose; power grows +1/step capped at
  the measured legacy max `0x1f`; release jumps to frame `0xe` for a clean
  follow-through. B-held shows the pass art (by pending direction, never the
  shot pose). While pending, directional input only aims (`pending_dir`): it
  never skates, turns, or brakes the carrier, who holds facing and glides on
  the existing friction. Cancel/invalidation restores the neutral glide pose.
- Invalidation (top of `control_player`): carrier/control changed, play
  stopped/blocked, faceoff setup/wait, prompt opened, busy, user flag lost.
  Stale gestures can never fire late; mode survives only across live,
  focused, carrying steps.
- Deliberate micro-deviations from legacy: C-arm aims at facing (never the
  out-of-range aim slot 8); A+C-no-B yields to the prompt instead of starting
  a windup. B-switch arming is reset when a carrier gesture starts.

### Tests

`bc_release_tests` (20 groups): taps, holds, all chord orders incl. the
re-press example, sticky and chord cancellation, A preservation (tap/hold/
first), skating during wind-up, exactly-once settling, interruptions
(loss/control/stoppage), disabled-legacy parity, and goalie exclusion.
Full suite (`godot --path . --headless --script tests/run_tests.gd`):
zero failures.

### Held wind-up pause/resume (NHL_BC_RELEASE only; legacy untouched)

- Slapshot sequence (`0x3f9`, pairs 99,98,97,96,97,98,99,100 then end): the
  stick-back apex is frame 96 at `anim_pos 0x6`; legacy fires at `0xe`
  (frame 100, contact) via `shot_control` and the sequence ends right after.
  Pass art (`0x389`/`0x3c1`, pairs 99,100,101) is only 3 frames; its middle
  frame at pos 2 is the held pose (the release art replays fully at launch).
- While C is held, the pose climbs naturally through `Anim.advance` to `0x6`
  and pauses there (`anim_hold` graft); power still grows +1/step capped at
  the measured legacy max `0x1f`. No skating runs while pending (direction
  only feeds `pending_dir`), so nothing disturbs the pose; the handler only
  establishes it on transitions, never restarting a showing pose.
- B-held shows the pass art (by pending direction, never the shot pose).
  C-dominant chords show the shot pose; releasing C mid-chord hands the pass
  pose back. Cancel/invalidation restores neutral glide.
- Final release jumps to frame `0xe` (+forced frame update) and fires
  `do_shot` directly, so contact + follow-through play out exactly like
  legacy; final pass release calls `do_pass` then resumes at pos 2.
  `bc_release_tests` pins apex/middle holds, pose distinctness, busy
  follow-through, receiver reception, and frozen-cancel cleanliness.

### Held wind-up movement (NHL_BC_RELEASE only)

- While a B/C gesture is pending, directional input never moves the carrier:
  no acceleration, turning, or braking; facing is held and the skater glides
  on the existing friction exactly like ordinary coasting (verified identical
  displacement/velocity decay over 60-step windows, B and C alike, with or
  without held input). Directions only set `pending_dir`, which `do_pass`
  (receiver search/launch) and `do_shot` (`shot_targets`) read at release —
  e.g. C+RIGHT while facing UP shoots toward +x without turning.
- From a stop a held directional wind-up stays put; a slow skater is never
  boosted. Cancel/final-release paths skate at full rate immediately.
  Legacy (flag off), goalies (own path), AI, referee, and ordinary skating are
  untouched. `bc_windup_speed_tests` pins opponents out of every measurement
  (AI body checks otherwise contaminate overlapping 60-step windows) and
  compares paired scenarios instead of exact ratios.
