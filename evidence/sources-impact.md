# Outside figures used in the README

Each quote was read in the source file on 3 December 2026.

## Cost of outages

Source: Executive Office of the President, "Economic Benefits of Increasing Electric Grid Resilience to Weather Outages", August 2013, page 3.
[energy.gov PDF](https://www.energy.gov/sites/prod/files/2013/08/f2/Grid%20Resiliency%20Report_FINAL.pdf#page=3)

> Over this period, weather-related outages are estimated to have cost the U.S. economy an inflation-adjusted annual average of $18 billion to $33 billion.

The period is 2003 to 2012.

## Trip command delivery time

Source: L. Delli Carpini, A. Kalra, D. Dolezilek, G. Vielmini and T. Grigg, "Using Real-Time Testing Tools to Baseline the Performance of OT Networks for High-Speed Communications", PAC World Americas Conference. Table I, page 5.
[SEL PDF](https://selinc.com/api/download/130125/#page=5)

> Table I. Substation Line Protection and Control Communications Performance Requirements. Data/Application: Send/receive trip command. Maximum Delivery Time: 2 to 8 ms

The same paper, page 4, asks for "an expected LAN signal transfer time between devices of less than 3 milliseconds".

## Our measurement beside it

T7 measured 5000 trips in [5 runs](tests-trip-delay-runs.md). From the trip to the breaker acknowledgement the median was 2 to 4 ms. 3 of 5000 took more than 8 ms, and the worst took 60 ms. This was in the QEMU emulator on one x86_64 PC with 2 to 9 guests active. It is a round trip from the relay to the simulated breaker and back, so it includes both directions. The paper's figures are for real relay hardware on a substation network. Ours is a software relay and a simulated breaker in QEMU, so the two are not like for like.
