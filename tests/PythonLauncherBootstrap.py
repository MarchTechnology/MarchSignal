"""Test-only bootstrap: fixed sibling payload, never execute a supplied script path."""
import os
import runpy
import sys

if len(sys.argv) < 2:
    raise RuntimeError("Missing synthetic case")
if any(s.isatty() for s in (sys.stdin, sys.stdout, sys.stderr)):
    raise RuntimeError("This diagnostic requires redirected streams")
target = os.path.join(os.path.dirname(os.path.abspath(__file__)), "PythonLauncherPayload.py")
# run_path temporarily sets argv[0] and __main__; no monkeypatch for redirected I/O.
runpy.run_path(target, run_name="__main__")
