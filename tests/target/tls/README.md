# Secure link and log examples

Run from the project root in the Linux build shell.

```bash
bash scripts/examples-on-qnx.sh --tls
```

The run uses `~/build/libiec61850-qnx/12-i` by default. It fetches the pinned
sources there and builds the examples for the x86_64 target.
It starts one fresh guest with two CPUs and 2 GiB of memory.
It stops that guest when the check exits. The script prints
the path to the logs.

The test generates its own certificates and keys for each run.
Both clients use certificates from the same test authority.
The server allows the listed client to read a value and disconnect.
It refuses the client whose certificate is absent from its list.
The run also checks that the client reports the refusal and exits
normally.
The logging example starts on port 8080. The test copies its
database out and checks that it contains the startup value 123.

The original example check has its own build directory and checks
the default set. Its inventory check expects 39 built examples.

```bash
FOUNDATION_WORK=~/build/libiec61850-qnx/12-i/baseline GUEST_PREFIX=iec-12-i bash scripts/examples-on-qnx.sh
```

## Source pins and licences

| Source | Licence | SHA 256 of the downloaded archive |
| --- | --- | --- |
| [Mbed TLS 3.6.0](https://github.com/Mbed-TLS/mbedtls/archive/refs/tags/v3.6.0.tar.gz) | Apache 2.0 or GPL 2.0 or later | `32c500e73ee878e193e7d66bf5e4c34fb42bb968a6c9f9488aa466b16f6f3bff` |
| [SQLite 3.46.1](https://www.sqlite.org/2024/sqlite-amalgamation-3460100.zip) | Public domain | `77823cb110929c2bcb0f5d48e4833b5c59a8a6e40cdea3936b99e199dbbe5784` |

The upstream Mbed TLS notes name 3.6.0 and specify the
`third_party/mbedtls/mbedtls-3.6.0` directory. The upstream
logging example README calls for `sqlite3.c` and `sqlite3.h`
in `third_party/sqlite`. It leaves the SQLite release open,
so this check pins 3.46.1.

## Run result

Before the build, the test reported a missing TLS server binary.
After the build, all eight binaries were present. The logging
server wrote value 123. The trusted client read a value and
disconnected. The server refused the unlisted certificate.
The unlisted client exited with status 139 before printing
its refusal message, so the full test returned exit code 1.

The run logs are in `~/build/libiec61850-qnx/12-i/before-final.log`,
`~/build/libiec61850-qnx/12-i/after-final.log` and `~/build/libiec61850-qnx/12-i/guest-final/`.
