"""Unit tests for the Control Center's parsing and safety rules (no network or Bluetooth needed)."""
import importlib.util
import os
import pathlib
import unittest
from unittest import mock

os.environ["ZEROAI_CC_SAMPLE"] = "1"
SRC = pathlib.Path(__file__).resolve().parent.parent / "control-center" / "zeroai-control-center.py"
spec = importlib.util.spec_from_file_location("cc", SRC)
cc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cc)


class Parsing(unittest.TestCase):
    def test_escaped_colon_and_backslash(self):
        self.assertEqual(cc.split_nmcli(r"*:My\:Net\\Work:80:WPA2"), ["*", "My:Net\\Work", "80", "WPA2"])

    def test_networks_sorted_deduped_and_known(self):
        out = "\n".join([r" :Cafe:40:", r"*:Home\:5G:90:WPA2", r" :Cafe:35:", r" :Back\\slash:70:WPA2", " ::20:"])
        nets = cc.parse_networks(out, {"Back\\slash"})
        self.assertEqual([n["ssid"] for n in nets], ["Home:5G", "Back\\slash", "Cafe"])
        self.assertTrue(nets[0]["active"])
        self.assertTrue(nets[1]["known"] and nets[1]["secure"])
        self.assertFalse(nets[2]["secure"])


class Commands(unittest.TestCase):
    def test_run_rc_reports_failure_and_missing_tool(self):
        ok, _out, err = cc.run_rc("sh", "-c", "echo bad >&2; exit 3")
        self.assertFalse(ok)
        self.assertEqual(err, "bad")
        ok, _out, err = cc.run_rc("no-such-command-zeroai")
        self.assertFalse(ok)
        self.assertIn("not available", err)

    def test_run_rc_timeout(self):
        ok, _out, err = cc.run_rc("sleep", "5", timeout=0.2)
        self.assertFalse(ok)
        self.assertIn("too long", err)

    def test_password_never_on_a_command_line(self):
        calls = []
        real = cc.subprocess.run
        def spy(cmd, *a, **k):
            calls.append(list(cmd))
            return real(["true"], *a, **k)
        with mock.patch.object(cc.subprocess, "run", spy):
            try:
                cc.join_secured("Home", "s3cret-pass-123", timeout=1)
            except Exception:
                pass  # no NetworkManager in the test machine is fine; only argv matters
        self.assertFalse(any("s3cret-pass-123" in " ".join(c) for c in calls))
        self.assertNotRegex(SRC.read_text(), r'"nmcli"[^\n]*"password"')


class FakeProfile:
    def __init__(self):
        self.deleted = False

    def delete_async(self, *_):
        self.deleted = True


class FakeActive:
    def __init__(self, states):
        self.states, self.profile = list(states), FakeProfile()

    def get_state(self):
        return self.states.pop(0) if len(self.states) > 1 else self.states[0]

    def get_connection(self):
        return self.profile


class FakeDevice:
    def __init__(self, kind):
        self.kind = kind

    def get_device_type(self):
        return self.kind


class FakeClient:
    """Stands in for NM.Client: records the connection it is given and answers like NetworkManager."""
    def __init__(self, NM, wifi=True, active=None, error=None, answer=True):
        self.devices = [FakeDevice(NM.DeviceType.ETHERNET)] + ([FakeDevice(NM.DeviceType.WIFI)] if wifi else [])
        self.active, self.error, self.answer, self.sent = active, error, answer, None

    def get_devices(self):
        return self.devices

    def add_and_activate_connection_async(self, conn, dev, _specific, _cancel, callback, data):
        self.sent = conn
        if self.answer:
            src = cc.GLib.idle_source_new()
            src.set_callback(lambda *_: callback(self, "result", data) or False)
            src.attach(cc.GLib.MainContext.get_thread_default())

    def add_and_activate_connection_finish(self, _res):
        if self.error:
            raise cc.GLib.Error(self.error)
        return self.active


