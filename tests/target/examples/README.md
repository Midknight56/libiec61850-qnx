# T4 example inventory

The pinned libiec61850 source defines 48 example programs. The default build
includes 39. The logging server gets a separate build with SQLite.

Run from the repository root in the Linux build shell. The guest run needs the
machine approval file and two unused guests. It stops both guests on exit.

```bash
bash scripts/examples-on-qnx.sh
```

The runner starts both ends of each exchange in guests. It checks the report
and its data, direct and select before operate commands, the copied file, a
journal entry with value 123, event messages and sampled values. The model
checks verify that the client receives the expected device name from each
server. The table names the check that supports each pass.

Both file clients use the control server's file service. The dedicated
file server example serves its model, but exits when asked to open the
sample file. Its pass covers the model read.

The runner prints the folder with the logs and the generated inventory.
The checked in table records the build and current guest verification status.

```bash
bash scripts/examples-on-qnx.sh --build-only
python3 -B tests/target/examples/test_run_checks.py
```
