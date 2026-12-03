"""Staged direct app using the packaged cooperative module, no runtime installation."""
import argparse
import builtins
import getpass
import json
import os
from pathlib import Path
import sys
import time
import warnings

from MarchSignalPython import Interaction

parser = argparse.ArgumentParser()
parser.add_argument("case", choices=("Disabled", "Control", "Input", "Getpass", "Exit7", "Eof", "Timeout"))
parser.add_argument("arguments", nargs=argparse.REMAINDER)
args = parser.parse_args()
expected_args = ["", "two words", 'literal"quote', "tail slash\\", "space and slash\\", "--flag", "unicode-\u03a9"]
if args.arguments != expected_args:
    raise RuntimeError("Argument forwarding mismatch")
if not all(s.isatty() for s in (sys.stdin, sys.stdout, sys.stderr)):
    raise RuntimeError("Native console required")
if sys.flags.isolated or sys.flags.no_site or not sys.flags.dont_write_bytecode:
    raise RuntimeError("Expected normal site initialization and -B")
# Exclusive marker detects an unintended repeated execution of this same fixture.
with Path("invocation.marker").open("x", encoding="utf-8") as marker:
    marker.write("once\n")
original_input, original_getpass = builtins.input, getpass.getpass
context_present = "MARCHSIGNAL_PYTHON_TRACE" in os.environ
adapter = Interaction.from_environment()
if context_present != (args.case != "Disabled"):
    raise RuntimeError("Unexpected cooperative context eligibility")
outcome = "NO_INPUT"
if args.case == "Control":
    print("Negative control: switch to Notepad for about 10 seconds; no INTERACTION expected.", flush=True)
    time.sleep(12)
elif args.case in ("Input", "Getpass"):
    print("Switch to Notepad after prompt, click INTERACTION, release keys, then type marchsignal-test manually. No real password.", flush=True)
    with warnings.catch_warnings():
        warnings.simplefilter("error", getpass.GetPassWarning)
        value = (adapter.input("Synthetic input: ") if args.case == "Input"
                 else adapter.getpass("Synthetic hidden input: "))
        outcome = "MATCH" if value == "marchsignal-test" else "MISMATCH"
        del value
elif args.case == "Eof":
    print("EOF: switch to Notepad, click INTERACTION, then press Ctrl+Z followed by Enter on an empty prompt.", flush=True)
    try:
        adapter.input("Synthetic EOF input: ")
    except EOFError:
        outcome = "EOFError"
    else:
        raise RuntimeError("Expected native EOF; no input contents logged")
elif args.case == "Timeout":
    print("Timeout: switch to Notepad immediately after the prompt. Do not click INTERACTION or type. The launcher will stop its own fixture.", flush=True)
    adapter.input("Synthetic timeout input: ")
    raise RuntimeError("Unexpected completion of timeout input")
elif args.case == "Disabled":
    print("Disabled control: switch to Notepad for about 10 seconds; no INTERACTION expected.", flush=True)
    time.sleep(12)
evidence = {
    "Case": args.case, "Outcome": outcome,
    "ContextPresent": context_present, "ContextConsumed": "MARCHSIGNAL_PYTHON_TRACE" not in os.environ,
    "OriginalCallablesUnchanged": builtins.input is original_input and getpass.getpass is original_getpass,
    "TraceFailed": adapter.trace_failed, "ArgsMatch": True,
    "SiteLoaded": "site" in sys.modules, "Prefix": sys.prefix, "BasePrefix": sys.base_prefix,
    "DirectLoader": type(__loader__).__name__, "DirectPackageNone": __package__ is None,
}
print(json.dumps(evidence), flush=True)
expected_outcome = {"Input": "MATCH", "Getpass": "MATCH", "Eof": "EOFError"}.get(args.case, "NO_INPUT")
if (outcome != expected_outcome
        or not evidence["ContextConsumed"] or not evidence["OriginalCallablesUnchanged"]
        or evidence["TraceFailed"] or not evidence["SiteLoaded"] or sys.prefix == sys.base_prefix
        or evidence["DirectLoader"] != "SourceFileLoader" or not evidence["DirectPackageNone"]):
    raise RuntimeError("Staged app contract failed")
if args.case == "Exit7":
    print("synthetic stderr", file=sys.stderr, flush=True)
    sys.exit(7)
print("PASS: Staged cooperative direct application.", flush=True)
