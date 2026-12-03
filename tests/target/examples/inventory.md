| Example directory | Target | Build | Run on QNX | Evidence or reason |
| --- | --- | --- | --- | --- |
| goose_observer | goose_observer | Built | PASS | `goose-observer` |
| goose_publisher | goose_publisher_example | Built | PASS | `goose`, `goose-observer` |
| goose_subscriber | goose_subscriber_example | Built | PASS | `goose` |
| iec61850_9_2_LE_example | sv_9_2_LE_example | Built | No check | Needs a client that enables its MSVCB01 sample stream. |
| iec61850_client_example1 | iec61850_client_example1 | Built | PASS | `basic` |
| iec61850_client_example2 | iec61850_client_example2 | Built | PASS | `directory` |
| iec61850_client_example4 | iec61850_client_example4 | Built | PASS | `dataset` |
| iec61850_client_example5 | iec61850_client_example5 | Built | No check | The password client has no success output and stays open. |
| iec61850_client_example_ClientGooseControl | iec61850_client_example_ClientGooseControl | Built | PASS | `goose-control` |
| iec61850_client_example_ClientGooseControlAsync | iec61850_client_example_ClientGooseControlAsync | Built | PASS | `goose-control-async` |
| iec61850_client_example_array | iec61850_client_example_array | Built | No check | The client does not print the returned array. |
| iec61850_client_example_async | iec61850_client_async | Built | PASS | `async` |
| iec61850_client_example_control | client_example_control | Built | PASS | `control` |
| iec61850_client_example_files | file-tool | Built | PASS | `file` |
| iec61850_client_example_log | iec61850_client_example_log | Built | No check | The client expects TestIEDGenericIO. The log server exposes simpleIOGenericIO. |
| iec61850_client_example_no_thread | iec61850_client_no_thread | Skipped | Outside default build | The upstream examples build does not include this directory. |
| iec61850_client_example_rcbAsync | iec61850_client_example_rcbAsync | Built | PASS | `reporting-async` |
| iec61850_client_example_reporting | iec61850_client_example_reporting | Built | PASS | `reporting` |
| iec61850_client_file_async | iec61850_client_file_async | Built | PASS | `file-async` |
| iec61850_sv_client_example | iec61850_sv_client_example | Built | No check | The client expects Volt. The sample server exposes MSVCB01. |
| mms_utility | mms_utility | Built | PASS | `server_example_61400_25`, `server_example_access_control`, `server_example_config_file`, `server_example_deadband`, `server_example_dynamic`, `server_example_files`, `server_example_service_tracking`, `server_example_sg`, `server_example_simple`, `server_example_substitution`, `server_example_threadless`, `server_example_write_handler`, `journal`, `array-model` |
| r_goose_publisher_example | r_goose_publisher_example | Skipped | Outside default build | Needs mbedTLS for Transport Layer Security (TLS). |
| r_goose_receiver_example | r_goose_subscriber_example | Skipped | Outside default build | Needs mbedTLS for Transport Layer Security (TLS). |
| rsv_publisher_example | r_sv_publisher_example | Skipped | Outside default build | Needs mbedTLS for Transport Layer Security (TLS). |
| rsv_subscriber_example | r_sv_subscriber_example | Skipped | Outside default build | Needs mbedTLS for Transport Layer Security (TLS). |
| server_example_61400_25 | server_example_61400_25 | Built | PASS | `server_example_61400_25` |
| server_example_access_control | server_example_access_control | Built | PASS | `server_example_access_control` |
| server_example_basic_io | server_example_basic_io | Built | PASS | `basic`, `directory`, `dataset`, `reporting`, `reporting-async`, `async` |
| server_example_complex_array | server_example_ca | Built | PASS | `array-model` |
| server_example_config_file | server_example_config_file | Built | PASS | `server_example_config_file` |
| server_example_control | server_example_control | Built | PASS | `control`, `file`, `file-async` |
| server_example_deadband | server_example_deadband | Built | PASS | `server_example_deadband` |
| server_example_dynamic | server_example_dynamic | Built | PASS | `server_example_dynamic` |
| server_example_files | server_example_files | Built | PASS | `server_example_files` |
| server_example_goose | server_example_goose | Built | PASS | `goose-control`, `goose-control-async` |
| server_example_logging | server_example_logging | Separate build | PASS | `journal` |
| server_example_password_auth | server_example_password_auth | Built | No check | Needs a client that can read a value with a password. |
| server_example_service_tracking | server_example_service_tracking | Built | PASS | `server_example_service_tracking` |
| server_example_setting_groups | server_example_sg | Built | PASS | `server_example_sg` |
| server_example_simple | server_example_simple | Built | PASS | `server_example_simple` |
| server_example_substitution | server_example_substitution | Built | PASS | `server_example_substitution` |
| server_example_threadless | server_example_threadless | Built | PASS | `server_example_threadless` |
| server_example_write_handler | server_example_write_handler | Built | PASS | `server_example_write_handler` |
| sntp_example | sntp_example | Skipped | Outside default build | Needs mbedTLS for Transport Layer Security (TLS). |
| sv_publisher | sv_publisher_example | Built | PASS | `sampled-values` |
| sv_subscriber | sv_subscriber_example | Built | PASS | `sampled-values` |
| tls_client_example | tls_client_example | Skipped | Outside default build | Needs mbedTLS for Transport Layer Security (TLS). |
| tls_server_example | tls_server_example | Skipped | Outside default build | Needs mbedTLS for Transport Layer Security (TLS). |

33 of 39 built examples run and verified on QNX.
