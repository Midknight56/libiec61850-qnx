# Process bus capture

Run these commands from the repository root in a Linux shell.

Save GOOSE frames to an Ethernet capture file. Use the address and port shown by `qvm info NAME`. The defaults are `230.0.0.61` and `1234`.

```bash
python3 host/busdump/busdump.py /tmp/bus.pcap --group 230.0.0.61 --port 1234 --timeout 15 --ethertype GOOSE
```

Use `--count 4` to stop after four matching frames. If you give both limits, the first one reached stops the capture. Press Ctrl+C to save what arrived. Use `--ethertype SV` for sampled values or leave out the filter to capture all Ethernet types.

Check the capture against your expected fields. Use tshark 4.2.3 or later. Set `TSHARK` if the reader is at a different path.

```bash
bash host/busdump/decode_check.sh /tmp/bus.pcap /tmp/expected.tsv
```

The expected file starts with the column names below, separated by tabs. Use one row for each frame, in capture order. Join repeated values with commas. Keep the tab for an empty last column. A publisher MAC address can be given as a third argument to check only that sender.

```text
gocbRef	stNum	sqNum	numDatSetEntries	integer	binary_time	boolean
```
