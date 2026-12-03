# Grid relay film

Play the five clips in order. They run for 55 seconds with no audio.
The captions on screen match the words and times in `captions.srt`.

| Clip | Length | Source | What it shows |
| --- | ---: | --- | --- |
| Fault | 12 s | Live browser capture on the QNX guest | The breaker starts closed. The relay picks up the fault. The trip and open rows show the relay clock. |
| Repeats | 12 s | QNX terminal recording | The relay runs three faults. The breaker opens three times and counts six duplicate trip frames. |
| Client | 10 s | QNX terminal recording | The client reads a value and receives a report from the server on the same guest. |
| Settings | 12 s | Local terminal recording | The settings helper rejects the unsafe pickup value. The accepted file stays the same. |
| Results | 9 s | Final card | 9 of 10 gate checks passed on a fresh clone on 3 December 2026. T7 failed: 2 of 1000 breaker acknowledgements came more than 8 ms after the trip. |

The opening records the page served directly by the QNX guest. The browser
starts recording before the fault is sent to the running relay. A valid
1500 ms pickup delay lets the viewer see the pickup state. The trip and open
rows then appear together at the next page refresh. The page displays their
original relay clock values. All 12 seconds come from the live page.

The source box says `Current generator`. It refers to the relay's signal
generator. The recording shows the whole page, including the settings panel.
It adjusts spacing and type size for reading. The page reads the live event
file from the guest throughout the take.

The terminal pictures use the original text and times from the recordings.
Each clip holds the final screen so there is time to read the result.

## Rebuild

Run from the repository root in the Linux shell. The guest kit, hidden
browser from the local browser cache, terminal recorder, and media programs
must be installed. The encoder, probe and text reader must be on the PATH.
The settings helper uses the local model with networking disabled.

```bash
bash film/make.sh capture
```

The build and raw run logs are under `FILM_WORK`. The default path is
`~/build/libiec61850-qnx/g-b/live-film`. Set `CHROME` for a different hidden browser.
Set `FILM_MODEL` and `FILM_COMPLETION` if the local model paths differ.
`evidence/film/capture/` holds the media sources for the submitted film.
`shutdown.txt` records the browser exit and both guest states.

```bash
bash film/make.sh build
bash film/make.sh collect
bash film/make.sh render
bash film/make.sh check
bash film/make.sh planted
```

The last command writes a blocked word into a temporary copy of a still.
It must exit with status 1. It leaves the delivered media untouched.

The check compares each opening frame with the timed browser source. It
requires the source box text in every opening frame and checks every frame
for blocked words. It reads identical pictures once. The three stills come
from clips 1, 3, and 4.
