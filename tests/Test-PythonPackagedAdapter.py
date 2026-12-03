"""Check the staged adapter's explicit environment handoff; no native prompts."""
import io
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from MarchSignalPython import Interaction

KEY = "MARCHSIGNAL_PYTHON_TRACE"


class TTY(io.StringIO):
    def isatty(self):
        return True


class ContextContract(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="MarchSignal-python-")
        self.addCleanup(temp.cleanup)
        self.trace = Path(temp.name) / "trace.jsonl"

    def test_absent_context(self):
        with patch.dict(os.environ, {}, clear=True):
            adapter = Interaction.from_environment()
            self.assertFalse(adapter.trace_failed)
            self.assertFalse(self.trace.exists())

    def test_invalid_context(self):
        with patch.dict(os.environ, {KEY: "relative.jsonl"}):
            adapter = Interaction.from_environment()
            self.assertTrue(adapter.trace_failed)
            self.assertNotIn(KEY, os.environ)

    def test_redirected_context(self):
        with patch.dict(os.environ, {KEY: str(self.trace)}), patch.multiple(
                sys, stdin=io.StringIO(), stdout=io.StringIO(), stderr=io.StringIO()):
            adapter = Interaction.from_environment()
            self.assertFalse(adapter.trace_failed)
            self.assertNotIn(KEY, os.environ)
            self.assertFalse(self.trace.exists())

    def test_consumed_once(self):
        with patch.dict(os.environ, {KEY: str(self.trace)}), patch.multiple(
                sys, stdin=TTY(), stdout=TTY(), stderr=TTY()):
            first = Interaction.from_environment()
            second = Interaction.from_environment()
            self.assertFalse(first.trace_failed)
            self.assertFalse(second.trace_failed)
            self.assertNotIn(KEY, os.environ)
            self.assertTrue(self.trace.exists())
            self.assertEqual(len(self.trace.read_text(encoding="utf-8").splitlines()), 1)


if __name__ == "__main__":
    unittest.main(verbosity=2)
