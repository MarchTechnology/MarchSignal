"""Test-only Python prompt trace producer for a fixed synthetic fixture."""
import argparse
import builtins
import datetime
import getpass
import json
import os
from pathlib import Path
import sys
import time
import warnings

TOKEN = "marchsignal-test"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("trace", type=Path)
    parser.add_argument("case", choices=("Control", "Input", "Getpass", "Eof", "Terminate", "Interrupt"))
    args = parser.parse_args()
    if not (sys.flags.isolated and sys.flags.no_site and sys.flags.dont_write_bytecode):
        raise RuntimeError("Require isolated diagnostic startup")
    if sys.version.split()[0] != "3.12.7" or sys.platform != "win32":
        raise RuntimeError("Unexpected fixture runtime")
    if not all(stream.isatty() for stream in (sys.stdin, sys.stdout, sys.stderr)):
        raise RuntimeError("Inherited interactive console required")
    trace = args.trace
    if (not trace.is_absolute() or trace.name != "trace.jsonl"
            or not trace.parent.name.startswith("MarchSignal-python-")
            or trace.exists()):
        raise RuntimeError("Unexpected private trace location")

    def record(event, sequence):
        stamp = datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")
        # Never serialize prompt, answer, exception messages, or arbitrary arguments.
        with trace.open("a", encoding="utf-8", newline="\n") as stream:
            stream.write(json.dumps({"event": event, "id": sequence, "pid": os.getpid(), "utc": stamp},
                                    separators=(",", ":")) + "\n")

    record("READY", 0)
    if args.case == "Control":
        print("Negative control: no input requested. Switch to another app now for about 10 seconds.", flush=True)
        time.sleep(12)
        print("PASS: No-input control completed.", flush=True)
        return

    module, name = (getpass, "getpass") if args.case == "Getpass" else (builtins, "input")
    original = getattr(module, name)

    def wrapped(*call_args, **call_kwargs):
        record("BEGIN", 1)
        try:
            return original(*call_args, **call_kwargs)
        finally:
            record("END", 1)

    if args.case == "Eof":
        print("EOF case: switch to Notepad, click INTERACTION, then press Ctrl+Z followed by Enter on an empty line.", flush=True)
    elif args.case == "Interrupt":
        print("Interrupt case: switch to Notepad, click INTERACTION, then press Ctrl+C once on the empty prompt.", flush=True)
    elif args.case == "Terminate":
        print("Termination case: switch to Notepad when prompted. Do not click the toast or type anything.", flush=True)
        print("The harness will terminate only its own synthetic child after observing a new SENT event.", flush=True)
    else:
        print("Synthetic token only: marchsignal-test. Do not use a real password.", flush=True)
        print("When the prompt appears, switch to Notepad, click INTERACTION to return, then type the token manually.", flush=True)
    if args.case == "Getpass":
        print("After focus returns, release all keys, then type the exact synthetic token once, without pasting or extra spaces.", flush=True)
    outcome = "UNEXPECTED"
    try:
        setattr(module, name, wrapped)
        with warnings.catch_warnings():
            warnings.simplefilter("error", getpass.GetPassWarning)
            try:
                value = getattr(module, name)("Synthetic hidden input: " if args.case == "Getpass" else "Synthetic input: ")
                outcome = "MATCH" if value == TOKEN else "MISMATCH"
                del value
            except EOFError:
                outcome = "EOFError"
            except KeyboardInterrupt:
                outcome = "KeyboardInterrupt"
    finally:
        setattr(module, name, original)
    restored = getattr(module, name) is original
    # Report independent metadata even on mismatch; never disclose the value,
    # its length, individual characters, or a hash of the hidden input.
    print(json.dumps({"Case": args.case,
                      "Outcome": outcome,
                      "OriginalRestored": restored}), flush=True)
    if not restored:
        raise RuntimeError("Fixture original callable restoration failed")
    if args.case == "Terminate":
        raise RuntimeError("Unexpected completion of termination fixture")
    expected = {"Eof": "EOFError", "Interrupt": "KeyboardInterrupt"}.get(args.case, "MATCH")
    if outcome != expected:
        raise RuntimeError("Unexpected synthetic outcome; no input contents logged")
    print("PASS: Synthetic Python input completed.", flush=True)


if __name__ == "__main__":
    main()
