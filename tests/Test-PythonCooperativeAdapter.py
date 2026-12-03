"""Deterministic cooperative adapter contract tests; no actual user input."""
import builtins
import getpass
import io
import json
from pathlib import Path
import sys
import tempfile
import threading
import unittest
from unittest.mock import patch

from PythonCooperativeAdapter import Interaction


class FakeTTY(io.StringIO):
    def isatty(self):
        return True


class AdapterContract(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory(prefix="MarchSignal-python-")
        self.addCleanup(self.directory.cleanup)
        self.path = Path(self.directory.name) / "trace.jsonl"

    def tty(self):
        return patch.multiple(sys, stdin=FakeTTY(), stdout=FakeTTY(), stderr=FakeTTY())

    def events(self):
        rows = [json.loads(line) for line in self.path.read_text(encoding="utf-8").splitlines()]
        self.assertTrue(all(set(row) == {"event", "id", "pid", "utc"} for row in rows))
        return [(row["event"], row["id"]) for row in rows]

    def test_disabled_passthrough(self):
        with self.tty(), patch.object(builtins, "input", return_value="synthetic") as original:
            adapter = Interaction()
            self.assertEqual(adapter.input("test"), "synthetic")
            original.assert_called_once_with("test")
        self.assertFalse(self.path.exists())

    def test_redirected_passthrough(self):
        with patch.multiple(sys, stdin=io.StringIO(), stdout=io.StringIO(), stderr=io.StringIO()):
            adapter = Interaction(self.path)
            with patch.object(builtins, "input", return_value="synthetic"):
                self.assertEqual(adapter.input(), "synthetic")
        self.assertFalse(self.path.exists())

    def test_sequential_and_exact_metadata(self):
        with self.tty(), patch.object(builtins, "input", return_value="synthetic") as ordinary, \
                patch.object(getpass, "getpass", return_value="synthetic") as hidden:
            adapter = Interaction(self.path)
            self.assertEqual(adapter.input("test"), "synthetic")
            self.assertEqual(adapter.getpass("hidden"), "synthetic")
            self.assertIs(builtins.input, ordinary)
            self.assertIs(getpass.getpass, hidden)
            ordinary.assert_called_once_with("test")
            hidden.assert_called_once_with("hidden")
        self.assertEqual(self.events(), [("READY", 0), ("BEGIN", 1), ("END", 1),
                                        ("BEGIN", 2), ("END", 2)])
        self.assertNotIn("synthetic", self.path.read_text(encoding="utf-8"))

    def test_exception_propagation(self):
        with self.tty():
            adapter = Interaction(self.path)
            for error in (EOFError, KeyboardInterrupt, RuntimeError):
                with patch.object(builtins, "input", side_effect=error):
                    with self.assertRaises(error):
                        adapter.input()
        self.assertEqual(self.events(), [("READY", 0)] + [
            (event, i) for i in range(1, 4) for event in ("BEGIN", "END")])

    def test_nested_passthrough(self):
        with self.tty():
            adapter = Interaction(self.path)
            with patch.object(getpass, "getpass", return_value="synthetic"):
                with patch.object(builtins, "input", side_effect=lambda: adapter.getpass()):
                    self.assertEqual(adapter.input(), "synthetic")
        self.assertEqual(self.events(), [("READY", 0), ("BEGIN", 1), ("END", 1)])

    def test_worker_passthrough(self):
        values = []
        with self.tty(), patch.object(builtins, "input", return_value="synthetic"):
            adapter = Interaction(self.path)
            worker = threading.Thread(target=lambda: values.append(adapter.input()))
            worker.start()
            worker.join(5)
            self.assertFalse(worker.is_alive())
        self.assertEqual(values, ["synthetic"])
        self.assertEqual(self.events(), [("READY", 0)])

    def test_sequence_limit(self):
        with self.tty(), patch.object(builtins, "input", return_value="synthetic"):
            adapter = Interaction(self.path)
            for _ in range(65):
                self.assertEqual(adapter.input(), "synthetic")
        rows = self.events()
        self.assertEqual(len(rows), 129)
        self.assertEqual(rows[-1], ("END", 64))
        self.assertLessEqual(self.path.stat().st_size, 16384)

    def test_trace_creation_failure(self):
        with self.tty(), patch.object(Path, "open", side_effect=OSError):
            adapter = Interaction(self.path)
            with patch.object(builtins, "input", return_value="synthetic"):
                self.assertEqual(adapter.input(), "synthetic")
            self.assertTrue(adapter.trace_failed)

    def test_end_write_failure_does_not_replace_original_exception(self):
        with self.tty():
            adapter = Interaction(self.path)

            # Inject failure only for the real END, while allowing BEGIN to write normally.
            original_record = adapter._record

            def record(event, sequence, create=False):
                if event == "END":
                    with patch.object(Path, "open", side_effect=OSError):
                        return original_record(event, sequence, create)
                return original_record(event, sequence, create)

            with patch.object(adapter, "_record", side_effect=record), \
                    patch.object(builtins, "input", side_effect=EOFError):
                with self.assertRaises(EOFError):
                    adapter.input()
            self.assertTrue(adapter.trace_failed)
            self.assertFalse(adapter._active)
        self.assertEqual(self.events(), [("READY", 0), ("BEGIN", 1)])


if __name__ == "__main__":
    unittest.main(verbosity=2)
