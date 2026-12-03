import tempfile
import unittest
from pathlib import Path


class ExchangeChecks(unittest.TestCase):
    def check(self, case, output):
        from run_checks import check_output

        with tempfile.TemporaryDirectory() as folder:
            log = Path(folder) / "client.log"
            log.write_text(output)
            check_output(case, log)

    def test_report_requires_a_report_and_value(self):
        report = "received report for simpleIOGenericIO/LLN0.RP.EventsRCB01 with rptId Events1\n"
        self.check("reporting", report + "  GGIO1.SPCSO1.stVal (included for reason 1): true\n")
        with self.assertRaises(ValueError):
            self.check("reporting", report)

    def test_control_requires_direct_and_select_before_operate(self):
        lines = [
            f"simpleIOGenericIO/GGIO1.SPCSO{i} operated successfully"
            for i in (1, 2, 3, 4, 9)
        ] + ["Received CommandTermination+."]
        self.check("control", "\n".join(lines))
        with self.assertRaises(ValueError):
            self.check("control", "\n".join(lines[:1] + lines[2:]))

    def test_async_report_check_requires_data_and_trigger(self):
        data = "simpleIOGenericIO/GGIO1.AnIn2.mag.f: 0.099833\nRptID = Events1\n"
        self.check("reporting-async", data + "Success triggering a GI report\n")
        with self.assertRaises(ValueError):
            self.check("reporting-async", data)

    def test_sampled_values_require_one_complete_frame(self):
        frame = (
            "svUpdateListener called\n  svID=(svpub1)\n  smpCnt: 1\n"
            "  confRev: 1\n   DATA[0]: 1234.567749\n   DATA[1]: 0.123450\n"
        )
        self.check("sampled-values", frame)
        with self.assertRaises(ValueError):
            self.check("sampled-values", frame.replace("   DATA[1]", "svUpdateListener called\n   DATA[1]"))
        with self.assertRaises(ValueError):
            self.check("sampled-values", frame.replace("1234.567749", "1111.000000"))


if __name__ == "__main__":
    unittest.main()
