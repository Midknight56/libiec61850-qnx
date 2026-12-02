# Grid relay film

The five silent clips run for 51 seconds in order. Open them from `evidence/film/`.
They have captions on the picture and in `captions.srt`. The subtitle times use the
start of the full sequence.

| Clip | Length | Source |
| --- | ---: | --- |
| Fault | 12 s | The status page replays recorded events for the first fault from the relay run. The first event is visible at the start. The event clock shows a 9 ms span from pickup to open. |
| Repeats | 8 s | The relay and breaker run recorded 1,000 faults, 2,000 repeat messages and 1,000 opens. |
| Client | 10 s | The client recorded a measurement and three fields from the received report. |
| Settings | 12 s | The local helper proposed a good value and then an unsafe value. The checker rejected the unsafe value. The accepted file was identical before and after. |
| Gate | 9 s | The table comes from the checks run on a fresh clone on 2 December 2026. |

The first clip holds each of the three page states on screen for reading. The page
and event rows are real. The replay feeds the recorded rows to the unchanged page
code in order. The capture adds the subtitle and changes the source label on
screen. The clock in the table shows the relay event times.

## Rebuild

Run this from the repository root in the Linux shell.

```bash
bash film/make.sh capture
```

The scripts use the existing relay, client and page checks. They build and save
the raw run logs in the path given by `FILM_WORK`. The default path is
`~/lane5/l5-sol-b/film`. Set `CHROME` for the headless browser. Set `FILM_MODEL`
and `FILM_COMPLETION` if their paths differ from the local settings helper install.
The settings helper runs with networking off.

The film needs the media encoder, media probe, English text reader, imaging
package and DejaVu fonts. Set `FILM_TOOLS` to the package root if the
media and text programs are installed in a private directory.

Run these commands to render again from the same receipts, check the delivered
files, or check that a blocked word is detected in a temporary copy of a frame.
The last command must exit with status 1.

```bash
bash film/make.sh render
bash film/make.sh check
bash film/make.sh planted
```

The delivered stills are exact frames from clips 1, 3 and 4. Each picture state
is a still held on screen. The word check reads frames every two seconds and at
each picture change and clip end.
