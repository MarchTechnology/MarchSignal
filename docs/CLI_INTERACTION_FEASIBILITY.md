# M4 — CLI interaction feasibility

Stable v1.2.0 stays installed. Goal: automatic notification for actual application-specific interaction, without treating ordinary computation as a prompt.

## M4-A: inventory and boundaries

Run tests/Get-CliInteractionInventory.ps1 in the normal console. It resolves node/npm/npx/pnpm, obtains version output when resolution is an application or script, and inspects known npm source candidates and package versions. It does not invoke package installation or execute downloaded packages. It reports only selected metadata, marker booleans and hashes; no input, environment contents or full source. Candidate roots may differ from the real executable path with version managers and shims; missing candidates are not failure. Custom functions/aliases are reported rather than invoked. pnpm bundled/standalone builds may need separate inspection. Existing NODE_OPTIONS is not modified; version calls inherit the operator's existing environment. Do not run on an untrusted CLI installation. No production runtime changes.

## Known upstream behavior

- [npm exec / npx](https://docs.npmjs.com/cli/v11/commands/npm-exec/): missing packages can trigger confirmation; yes/no options and cache state change behavior. Command name alone is not an input-wait signal.
- [pnpm approve-builds](https://pnpm.io/cli/approve-builds): interactive approvals exist, but version and invocation matter. Do not alter approval policy or automatically approve.
- [Node readline](https://nodejs.org/api/readline.html): question has a defined answer lifecycle, but there is no generic notification event for all CLI prompts.
- [Node module hooks](https://nodejs.org/api/module.html): supported module-loading extension APIs do not by themselves provide prompt lifecycle events. Do not globally preload code, mutate CLI installations, or patch input APIs as a default solution.

## Decision gate

First identify actual versions, launchers and prompt implementation. Next choose an isolated deterministic fixture with a real interaction boundary and positive/negative controls. Require no false alerts during ordinary computation, native terminal semantics and exit codes unchanged, cancellation cleanup, no answer/credential collection, and no global NODE_OPTIONS or stdout/stdin interception. Prefer documented app-specific integration or cooperative instrumentation. If an app exposes no reliable hook, record unsupported rather than advertise automatic detection. SSH and Python are later feasibility tracks, not promised universal support. No hosted CI or installation at M4-A. M5 update availability remains queued after stabilization.

### M4-A result and M4-B1 diagnostic

Inventory at 2e1620b: six source groups PASS; Windows PowerShell 7.6.10 STA, MarchSignal 1.2.0, interactive input. Node and npm resolve to existing functions (version not invoked), npx 11.19.0 and pnpm 12.7.0 resolve to FNM scripts. npm manifest 11.19.0, libnpmexec 10.3.2, read 5.0.1; NODE_OPTIONS and CI absent. Upstream npm/cli v11.19.0 libnpmexec source imports read and awaits it in the missing-package interactive confirmation path. npm/read v5.0.1 creates a readline interface and resolves/rejects its promise on response/error. Test only the exact installed dependency fingerprints with a process-local CommonJS export substitution in an explicitly launched diagnostic npm process; this is implementation-dependent instrumentation, not a supported npm prompt extension API. No global preloads, shell function replacements or installed changes. Four isolated offline cases use a synthetic local tarball and fresh cache: baseline decline, instrumented decline, --no, --yes. The last case permits only the local synthetic package and a fixed echo command; scripts disabled. Record READY/BEGIN/END metadata only; no prompt/answer capture. No notifications yet. Verify source and actual lifecycle before selecting bridge architecture. Actual Windows results pending; pnpm separate.
