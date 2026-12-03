# Grid Relay Lab design

Two virtual devices share a test network. The relay reads a simulated current. When the current meets its settings, the relay sends a trip. The second device models a breaker. It opens and reports its state. The page shows the fault, trip and open events.

| Path | Work |
| --- | --- |
| Relay sample to breaker | The fault rule and trip publisher run at high fixed priority. GOOSE carries the dataset in an Ethernet frame. The breaker listens for that frame on its second card. |
| Breaker to relay | The breaker returns its state and the trip sequence on the same network. The relay records the acknowledgement with its own clock. |
| Relay to host client | The MMS data server runs at low priority. An upstream Linux client reads it through the first guest card. MMS is the protocol used to read the device model. |
| Relay to page | A low priority writer saves events as JSON lines. The page shows the source, breaker and line. File writes, page requests and the settings helper stay off the trip thread. |
| Test bus to host | The host captures Ethernet frames from the second card network. An independent packet decoder checks the data and sequence. |

## Decisions

Use the upstream BSD network and thread files as the starting point. Keep Unix time and common memory code. Record each port change in `PORTING.md`. The library keeps its raw frame options enabled.

Card one uses the rig's private port forwarding for login, MMS and the page. The skeleton runs the server as the guest user on port 8080. Card two uses the rig's multicast address `230.0.0.61:1234`. Find its name by matching its hardware address with the guest interface list. The two guest launcher prints both matches.

The relay owns one high priority thread for sampling, rule evaluation and trip publication. Use fixed priorities 20 for that path and 10 for the data server, event writer and page. Read the actual policy and priority back at startup. Make a denied priority request visible. Later load tests check the split while the page is in use.

The plain C core takes a sample and the previous state. It returns the next state and a single trip decision. Use `demo/gridrelay/core/SETTINGS.md` for thresholds, timestamps and event fields. Use `demo/common/dataset.h` for the identifiers, field order and wire types in both directions. A repeated GOOSE frame carries the same fault sequence. Use the received sequence to count distinct trips.

The relay process accepts paths for its settings and event log. The page reads the same log. The settings helper produces a candidate file. The parser must accept it before the relay replaces its active settings. Show elapsed time only for events measured by our demo on the same guest. Label that environment as a virtual machine.

## Source layout

| Path | Contents |
| --- | --- |
| `patches/`, `qnx-hal/`, `cmake/` | Upstream build changes, the three QNX source files and compiler settings. |
| `scripts/` | Pinned fetch, Linux and QNX builds, guest launchers and the test table. |
| `demo/gridrelay/core/`, `demo/common/`, `demo/breaker/` | Settings, pure rule, event and network contracts. |
| `demo/gridrelay/qnx/`, `demo/page/`, `demo/ai/` | Planned relay process, page and local settings helper. |
| `host/busdump/`, `build-files/ports/libiec61850/` | Host capture tool and QNX build recipe. |
| `tests/host/`, `tests/target/`, `evidence/` | Host checks, guest checks and their results. |
| `docs/wp/`, `codelab/` | Package assignments and planned user guide. |

## Build from WSL

The fetch script checks the commit behind tag `v1.6.2.1`. It applies the patches in name order and copies our platform files. By default the source lives in `~/build/libiec61850-qnx/foundation-12/_upstream/libiec61850/`. Build products stay on the Linux disk. Set `FOUNDATION_WORK` to use another Linux work folder. The port and its changes use GPL version 3 or later.

```bash
source ~/qnx800/qnxsdp-env.sh
bash scripts/build.sh all
bash scripts/build.sh configure aarch64
make -C tests/host test
bash scripts/skeleton.sh
bash scripts/run-two-guests.sh
bash scripts/run-two-guests.sh --down
bash scripts/gate.sh
```

The two guest launcher leaves the pair available until `--down`. The skeleton stops its own guest on exit. Use a distinct `GUEST_PREFIX` when several workers share the rig. The gate returns 1 while any planned check is red.
