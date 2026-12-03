# Grid relay status page

The page reads the relay event file. It shows the simulated source, breaker and line. It keeps records in file order and uses amperes and relay clock milliseconds. The final record stays pending until a newline arrives. An open acknowledgement leaves the breaker shown open. The event format has no breaker close record.

The page serves the event file and two helper files by name. Point it at the directory where the helper publishes `accepted.conf` and `result.txt`. Only copy `accepted.conf` if the helper produced it. The page can start before those files exist.

```bash
export FOUNDATION_WORK="$HOME/build/libiec61850-qnx/12-g"
make -C demo/page host
"$FOUNDATION_WORK/relay-page" 8080 demo/page /path/to/events.jsonl "$FOUNDATION_WORK/settings"
```

Open `http://127.0.0.1:8080/` on the Linux host. The host version runs at nice value 10. The guest version prints its actual round robin priority when it starts.

```bash
source ~/qnx800/qnxsdp-env.sh
make -C demo/page guest
bash tests/host/page/guest.sh
```

The guest check uses one virtual machine and the core event fixture. For a relay run, pass the relay's event file as the third argument to `relay-page-qnx`. Use the forwarded page port. The relay and the page can run from separate directories.

T8 uses a headless browser and the host checker. Set `CHROME` to the full path of the browser program if it lives outside the default cache.

```bash
make -C tests/host/page test
```
