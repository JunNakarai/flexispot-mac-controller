"""Exercise the HTTP interface without opening a serial port."""
import importlib.util
import unittest
from http.client import HTTPConnection
from pathlib import Path
from subprocess import TimeoutExpired
from threading import Thread
from unittest.mock import patch

script = Path(__file__).resolve().parents[1] / "Scripts/ipad-control.py"
spec = importlib.util.spec_from_file_location("ipad_control", script)
desk = importlib.util.module_from_spec(spec)
spec.loader.exec_module(desk)


class DeskHTTPTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        class QuietHandler(desk.Handler):
            def log_message(self, *args):
                pass

        cls.server = desk.ThreadingHTTPServer(("127.0.0.1", 0), QuietHandler)
        cls.host = f"127.0.0.1:{cls.server.server_port}"
        cls.server.allowed_hosts = {cls.host}
        cls.server.access_key = "k" * 32
        cls.headers = {
            "Origin": "http://" + cls.host,
            "X-Desk": "1",
            "X-Desk-Key": cls.server.access_key,
        }
        Thread(target=cls.server.serve_forever, daemon=True).start()
        cls.addClassCleanup(cls.server.server_close)
        cls.addClassCleanup(cls.server.shutdown)

    def setUp(self):
        runner = patch.object(desk, "run")
        self.run_cli = runner.start()
        self.addCleanup(runner.stop)
        self.run_cli.return_value.stdout = b""

    def request(self, path, method="POST", **headers):
        connection = HTTPConnection(self.host, timeout=3)
        try:
            connection.request(method, path, headers={**self.headers, **headers})
            response = connection.getresponse()
            response.read()
            return response
        finally:
            connection.close()

    def test_static_files_only(self):
        for path in ("/", "/controls.css", "/controls.js", "/desk-icon.png"):
            self.assertEqual(self.request(path, "GET").status, 200)
        for path in ("/up", "/ipad-control.py", "/../README.md"):
            self.assertEqual(self.request(path, "GET").status, 404)
        self.run_cli.assert_not_called()

    def test_reject_invalid_requests(self):
        for headers in ({"Host": "other"}, {"Origin": "http://other"},
                        {"X-Desk": ""}, {"X-Desk-Key": "incorrect"}):
            self.assertEqual(self.request("/sit", **headers).status, 403)
        self.assertEqual(self.request("/repeat/stand").status, 404)
        self.run_cli.assert_not_called()

    def test_command_arguments(self):
        for name in ("sit", "stand", "preset1", "preset2", "up", "down"):
            self.assertEqual(self.request("/" + name).status, 204)
            self.assertEqual(self.run_cli.call_args.args[0], [desk.CLI, name])
        for name in ("up", "down"):
            self.assertEqual(self.request("/repeat/" + name).status, 204)
            self.assertEqual(self.run_cli.call_args.args[0], [desk.CLI, "--hold-pulse", name])

    def test_interrupt_feedback(self):
        self.assertIsNone(self.request("/sit").getheader("X-Desk-Interrupt"))
        self.run_cli.return_value.stdout = b"interrupt\n"
        self.assertEqual(self.request("/sit").getheader("X-Desk-Interrupt"), "1")

    def test_reject_overlap_and_recover_after_timeout(self):
        with desk.movement:
            self.assertEqual(self.request("/up").status, 409)
        self.run_cli.assert_not_called()
        self.run_cli.side_effect = TimeoutExpired("command", 2)
        self.assertEqual(self.request("/up").status, 503)
        self.run_cli.side_effect = None
        self.assertEqual(self.request("/down").status, 204)