class WifiJoin(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        try:
            cc.gi.require_version("NM", "1.0")
            from gi.repository import NM
        except (ValueError, ImportError):
            raise unittest.SkipTest("libnm (gir1.2-nm-1.0) not installed")
        cls.NM = NM

    def sent_secret(self, client):
        conn = client.sent
        return (bytes(conn.get_setting_wireless().get_ssid().get_data()).decode(),
                conn.get_setting_wireless_security().get_psk())

    def test_success_sends_ssid_and_password_to_networkmanager(self):
        A = self.NM.ActiveConnectionState
        client = FakeClient(self.NM, active=FakeActive([A.ACTIVATING, A.ACTIVATED]))
        self.assertEqual(cc.join_secured("Home:5G", "correct-horse", timeout=5, client=client), (True, "Connected to Home:5G."))
        self.assertEqual(self.sent_secret(client), ("Home:5G", "correct-horse"))
        self.assertFalse(client.active.profile.deleted)

    def test_wrong_password_fails_and_removes_the_profile(self):
        A = self.NM.ActiveConnectionState
        client = FakeClient(self.NM, active=FakeActive([A.ACTIVATING, A.DEACTIVATED]))
        ok, msg = cc.join_secured("Home", "wrong-password", timeout=5, client=client)
        self.assertFalse(ok)
        self.assertIn("password", msg)
        self.assertTrue(client.active.profile.deleted)

    def test_networkmanager_error_is_reported(self):
        client = FakeClient(self.NM, error="Not authorized to control networking.")
        self.assertEqual(cc.join_secured("Home", "whatever-pass", timeout=5, client=client),
                         (False, "Not authorized to control networking."))

    def test_no_answer_times_out(self):
        client = FakeClient(self.NM, answer=False)
        self.assertEqual(cc.join_secured("Home", "whatever-pass", timeout=1, client=client),
                         (False, "NetworkManager did not answer."))

    def test_no_wifi_adapter(self):
        client = FakeClient(self.NM, wifi=False)
        self.assertEqual(cc.join_secured("Home", "whatever-pass", timeout=1, client=client), (False, "No Wi-Fi adapter found."))
        self.assertIsNone(client.sent)


class JoinFeedback(unittest.TestCase):
    """What the person sees after a join attempt."""
    def ui(self):
        return mock.Mock(spec=["show_main", "ask_password", "show_error", "open_wifi", "wifi_list"])

    def test_wrong_password_asks_again_with_the_reason(self):
        ui, net = self.ui(), dict(ssid="Home", secure=True, known=False)
        cc.ControlCenter.join_done(ui, net, (False, "Couldn't join. Check the password and try again."), asked=True)
        ui.ask_password.assert_called_once_with(net, "Couldn't join. Check the password and try again.")
        ui.show_main.assert_not_called()

    def test_known_network_failure_offers_retry(self):
        ui, net = self.ui(), dict(ssid="Office", secure=True, known=True)
        cc.ControlCenter.join_done(ui, net, (False, "No network with SSID 'Office' found."))
        ui.show_error.assert_called_once()
        self.assertIn("No network with SSID", ui.show_error.call_args[0][1])
        self.assertIs(ui.show_error.call_args[0][2], ui.open_wifi)

    def test_success_returns_to_main_page(self):
        ui = self.ui()
        cc.ControlCenter.join_done(ui, dict(ssid="Home", secure=True, known=False), (True, "Connected to Home."), asked=True)
        ui.show_main.assert_called_once()


class Brightness(unittest.TestCase):
    def test_failed_detection_is_not_cached(self):
        with mock.patch.object(cc, "DDC_CACHE", "/nonexistent-dir/zeroai-ddc"), \
             mock.patch.object(cc, "run", return_value=""):
            self.assertIsNone(cc.ddc_bus())
        self.assertFalse(os.path.exists("/nonexistent-dir/zeroai-ddc"))

    def test_stale_cached_bus_is_redetected(self):
        import tempfile
        with tempfile.TemporaryDirectory() as d:
            cache = os.path.join(d, "bus")
            with open(cache, "w") as f:
                f.write("3")
            def fake(*cmd, timeout=15):
                if cmd[:2] == ("ddcutil", "detect"):
                    return "Display 1\n   I2C bus:  /dev/i2c-6\n"
                if cmd[:3] == ("ddcutil", "--bus", "6"):
                    return "VCP 10 C 50 100"
                return ""
            with mock.patch.object(cc, "DDC_CACHE", cache), mock.patch.object(cc, "run", fake):
                self.assertEqual(cc.ddc_bus(), "6")
            with open(cache) as f:
                self.assertEqual(f.read(), "6")


class SampleMode(unittest.TestCase):
    def test_detail_pages_use_made_up_data(self):
        with mock.patch.object(cc, "run", side_effect=AssertionError("real command in sample mode")):
            self.assertEqual(cc.wifi_networks(), cc.SAMPLE_NETWORKS)
            self.assertEqual(cc.bt_devices(), cc.SAMPLE_DEVICES)


if __name__ == "__main__":
    unittest.main()
