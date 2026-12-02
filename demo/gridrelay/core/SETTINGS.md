# Relay settings

The demo uses four required keys. Key names and the curve name use lowercase ASCII. The order is free.

```text
pickup_a = 600
delay_ms = 100
curve = definite_time
hysteresis_a = 20
```

| Key | Accepted value |
| --- | --- |
| `pickup_a` | Finite decimal amperes from 1 through 10000 inclusive. |
| `delay_ms` | Whole decimal milliseconds from 0 through 60000 inclusive. |
| `curve` | The single word `definite_time`. |
| `hysteresis_a` | Finite decimal amperes from zero up to, and excluding, pickup. |

Read at most 1024 bytes. Accept LF or CRLF and an optional final newline. Ignore empty lines and lines whose first nonblank character is `#`. Allow spaces and tabs around keys, values and the equals sign. Each data line has one equals sign. Numeric values use ASCII digits, with an optional fractional part for amperes. Each part has at least one digit. A sign, exponent, inline comment, extra token or embedded NUL is a format error.

`relay_settings_parse` takes the buffer and its byte count. On error it preserves the previous output. Return the bitwise union of detected errors from `relay.h`. Bad syntax, oversize input or a null argument sets FORMAT. Other flags identify an unknown key, a repeated key, a missing key or a bad field. A present key with an invalid value counts as present. A syntactically valid number outside its range sets that field's error, including integer overflow. The checker validates typed records too. Nonfinite ampere values set the relevant field error. Call the checker before applying settings. Apply an accepted change between samples and reset the state to idle.

`relay-check FILE` exits with status 0 on acceptance. It exits with status 1 on rejection and prints one error name from `relay.h` per line to standard error. An argument or file read error exits with status 2.

## Sample rule

Start with zero state. Times are monotonic milliseconds supplied by the caller. At or above pickup, start the delay at the first such sample. Once timing starts, hold through the hysteresis band. Reset when the current falls strictly below `pickup_a - hysteresis_a`. At exactly the lower boundary the timer keeps running. A reset takes precedence over an expired timer. Emit one trip when elapsed time first reaches the delay. Zero delay trips on the pickup sample. Stay latched until reset. A reset from timing or latched returns idle.

A negative or nonfinite current or a time earlier than the last accepted sample leaves the state unchanged and emits no trip. Equal timestamps are valid. Use the elapsed time between accepted samples. The function reads no clock and performs no input or output.

## Events

Sequence numbers identify fault cycles. Start at 1, increment on each new pickup and skip 0 at wrap. Use 0 for initial status. A pickup, its trip, its reset and its breaker acknowledgement share a sequence. Repeated network frames keep that sequence. Correlate a returned acknowledgement with the active trip before logging it. Use relay clock time at receipt for the acknowledgement. Times from different guests cannot be subtracted.

The relay writes one UTF8 JSON object per line. Keys are `sequence`, `time_ms`, `kind` and `current_a`. Kind is one of `pickup`, `trip`, `reset` and `breaker_open`. Use the last accepted current for an acknowledgement. The status page reads this log. The setting helper emits the same four keys as the example and calls the same parser.
