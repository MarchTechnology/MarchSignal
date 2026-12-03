"""Direct application using the test-only cooperative adapter under normal site startup."""
import argparse
import builtins
import getpass
import json
import sys
import time
import warnings

from PythonCooperativeAdapter import Interaction


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("trace")
    parser.add_argument("case", choices=("Control", "Input", "Getpass"))
    args = parser.parse_args()
    if sys.flags.isolated or sys.flags.no_site or not sys.flags.dont_write_bytecode:
        raise RuntimeError("Expected ordinary site startup with -B")
    if sys.platform != "win32" or sys.version.split()[0] != "3.12.7":
        raise RuntimeError("Unexpected audited interpreter")
    if not all(stream.isatty() for stream in (sys.stdin, sys.stdout, sys.stderr)):
        raise RuntimeError("Native console required")
    original_input = builtins.input
    original_getpass = getpass.getpass
    adapter = Interaction(args.trace)
    outcome = "NO_INPUT"
    if args.case == "Control":
        print("No input requested. Switch to another app now for about 10 seconds.", flush=True)
        time.sleep(12)
    else:
        print("Switch to Notepad after prompt, click INTERACTION, release keys, then type marchsignal-test manually. No real password.", flush=True)
        with warnings.catch_warnings():
            warnings.simplefilter("error", getpass.GetPassWarning)
            value = (adapter.input("Synthetic input: ") if args.case == "Input"
                     else adapter.getpass("Synthetic hidden input: "))
            outcome = "MATCH" if value == "marchsignal-test" else "MISMATCH"
            del value
    unchanged = builtins.input is original_input and getpass.getpass is original_getpass
    expected = "NO_INPUT" if args.case == "Control" else "MATCH"
    result = {"Case": args.case, "Outcome": outcome, "OriginalCallablesUnchanged": unchanged,
              "TraceFailed": adapter.trace_failed, "SiteLoaded": "site" in sys.modules,
              "Prefix": sys.prefix, "BasePrefix": sys.base_prefix,
              "DirectLoader": type(__loader__).__name__, "DirectPackageNone": __package__ is None}
    print(json.dumps(result), flush=True)
    if (outcome != expected or not unchanged or adapter.trace_failed or not result["SiteLoaded"]
            or result["Prefix"] == result["BasePrefix"] or result["DirectLoader"] != "SourceFileLoader"
            or not result["DirectPackageNone"]):
        raise RuntimeError("Cooperative direct fixture contract failed")
    print("PASS: Explicit cooperative Python fixture.", flush=True)


if __name__ == "__main__":
    main()
