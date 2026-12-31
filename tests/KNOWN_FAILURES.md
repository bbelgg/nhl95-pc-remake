# Known test failures

None at the moment (since 2026-12-31).

A test that fails for a known reason, and cannot be put right yet, gets an entry
in `KNOWN_FAILURES` in `tests/run_tests.gd` (matched by the start of its message)
and a line here that says why. The runner then reports it as `KNOWN`, not `FAIL`,
so `failures: 0` means "nothing new broke". When you fix one, delete its entry
from both places.

Every entry of the test plan starts from the same state: the match settings of a
first start and a fixed seed for the engine's random numbers (`_fresh_state` in
`tests/run_tests.gd`). A test that passes or fails from run to run is therefore a
bug in the test or in the game, and does not belong on the list.
