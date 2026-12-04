# Build and run

| Item | Value |
| --- | --- |
| QNX version | QNX Software Development Platform 8.0 (free QNX Everywhere licence) |
| Target | QEMU, x86_64, the QNX 8.0 Quick Start Target Image |
| Toolchain | qcc (`ntox86_64`), from the SDP |
| Host | Ubuntu 22.04 or 24.04 (WSL2 works) |

## Steps

1. Install SDP 8.0 and the Quick Start Target Image for QEMU with the QNX Software Center.
2. The guest manager is `tools/qvm` in this repository. The scripts call it from there, so there is nothing to install. It runs QEMU through systemd when the account has passwordless sudo, and otherwise in the background without root. It uses KVM when `/dev/kvm` is usable and runs slower without it. It reads `disk-qemu` and `ifs.bin` from `$HOME/qsti/qemu/output` by default. Set `QVM_IMG` to the image output folder if you installed it elsewhere.
3. Install the host build and test packages. The scripts fetch the source into the work folder.
   ```bash
   sudo apt install build-essential binutils cmake ninja-build git curl unzip python3 openssh-client sshpass qemu-system-x86 qemu-utils python3-pil software-properties-common
   ```
4. Install a browser that can run without a window for the page check. The check looks for `$HOME/.cache/qnx-browser/chrome-headless-shell-linux64/chrome-headless-shell`. Set `CHROME` to the full executable path for another install.
5. Install tshark 4.2.3 or newer to decode the GOOSE frames. See the [download page](https://www.wireshark.org/download.html) for the Ubuntu package source.
   ```bash
   sudo add-apt-repository ppa:wireshark-dev/stable
   sudo apt update
   sudo apt install tshark
   tshark --version
   ```
   To use another copy, set `TSHARK` to its path.
6. The secure link and logging checks fetch mbedTLS and SQLite before building. To fetch them for a separate build, set `FOUNDATION_WORK` to that build's folder outside the repository. Run the fetch script from the repository root.
   ```bash
   bash scripts/fetch-third-party.sh
   ```
7. From the root of a fresh copy, run the full check. It builds the code and starts and stops its own guests.
   ```bash
   source "$HOME/qnx800/qnxsdp-env.sh"
   FOUNDATION_WORK=$(mktemp -d "$HOME/iec61850.XXXXXX") || exit 1
   export FOUNDATION_WORK
   export GUEST_PREFIX="iec61850-$$"
   bash scripts/gate.sh
   ```
   The script prints the check table and the path to its logs under `FOUNDATION_WORK`.
8. Start the lab yourself.
   ```bash
   bash scripts/demo.sh
   ```
   The script prints the page address, a command to plant a fault, the breaker totals command and a settings command. Press Ctrl+C to stop the lab.
9. In a second terminal, with the same `FOUNDATION_WORK` and `GUEST_PREFIX`, plant a fault with the printed command. Then run:
   ```bash
   bash scripts/demo.sh --breaker-totals
   ```
   The page shows the breaker's opens and duplicate trip frames. Then run the printed `bash scripts/demo.sh --settings` command. The page shows the checker's rejection of the 11000 A pickup. [Saved demo check](tests/target/demo/green.txt)

For the guided lab with manual guest setup, see the [lab guide](codelab/markdown/iec61850-first-device/iec61850-first-device.md).
