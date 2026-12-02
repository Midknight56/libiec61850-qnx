# libiec61850 port recipe

Run these commands in Ubuntu from the root of the entry. Load the QNX 8.0
development kit first. The recipe uses the same source pin and port patches as
the main build. It builds static and shared libraries for x86_64 and AArch64.
Builds use CMake and Ninja. The recipe check also uses readelf from binutils.

```bash
source ~/qnx800/qnxsdp-env.sh
export FOUNDATION_WORK=~/lane5/l5-12-h
make -C build-files/ports/libiec61850
bash build-files/ports/libiec61850/test.sh
make -C build-files/ports/libiec61850 install
```

The source and build outputs live under `$FOUNDATION_WORK/recipe`. Install
stages files under `recipe/<cpu>/stage/usr/local` for each CPU. The SDK stays
untouched. Run make inside either CPU folder to build that target alone.

## Run the gate

T3 needs tshark 4.2.3 or newer to decode GOOSE fields. Set `TSHARK` to a
compatible executable if one is already available. On Ubuntu 24.04 you can
install one from the Wireshark developers' stable package archive.

```bash
sudo add-apt-repository ppa:wireshark-dev/stable
sudo apt update
sudo apt install tshark
tshark --version
```

[Wireshark 4.2.3 release notes](https://www.wireshark.org/docs/relnotes/wireshark-4.2.3.html)
and [Wireshark stable package archive](https://launchpad.net/~wireshark-dev/+archive/ubuntu/stable).

```bash
export GUEST_PREFIX=l5-12-h
bash scripts/gate.sh
```
