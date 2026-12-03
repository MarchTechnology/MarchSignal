"""Fixed synthetic payload for M4-D2-D1, not a user-script launcher."""
import json
import os
import sys

case = sys.argv[1]
if case not in ("Control", "Input", "Eof", "Exit7"):
    raise RuntimeError("Unexpected synthetic case")

result = {
    "Case": case,
    "Argv": sys.argv,
    "Executable": sys.executable,
    "Version": sys.version.split()[0],
    "Prefix": sys.prefix,
    "BasePrefix": sys.base_prefix,
    "Cwd": os.getcwd(),
    "Path0": sys.path[0],
    "Name": __name__,
    "File": __file__,
    "SiteLoaded": "site" in sys.modules,
    "Flags": {
        "Isolated": bool(sys.flags.isolated),
        "NoSite": bool(sys.flags.no_site),
        "NoBytecode": bool(sys.flags.dont_write_bytecode),
    },
    "TTY": [s.isatty() for s in (sys.stdin, sys.stdout, sys.stderr)],
}
# Report semantic differences separately rather than assume runpy is transparent.
metadata = {
    "Package": __package__,
    "LoaderType": type(__loader__).__name__,
    "SpecAbsent": __spec__ is None,
}
if case in ("Input", "Eof"):
    try:
        result["Outcome"] = "MATCH" if input() == "marchsignal-test" else "MISMATCH"
    except EOFError:
        result["Outcome"] = "EOFError"
else:
    result["Outcome"] = "NO_INPUT"
print(json.dumps({"Contract": result, "ExecutionMetadata": metadata}, sort_keys=True), flush=True)
if case == "Exit7":
    print("synthetic stderr", file=sys.stderr, flush=True)
    sys.exit(7)
