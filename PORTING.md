# Port notes

| Area | Difference and action |
| --- | --- |
| Source selection | Upstream selects Linux files for an unrecognised Unix target. Select the QNX files derived from the BSD socket, Ethernet and thread sources. Keep Unix time and common memory. |
| Compiler drivers | Use `qcc` for C and `q++` for C++. Select `gcc_ntox86_64` or `gcc_ntoaarch64le`. |
| Socket readiness | Use the poll event `POLLIN` in the BSD socket copy. |
| Directory entries | Use `fstatat` on the open directory with `AT_SYMLINK_NOFOLLOW` and `S_ISDIR` to identify a child directory. |
| Link libraries | Link sockets with `socket` and math with `m`. Thread and clock functions come from the standard C library. |
| Report logging | When a client reads a whole report control block, the example callback receives a null field name. Print `(all)` in that case. |
| Ethernet device | Probe C3 used the cloning device `/dev/bpf` and set descriptor flags with `fcntl`. Package 12 B owns the change to the Ethernet copy. |
| Tagged frames | Probe C3 checked the inner Ethernet type for a VLAN tagged GOOSE frame. Package 12 B carries that filter into the port. |
