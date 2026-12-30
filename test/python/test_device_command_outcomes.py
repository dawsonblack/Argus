"""Protocol response tests with mocked device I/O, no physical radio required."""
import io
import json
import sys
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import AsyncMock, MagicMock, patch

from assets.scripts import bluetooth_daemon, evaluate_latex, zigbee_daemon
from zigpy.zcl import foundation


class ZigbeeOutcomeTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self.cluster = SimpleNamespace(command=AsyncMock(), read_attributes=AsyncMock())
        self.device = SimpleNamespace(
            ieee="AA:BB", endpoints={1: SimpleNamespace(in_clusters={6: self.cluster}, out_clusters={})}
        )
        self.app = SimpleNamespace(devices={"AA:BB": self.device})
        self.payload = {
            "mac_address": "AA:BB", "endpoint": 1, "cluster": 6,
            "command": 1, "request_id": 123, "synchronous": True
        }

    async def test_acknowledges_successful_zcl_response(self):
        self.cluster.command.return_value = SimpleNamespace(status=foundation.Status.SUCCESS)
        with patch.object(zigbee_daemon, "send") as send:
            await zigbee_daemon.sendCommand(self.app, self.payload)
        send.assert_called_once_with({"command_result": {
            "mac_address": "AA:BB", "request_id": 123, "status": "acknowledged"
        }})

    async def test_legacy_sequence_response_acknowledges_success(self):
        self.cluster.command.return_value = [1, foundation.Status.SUCCESS]
        with patch.object(zigbee_daemon, "send") as send:
            await zigbee_daemon.sendCommand(self.app, self.payload)
        self.assertEqual(send.call_args.args[0]["command_result"]["status"], "acknowledged")

    async def test_unconfirmed_if_no_explicit_status(self):
        self.cluster.command.return_value = None
        with patch.object(zigbee_daemon, "send") as send:
            await zigbee_daemon.sendCommand(self.app, self.payload)
        send.assert_called_once_with({"command_result": {
            "mac_address": "AA:BB", "request_id": 123, "status": "dispatched"
        }})

    async def test_rejected_response_returns_correlated_failure(self):
        self.cluster.command.return_value = SimpleNamespace(status=foundation.Status.FAILURE)
        with patch.object(zigbee_daemon.sys, "stdin", io.StringIO(json.dumps(self.payload) + "\n")):
            with patch.object(zigbee_daemon, "send") as send:
                await zigbee_daemon.stdinLoop(self.app)
        result = send.call_args.args[0]["command_result"]
        self.assertEqual(result["status"], "failed")
        self.assertEqual(result["request_id"], 123)
        self.assertIn("Zigbee command rejected", result["error"])

    async def test_timeout_returns_correlated_timeout(self):
        self.cluster.command.side_effect = TimeoutError()
        with patch.object(zigbee_daemon.sys, "stdin", io.StringIO(json.dumps(self.payload) + "\n")):
            with patch.object(zigbee_daemon, "send") as send:
                await zigbee_daemon.stdinLoop(self.app)
        result = send.call_args.args[0]["command_result"]
        self.assertEqual((result["status"], result["request_id"]), ("timed_out", 123))

    async def test_direct_write_remains_asynchronous(self):
        self.cluster.command.return_value = SimpleNamespace(status=foundation.Status.SUCCESS)
        with patch.object(zigbee_daemon, "send") as send:
            await zigbee_daemon.sendCommand(self.app, {**self.payload, "synchronous": False})
        send.assert_not_called()


class BluetoothOutcomeTests(unittest.IsolatedAsyncioTestCase):
    async def test_gatt_acknowledgment_error_and_timeout_return_request_ids(self):
        client = MagicMock()
        client.is_connected = True
        client.__aenter__ = AsyncMock(return_value=client)
        client.__aexit__ = AsyncMock(return_value=False)
        client.write_gatt_char = AsyncMock(side_effect=[None, RuntimeError("Rejected"), TimeoutError()])
        client.read_gatt_char = AsyncMock(side_effect=RuntimeError("Read rejected"))
        commands = [
            {"mac_address": "AA:BB", "uuid": "test", "command": [1],
             "request_id": i, "synchronous": True}
            for i in range(1, 4)
        ]
        commands.append({**commands[0], "request_id": 4, "command": "read"})
        input_stream = io.StringIO("".join(json.dumps(command) + "\n" for command in commands))
        output_stream = io.StringIO()
        with patch.object(bluetooth_daemon, "BleakClient", return_value=client):
            with patch.object(bluetooth_daemon.sys, "stdin", input_stream):
                with redirect_stdout(output_stream):
                    await bluetooth_daemon.connectAndListen("AA:BB", None, None, [])
        results = [event["command_result"] for event in map(json.loads, output_stream.getvalue().splitlines())
                   if "command_result" in event]
        self.assertEqual([(x["request_id"], x["status"]) for x in results],
                         [(1, "acknowledged"), (2, "failed"), (3, "timed_out"), (4, "failed")])
        self.assertEqual(results[1]["error"], "Rejected")
        self.assertEqual(results[3]["error"], "Read rejected")
        self.assertEqual(client.write_gatt_char.await_count, 3)
        client.write_gatt_char.assert_awaited_with("test", bytearray([1]), response=True)


class MathOutcomeTests(unittest.TestCase):
    def test_worker_timeout_returns_timeout_status(self):
        with patch.object(evaluate_latex.subprocess, "run", side_effect=evaluate_latex.subprocess.TimeoutExpired("python", 10)):
            outcome = evaluate_latex.run_with_timeout("1+1")
        self.assertEqual(outcome["status"], "timed_out")
        self.assertFalse(outcome["ok"])

    def test_worker_infrastructure_failures_are_logged_without_changing_outcome(self):
        error_cases = [
            (OSError("Missing executable"), "Could not start mathematical worker"),
            (evaluate_latex.subprocess.CalledProcessError(1, "python"),
             "Mathematical worker exited with status 1"),
            (ValueError("Invalid JSON"), "Invalid mathematical worker JSON response"),
        ]
        for error, expected_message in error_cases:
            with self.subTest(error=error):
                with patch.object(evaluate_latex.subprocess, "run", side_effect=error):
                    with self.assertLogs("Math engine", level="ERROR") as captured:
                        outcome = evaluate_latex.run_with_timeout("1+1")
                self.assertEqual(outcome, {"ok": False, "error": "Mathematical evaluation failed."})
                self.assertIn(expected_message, captured.output[0])


if __name__ == "__main__":
    unittest.main()

#python -m unittest discover -s test/python -v
