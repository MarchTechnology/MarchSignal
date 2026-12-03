"""M4-D2-B: synthetic cancellation parity and real hidden input, explicitly scoped."""
import argparse
import builtins
import getpass
import json
import sys
import warnings

TOKEN = "marchsignal-test"


def observe(operation, lifecycle):
    def wrapper(*args, **kwargs):
        lifecycle.append("BEGIN")
        try:
            return operation(*args, **kwargs)
        finally:
            lifecycle.append("END")
    return wrapper


def outcome(operation):
    try:
        return "MATCH" if operation() == TOKEN else "MISMATCH"
    except (EOFError, KeyboardInterrupt, RuntimeError, getpass.GetPassWarning) as exc:
        return type(exc).__name__


def simulate(module, name, error):
    original = getattr(module, name)
    events = []

    def fixture():
        if error is not None:
            raise error()
        return TOKEN

    try:
        setattr(module, name, fixture)
        baseline = outcome(getattr(module, name))
        setattr(module, name, observe(fixture, events))
        wrapped = outcome(getattr(module, name))
    finally:
        setattr(module, name, original)
    expected = "MATCH" if error is None else error.__name__
    restored = getattr(module, name) is original
    if baseline != expected or wrapped != baseline or events != ["BEGIN", "END"] or not restored:
        raise RuntimeError("Simulated boundary parity failed")
    return {"API": name, "Mode": "SIMULATED", "Baseline": baseline,
            "Wrapped": wrapped, "Lifecycle": events, "OriginalRestored": restored}


def secure_console():
    if not (sys.stdin.isatty() and sys.stdout.isatty() and sys.stderr.isatty()):
        raise RuntimeError("Native console required for hidden input")
    original = getpass.getpass
    events = []
    print("Type ONLY the synthetic token marchsignal-test manually. Do not use a real password.", flush=True)
    print("Characters should not appear while typing. Press Enter to finish.", flush=True)
    try:
        getpass.getpass = observe(original, events)
        with warnings.catch_warnings():
            warnings.simplefilter("error", getpass.GetPassWarning)
            result = outcome(lambda: getpass.getpass("Synthetic hidden input: "))
    finally:
        getpass.getpass = original
    restored = getpass.getpass is original
    evidence = {"API": "getpass", "Mode": "NATIVE_CONSOLE", "Outcome": result,
                "Lifecycle": events, "OriginalRestored": restored,
                "InputIsTTY": sys.stdin.isatty(), "OutputIsTTY": sys.stdout.isatty(),
                "ErrorIsTTY": sys.stderr.isatty(),
                "EchoFallbackRejected": True, "EchoVisibilityRequiresOperator": True}
    print(json.dumps(evidence, indent=2), flush=True)
    if result != "MATCH" or events != ["BEGIN", "END"] or not restored:
        raise RuntimeError("Native hidden-input case failed")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--interactive", action="store_true")
    args = parser.parse_args()
    if not (sys.flags.isolated and sys.flags.no_site and sys.flags.dont_write_bytecode):
        raise RuntimeError("Require -I -S -B")
    print(json.dumps({"Version": sys.version.split()[0], "Executable": sys.executable}))
    results = [
        simulate(module, name, error)
        for module, name in ((builtins, "input"), (getpass, "getpass"))
        for error in (None, EOFError, KeyboardInterrupt, RuntimeError)
    ]
    # Exercise a simulated hidden-input fallback warning; no real fallback read.
    results.append(simulate(getpass, "getpass", getpass.GetPassWarning))
    print(json.dumps({"SimulatedCases": results, "Pass": True}, indent=2), flush=True)
    if args.interactive:
        secure_console()
    print("PASS: Cancellation simulation and scoped secure-input diagnostic; no real Ctrl+C claim.", flush=True)


if __name__ == "__main__":
    main()
