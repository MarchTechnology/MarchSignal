"""M4-D2-A: isolated synthetic input boundary; never log prompt or answer payloads."""
import argparse
import builtins
import json
import os
import subprocess
import sys

TOKEN = "marchsignal-test"

def run_case(case, wrapped):
    audit_events = []
    lifecycle = []
    original = builtins.input

    def audit(event, _args):
        # Ignore the audit payload entirely, including builtins.input/result.
        if event in ("builtins.input", "builtins.input/result"):
            audit_events.append(event)

    def observed_input(*args, **kwargs):
        lifecycle.append("BEGIN")
        try:
            return original(*args, **kwargs)
        finally:
            lifecycle.append("END")

    sys.addaudithook(audit)
    if wrapped:
        builtins.input = observed_input
    outcome = None
    try:
        if case == "control":
            outcome = "NO_INPUT"
        else:
            try:
                value = builtins.input()
                outcome = "MATCH" if value == TOKEN else "MISMATCH"
            except EOFError:
                outcome = "EOFError"
            except KeyboardInterrupt:
                outcome = "KeyboardInterrupt"
    finally:
        if wrapped:
            builtins.input = original

    return {
        "Case": case, "Wrapped": wrapped, "Outcome": outcome,
        "AuditEvents": audit_events, "Lifecycle": lifecycle,
        "InputIsTTY": sys.stdin.isatty(), "OutputIsTTY": sys.stdout.isatty(),
        "BuiltinRestored": builtins.input is original,
    }


def validate(result, expected, wrapped, case):
    expected_lifecycle = ["BEGIN", "END"] if wrapped and case != "control" else []
    if (result["Outcome"] != expected or result["Lifecycle"] != expected_lifecycle
            or not result["BuiltinRestored"]):
        raise RuntimeError("Input outcome or lifecycle mismatch")
    events = result["AuditEvents"]
    if case == "control":
        if events:
            raise RuntimeError("Unexpected input audit event")
    else:
        if events.count("builtins.input") != 1:
            raise RuntimeError("Expected exactly one input-start audit event")
        if events.count("builtins.input/result") > 1:
            raise RuntimeError("Unexpected repeated input-result event")
        if expected in ("EOFError", "KeyboardInterrupt") and "builtins.input/result" in events:
            raise RuntimeError("Unexpected successful input-result event")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--child", choices=["control", "pipe", "eof"])
    parser.add_argument("--wrapped", action="store_true")
    parser.add_argument("--interactive", action="store_true")
    args = parser.parse_args()
    if not (sys.flags.isolated and sys.flags.no_site and sys.flags.dont_write_bytecode):
        raise RuntimeError("Require -I -S -B")
    if args.child:
        result = run_case(args.child, args.wrapped)
        print(json.dumps(result))
        return

    print(json.dumps({
        "Runtime": {
            "Executable": sys.executable, "Version": sys.version.split()[0],
            "Implementation": sys.implementation.name,
            "Prefix": sys.prefix, "BasePrefix": sys.base_prefix,
            "Isolated": bool(sys.flags.isolated), "NoSite": bool(sys.flags.no_site),
            "NoBytecode": bool(sys.flags.dont_write_bytecode),
        }
    }), flush=True)
    results = []
    for case, data, expected in (
        ("control", "", "NO_INPUT"), ("pipe", TOKEN + "\n", "MATCH"),
        ("eof", "", "EOFError"),
    ):
        for wrapped in (False, True):
            command = [sys.executable, "-I", "-S", "-B",
                       os.path.abspath(__file__), "--child", case]
            if wrapped:
                command.append("--wrapped")
            child = subprocess.run(command, input=data, text=True,
                                   capture_output=True, timeout=15, check=True)
            if child.stderr:
                raise RuntimeError("Unexpected child stderr")
            result = json.loads(child.stdout)
            validate(result, expected, wrapped, case)
            if result["InputIsTTY"] or result["OutputIsTTY"]:
                raise RuntimeError("Expected redirected child streams")
            results.append(result)
        if results[-2]["AuditEvents"] != results[-1]["AuditEvents"]:
            raise RuntimeError("Audit parity mismatch")
    print(json.dumps({"RedirectedCases": results, "Pass": True}, indent=2), flush=True)

    if args.interactive:
        if not sys.stdin.isatty() or not sys.stdout.isatty():
            raise RuntimeError("Interactive case requires native console")
        print("Type ONLY the synthetic token marchsignal-test and press Enter. No personal data.", flush=True)
        result = run_case("interactive", True)
        validate(result, "MATCH", True, "interactive")
        print(json.dumps({"InteractiveCase": result, "Pass": True}, indent=2), flush=True)

    print("PASS: Synthetic Python input boundary; no notification bridge or persistent hook.", flush=True)


if __name__ == "__main__":
    main()
