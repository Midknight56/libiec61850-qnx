# Final gate, declared before it runs

Written on 3 December 2026, after [the cause of the late acknowledgements](t7-late-ack-cause.md) was found and written down.

* **One run only.** The final full gate runs once, at the commit that adds this file. It runs from a fresh clone with `bash scripts/gate.sh`.
* **Quiet PC.** It starts only when 3 or fewer guests are active on the PC. T7 runs inside the PC's timing lock, so no other timing run shares the PC while it runs. The room is checked again once the lock is taken.
* **Same rules.** The [pass rule](../tests/target/load/README.md#pass-rule) is unchanged: 0 late trips and 0 late acknowledgements, with 10 ms and 8 ms limits.
* **Every result is kept.** Its T7 batch goes into the [table of every T7 run](tests-trip-delay-runs.md), and the headline stays the total across all runs. If the gate is red, it stays red and the README says so.
