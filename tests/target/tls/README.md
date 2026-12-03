# Secure link gate

Gate row T9 runs the secure link check in a fresh work folder. Run the row by
itself from the repository root in the Linux build shell.

```bash
bash scripts/gate.sh --tls-only
```

The test generates certificates for one trusted client and one unlisted
client. Both certificates come from the same test authority. The trusted
client must read a value and disconnect. The unlisted client must receive a
refusal, return normally and read no value. The logging server must also
write value 123 to its database. The runner stops its guest on exit.

The following run replaces the trusted certificate on the server list.
The positive check must stop at the planted refusal and mark T9 as FAIL.
Run again with the original command to check the PASS row.

```bash
TLS_BAD_CERT=1 bash scripts/gate.sh --tls-only
python3 -B tests/target/tls/test_gate.py
```

The Python test uses a stand in for the secure exchange. It checks that the
gate reports both results and uses fresh work folders. The guest test needs
the machine approval file.

## Source pins and licences

| Source | Licence | SHA 256 of the downloaded archive |
| --- | --- | --- |
| [Mbed TLS 3.6.0](https://github.com/Mbed-TLS/mbedtls/archive/refs/tags/v3.6.0.tar.gz) | Apache 2.0 or GPL 2.0 or later | `32c500e73ee878e193e7d66bf5e4c34fb42bb968a6c9f9488aa466b16f6f3bff` |
| [SQLite 3.46.1](https://www.sqlite.org/2024/sqlite-amalgamation-3460100.zip) | Public domain | `77823cb110929c2bcb0f5d48e4833b5c59a8a6e40cdea3936b99e199dbbe5784` |
