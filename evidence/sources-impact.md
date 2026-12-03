# Outside figures used in the README

Each quote was read in the source file on 3 December 2026.

## Relay misoperations

Source: North American Electric Reliability Corporation, "2025 State of Reliability: Technical Assessment of 2024 Bulk Power System Performance", June 2025. Read in the PDF on 3 December 2026.

Page 36 of the report (page 41 of the PDF):
[nerc.com PDF](https://www.nerc.com/pa/RAPA/PA/Performance%20Analysis%20DL/NERC_SOR_2025_Technical_Assessment.pdf#page=41)

> An analysis of events meeting published criteria reported through the ERO Event Analysis Process (EAP) found that there were 60 transmission-related events in 2024, 34 of which (57%) involved misoperations (see Figure 3.9).

Page 43 of the report (page 48 of the PDF):
[nerc.com PDF](https://www.nerc.com/pa/RAPA/PA/Performance%20Analysis%20DL/NERC_SOR_2025_Technical_Assessment.pdf#page=48)

> Human performance-related misoperations remain common, representing 43% of misoperations in 2024 and consisting of 9% As-Left Personnel Error, 4% Design Errors, 26% Incorrect Settings, and 4% Logic Errors (see Figure 3.7).

A misoperation is a protection system operation that should not have happened, or one that should have happened and did not. The two checks agree: 34 of 60 is 57 %, and 9 + 4 + 26 + 4 is 43 %.

## Trip command delivery time

Source: L. Delli Carpini, A. Kalra, D. Dolezilek, G. Vielmini and T. Grigg, "Using Real-Time Testing Tools to Baseline the Performance of OT Networks for High-Speed Communications", PAC World Americas Conference. Table I, page 5.
[SEL PDF](https://selinc.com/api/download/130125/#page=5)

> Table I. Substation Line Protection and Control Communications Performance Requirements. Data/Application: Send/receive trip command. Maximum Delivery Time: 2 to 8 ms

The same paper, page 4, asks for "an expected LAN signal transfer time between devices of less than 3 milliseconds".

## Our measurement beside it

T7 measured 9000 trips in [9 runs](tests-trip-delay-runs.md). From the trip to the breaker acknowledgement the median was 2 to 4 ms. 11 of 9000 took more than 8 ms, and the worst took 60 ms. In the run with a bus capture, the late ones came while the emulator gave the relay guest no CPU ([cause](t7-late-ack-cause.md)). This was in the QEMU emulator on one x86_64 PC with 2 to 9 guests active. It is a round trip from the relay to the simulated breaker and back, so it includes both directions. The paper's figures are for real relay hardware on a substation network. Ours is a software relay that sends IEC 61850 GOOSE trip messages to a simulated breaker in QEMU, so the two are not like for like.
