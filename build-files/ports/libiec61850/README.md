# libiec61850 port recipe

Run these commands in Ubuntu from this port folder. The whole folder can be
copied to another checkout. The recipe fetches libiec61850 at tag `v1.6.2.1`
and checks commit `6e7a603c771d6124cd3cafea7ec38b7e0f2e7aaf` before applying
the patches in this folder. It builds static and shared libraries for x86_64
and AArch64. Builds use the QNX 8.0 development kit, CMake and Ninja. The
recipe check also uses readelf from binutils.

```bash
source ~/qnx800/qnxsdp-env.sh
export FOUNDATION_WORK=~/build/libiec61850-qnx/12-h
make
bash test.sh
make install
```

The source and build outputs live under `$FOUNDATION_WORK/recipe`. Install
stages files under `recipe/<cpu>/stage/usr/local` for each CPU. The SDK stays
untouched. Run make inside either CPU folder to build that target alone.

## Check from the entry repository

Run these commands from the root of the entry with the development kit loaded.
The first check builds from a temporary copy of this port alone and compares
the port patches, hardware support files and toolchain file with the entry
copies.

```bash
bash build-files/ports/libiec61850/check-standalone.sh
```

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
export GUEST_PREFIX=iec-12-h
bash scripts/gate.sh
```
