"""Synthetic installed-launcher cancellation fixture. No real input or credentials."""
import builtins
import getpass
import json
import os
from pathlib import Path
import sys

from MarchSignalPython import Interaction

if sys.platform != "win32" or sys.version.split()[0] != "3.12.7":
    raise RuntimeError("Expected audited base CPython")
if sys.prefix != sys.base_prefix or not all(s.isatty() for s in (sys.stdin, sys.stdout, sys.stderr)):
    raise RuntimeError("Expected direct base interpreter with inherited native console")
if sys.flags.isolated or sys.flags.no_site or not sys.flags.dont_write_bytecode:
    raise RuntimeError("Expected ordinary site startup with -B")
with Path("invocation.marker").open("x", encoding="utf-8") as marker:
    marker.write("once\n")
original_input, original_getpass = builtins.input, getpass.getpass
context_present = "MARCHSIGNAL_PYTHON_TRACE" in os.environ
adapter = Interaction.from_environment()
if not context_present or adapter.trace_failed:
    raise RuntimeError("Expected cooperative trace context")
print("Interrupt: switch to Notepad, click INTERACTION, then press Ctrl+C once on the empty prompt.", flush=True)
try:
    adapter.input("Synthetic interrupt input: ")
except KeyboardInterrupt:
    outcome = "KeyboardInterrupt"
else:
    raise RuntimeError("Expected actual KeyboardInterrupt")
record = {
    "Case": "Interrupt", "Outcome": outcome, "ChildPid": os.getpid(),
    "OriginalCallablesUnchanged": builtins.input is original_input and getpass.getpass is original_getpass,
    "ContextConsumed": "MARCHSIGNAL_PYTHON_TRACE" not in os.environ,
    "TraceFailed": adapter.trace_failed, "SiteLoaded": "site" in sys.modules,
    "DirectLoader": type(__loader__).__name__, "DirectPackageNone": __package__ is None,
}
if (not record["OriginalCallablesUnchanged"] or not record["ContextConsumed"] or record["TraceFailed"]
        or not record["SiteLoaded"] or record["DirectLoader"] != "SourceFileLoader" or not record["DirectPackageNone"]):
    raise RuntimeError("Interrupt fixture contract failed")
# Retain only fixed metadata so recovery does not depend on parent pipeline output.
with Path("interrupt-result.json").open("x", encoding="utf-8") as stream:
    json.dump(record, stream)
print(json.dumps(record), flush=True)
print("PASS: Installed synthetic KeyboardInterrupt.", flush=True)
