# Full gate of 4 December 2026, declared before it runs

Written on 4 December 2026, before the run. The [3 December run](gate-20261203-final.md) and its later rows stay in the record as they are.

* **One run only.** The full gate runs once, from a fresh clone of the commit that adds this file, with `bash scripts/gate.sh`. The demo check, `bash scripts/demo.sh --check`, runs once on the same commit after the gate. Both outputs are saved in full.
* **Host load rule.** The gate starts only when 3 or fewer guests are active on the PC, read with `qvm list`. T7 runs inside the PC's timing lock, and the guest count is read again once the lock is taken. If more than 3 guests are active then, T7 waits outside the lock. The active guest count on the PC is logged every 5 minutes for the whole run, and the start count is printed beside every time figure.
* **Exclusion rule.** A row is left out of the totals only if the PC owner starts a game or another program on the PC while that row runs, or if the PC stops the run for lack of memory. Nothing else excludes a row. A slow or failed result is never a reason. A left out row is shown in full in the record, marked with the reason, and only that row runs again on the same commit.
* **Same pass rule.** The [pass rule](../tests/target/load/README.md#pass-rule) is unchanged: 0 late trips and 0 late acknowledgements, with 10 ms and 8 ms limits.
* **Every result is kept.** The T7 batch goes into the [table of every T7 run](tests-trip-delay-runs.md). The README headline stays the total across all counted runs. If the gate is red, it stays red and the README says so.
