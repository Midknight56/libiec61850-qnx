# libiec61850: add build files

Adds build files for libiec61850 under `ports/libiec61850/`. The recipe
builds and stages static and shared libraries for x86_64 and AArch64 with the
QNX 8.0 development kit. It fetches upstream tag `v1.6.2.1` at commit
`6e7a603c771d6124cd3cafea7ec38b7e0f2e7aaf`. The source changes carry the
GNU General Public License version 3 or later.

The platform patch selects the QNX socket, Ethernet and thread code. It checks
file types through directory entry attributes and links the socket and math
libraries. The report patch uses `(all)` when a report has no field name. The
time patch uses a monotonic clock so wall clock changes do not affect elapsed
time.

The recipe check built and staged both library forms for each processor. The
x86_64 guest checks started a fresh server and read its model, checked
transport, threads and time calls, and exchanged and decoded raw Ethernet
frames. The separate example check used x86_64 guests and a Linux client.

```text
PASS: pinned source built and staged static and shared libraries for both CPUs
| T1 | Build before and after the port | PASS |
| T0 | Start a fresh server and read its model | PASS |
| T2 | Check transport, worker threads and time calls | PASS |
| T3 | Exchange and decode raw frames | PASS |
PASS T4: 48 examples, 39 built, 9 skipped.
PASS T4: 4 launches and 4 example rows with verified exchanges.
```

## Files for the target repository

- Copy the whole port folder to `ports/libiec61850/`. It includes the source
  fetch script, compiler settings, patches and QNX support files.
- Copy [the build workflow](workflow-libiec61850.yml) to
  `.github/workflows/libiec61850.yml`.
- Insert [the status row](readme-row-libiec61850.md) after the `libiconv` row
  in the Port Status table in `README.md`.

## Open for the owner

- Check the build from a clean copy of the target repository.
- Review the draft before sending.

<!--
Target README: README.md
Template path: none. Checked the main tree and community profile for a
pull request template, including under .github/, and for a CONTRIBUTING file.
Format: the merged lmbench, tree and sscep port additions use a title of the
form "port: add build files", plain paragraphs and no checklist.

Local sources
Build scope, QNX 8.0 and processor names: build-files/ports/libiec61850/README.md
Upstream tag and commit: scripts/fetch-upstream.sh
Patch purpose: PORTING.md
Licence version and later clause: LICENSE and qnx-hal/ethernet_qnx.c
Recipe result: build-files/ports/libiec61850/after.txt
T1, T0, T2 and T3 results: evidence/gate-lead-20261202-fresh.md
T4 counts and result: tests/target/examples/green.txt
Example runtime scope: PORTING.md
Recipe dependencies: build-files/ports/libiec61850/common.mk and scripts/fetch-upstream.sh

Draft check before writing
FAIL: draft is missing
FAIL: missing # libiec61850: add build files

Draft check after writing
PASS: draft format, source pin and recorded results

Workflow and row check before writing (exit 1)
FAIL: workflow file exists
FAIL: Port Status row exists
FAIL: draft lists both files
FAIL: draft closes both completed items

Workflow and row check after writing (exit 0)
PASS: 9 workflow and draft checks
PASS: workflow parses (exit 0)
-->
