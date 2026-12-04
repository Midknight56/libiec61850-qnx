# Grid relay film

Play the seven clips in order. They run for 55 seconds with no audio.
The status page fills 35 seconds, including the closing hold.
The captions on screen match the words and times in `captions.srt`.

| Start | Clip | Length | Source | What it shows |
| --- | --- | ---: | --- | --- |
| 00:00 | Fault | 12 s | Live status page | Pickup, trip, and breaker open for one fault. |
| 00:12 | Repeats | 12 s | Live status page | Three faults appear in order. The breaker log reports three opens and six duplicate trip frames. |
| 00:24 | Load | 8 s | Live status page | Two busy processes run while the page shows pickup to trip and trip to acknowledgement for each fault. |
| 00:32 | Client | 6 s | Original terminal recording | The client reads a value and receives a report. |
| 00:38 | Settings | 8 s | Original terminal recording | The helper rejects the unsafe value and keeps the last good settings. |
| 00:46 | Results | 6 s | Results card | The declared fresh clone check on 4 December 2026 passed 10 of 10 rows. |
| 00:52 | Page | 3 s | Last frame of the load clip | The film ends on the page with all three fault rows. |

The browser opens the page served by the relay guest before each fault run.
The load recording starts when the first fault appears. In the opening clip,
a 1500 ms pickup delay gives the viewer
time to see pickup before the trip. The repeat clip displays the final
counts once the breaker writes its summary. The load clip uses a 1000 ms
pickup setting so the fault rows appear one at a time. Each clip says its delay setting on screen. The page subtracts
relay clock readings for each fault. The capture changes type size and
spacing and shows the panels that fit each clip.

## Rebuild

Run from the repository root in the Linux shell. Use a headless browser,
the guest kit, a video encoder and probe, and a text reader. The client
and settings clips use the original recordings in `evidence/film/capture/`.

```bash
bash film/make.sh capture
```

Set `FILM_WORK` for a separate build and capture folder. The default is
`~/build/libiec61850-qnx/12-X/film`. Set `CHROME` to choose a different
headless browser. Set `GUEST_PREFIX` to choose a separate guest pair.
Only the load capture takes the lock at `/tmp/qnx-timing.lock`.

```bash
bash film/make.sh build
bash film/make.sh collect
bash film/make.sh render
bash film/make.sh check
bash film/make.sh planted
```

The last command writes a blocked word into a temporary copy of a still.
It must exit with status 1. The delivered media stays intact.

The check reads every frame and reads identical pictures once. It compares
the page frames with the browser sources and checks the captions, the
fault order, the breaker totals and the relay clock delays. The capture
folder holds the original pictures and their live source records.
`shutdown.txt` records the browser exits and both guest states.
