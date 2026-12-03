"""MarchSignal cooperative adapter candidate; import explicitly, no global monkeypatch."""
import builtins
import datetime
import getpass
import json
import os
from pathlib import Path
import sys
import threading


class Interaction:
    @classmethod
    def from_environment(cls):
        # Consume once in the cooperating process; do not pass the trace to descendants.
        trace = os.environ.pop("MARCHSIGNAL_PYTHON_TRACE", None)
        if not trace:
            return cls()
        try:
            return cls(trace)
        except (ValueError, OSError):
            adapter = cls()
            adapter.trace_failed = True
            return adapter

    def __init__(self, trace=None):
        self._trace = None
        self._sequence = 0
        self._active = False
        self.trace_failed = False
        if trace is None:
            return
        path = Path(trace)
        if (not path.is_absolute() or path.name != "trace.jsonl"
                or not path.parent.name.startswith("MarchSignal-python-")
                or path.exists()):
            raise ValueError("Expected a new private fixture trace")
        self._trace = path
        if self._eligible():
            self._record("READY", 0, create=True)
        else:
            self._trace = None

    def _eligible(self):
        return (self._trace is not None and not self.trace_failed
                and threading.current_thread() is threading.main_thread()
                and all(stream is not None and stream.isatty()
                        for stream in (sys.stdin, sys.stdout, sys.stderr)))

    def _record(self, event, sequence, create=False):
        stamp = datetime.datetime.now(datetime.timezone.utc).isoformat(
            timespec="milliseconds").replace("+00:00", "Z")
        record = {"event": event, "id": sequence, "pid": os.getpid(), "utc": stamp}
        try:
            with self._trace.open("x" if create else "a", encoding="utf-8", newline="\n") as stream:
                stream.write(json.dumps(record, separators=(",", ":")) + "\n")
        except OSError:
            self.trace_failed = True
            return False
        return True

    def _observe(self, operation, *args, **kwargs):
        if not self._eligible() or self._active or self._sequence >= 64:
            return operation(*args, **kwargs)
        self._sequence += 1
        sequence = self._sequence
        if not self._record("BEGIN", sequence):
            return operation(*args, **kwargs)
        self._active = True
        try:
            return operation(*args, **kwargs)
        finally:
            try:
                self._record("END", sequence)
            finally:
                self._active = False

    def input(self, *args, **kwargs):
        return self._observe(builtins.input, *args, **kwargs)

    def getpass(self, *args, **kwargs):
        return self._observe(getpass.getpass, *args, **kwargs)
