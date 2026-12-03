# First checks, entry 12 (libiec61850 for QNX)

Detail for each check is in `evidence/first-checks/`.

| Check | Result | Proof | What it changes |
| --- | --- | --- | --- |
| C1 QNX build with qcc | PASS | `first-checks/12-C1-C2.md`: before "fatal error: linux/filter.h: No such file or directory"; after "Built 39 example programs", `server_example_basic_io` among them. Probe patch: `tests/probes/12-C1/qnx-case.patch` | The foundation takes the QNX case from this probe (F2b). The 8 examples that did not build go to 12-D. |
| C2 server on the guest, Linux client reads it | PASS | Closed by the foundation skeleton T0. Lane lead run on a fresh guest (iec-lead12-1), 2 Dec about 1:30 PM: "read float value: 0.999574", "received report for simpleIOGenericIO/LLN0.RP.EventsRCB01", "PASS: Linux client read the guest measurement and received its report". | |
| C3 two guests, GOOSE publisher to subscriber | PASS | `first-checks/12-C3-C4.md`: before "Error opening BPF file handle!"; after the subscriber received 1234 and 5678 | The raw frame fix is in `tests/probes/12-C3/ethernet-bsd.patch`; 12-B starts from it. The bridge fallback was not needed. |
| C4 capture file decoded as GOOSE | PASS | tshark decoded 4 of 4 frames; reference, counters and data matched; the check refused a sample missing frame 4 | 12-C starts from `tests/probes/12-C4/capture.py`. |
| C5 GOOSE timing classes from a source | PASS | ABB webinar, page 17 (quote in `first-checks/`) | |
| C6 QNX in power plant control from a source | PASS | QNX industrial automation page (quote in `first-checks/`) | |
