# Decisions

- D001: direct .NET OnActivated delegate, not Register-ObjectEvent or an external URI protocol; prior Windows tests supported this decision.
- D002: opaque token routing with PID/start-time/HWND/owner validation; callback can arrive in a different process.
- D003: avoid simulated keyboard input, permanent hotkeys, foreground-lock registry changes and administrator rights.
- D004: keep profile loader modular and preserve existing configuration; legacy files retained for rollback.
- D005: main holds renamed stable-intended baseline; feature branch for Read-Host. Do not promote candidate until Windows tests pass.
- D006: repository checkout is the update source; explicit fast-forward only. No remote script execution at startup.

- D007: local-first validation. Required gates are local source/contract tests and interactive Windows acceptance, including rollback when installer changes. GitHub Actions is optional, manual dispatch only; no routine push/PR builds or documentation-only runs. Operator requested minimizing unnecessary Actions usage; workflow #17 never started due to account billing lock. Preserve historical failure evidence; do not describe hosted CI as passed. Use hosted automation only for a concrete need. No billing or organization policy changes.
- D008: promote the accepted rc.4 implementation to v1.1.0 without runtime logic changes; final version label verification and release tag follow. Do not require repetition of the entire runtime suite for documentation/version-label-only changes.

- D009: M3 starts with non-invasive opt-in probes. Do not infer generic input waits from command duration or inactivity, alter native confirmation semantics, replace ConsoleHost, patch private PowerShell internals or intercept credentials. Explicit scoped instrumentation is a separate capability from automatic detection. Promote only evidence-supported scope.

- D010: M3-A verified that native confirmation, mandatory binding and direct host choice bypass the current proxy, while explicit scoped monitoring works for direct choice. M3-B tests cooperative scopes before deciding product scope. Do not enable command-wide monitoring automatically: it can notify during ordinary processing with no prompt. Retain stable v1.1.0 until a justified candidate exists.

- D011: M3-B accepted. Deliver only explicit opt-in interaction scopes in the candidate; do not claim automatic prompt detection. Separate config and neutral notification label, one scope monitor for nested operations in the same runspace. Defer generic host interception until a reliable supported extension point is established. Main unchanged.

- D012: M3-C and M3-D acceptance passed. Promote the explicit scope feature to v1.2.0 with unchanged accepted runtime logic except two version labels. Do not claim transparent prompt detection or universal reliability; generic host interception remains deferred. Require final local source/install/smoke and annotated tag, not hosted CI. M4 prioritizes application-specific automatic integration.

- D013: record final v1.2.0 acceptance; M3 complete for explicit scopes. Plan update availability notification after planned interaction features stabilize. Prefer cached, non-blocking checks of published stable tags from official origin, terminal output, no auto-update and no routine Actions. Command names, interval and UI remain proposals; no implementation in stable v1.2.0.

- D014: M4 begins with local CLI inventory and application-specific feasibility. No generic stdin/stdout interception, automatic answers, global NODE_OPTIONS, or modification of package-manager installations. Require evidence of actual prompt lifecycle, native semantics and negative controls before automatic integration; unsupported apps remain documented. M5 update notices deferred until stable.

- D015: use a version/fingerprint-gated, explicitly launched diagnostic npm process to test a specific library promise boundary. Not a production hook or generic detector; preserve existing node/npm functions. No global environment change, no actual third-party package download. Require positive/negative controls and native semantics before any integration.

- D016: M4-B1 exact npm promise-boundary diagnostic accepted (4/4). Reuse stable scope monitor via an isolated parent runspace for M4-B2; no installed changes. Bridge metadata only, no auto-answers, no global preloads. A successful test bridge is not a production npm integration.

- D017: accept M4-B2 bridge on exact fixture; separate launcher compatibility from event lifecycle hardening. Validate sequential trace state and preserve existing user functions before choosing any production launch path. No automatic interception claim, no installed changes. Reject overlapping events and malformed/replayed traces in the diagnostic.

- D018: actual launcher test may temporarily set a process-local preload only in an explicit controlled offline diagnostic, with exact entry/fixture guards and finally restoration. This does not authorize a persistent or session-wide production preload. Preserve existing custom functions, no automatic retry or answer capture. Production integration requires a separate decision on safe per-child launch boundaries.

- D019: require presence-aware environment snapshot/restore and explicit absent-name removal. Failed diagnostic cleanup blocks launcher acceptance; do not bypass preconditions or interpret blocked cases as launcher failures. No persistent preload.

- D020: accept actual launcher retest 13/13. Test per-child diagnostic context through Node CLI flags rather than process-wide environment mutation. No automatic replacement of custom launcher functions. Require proof of descendant isolation and supported native behavior before production integration.

- D021: per-child diagnostic must preserve Windows path strings across dotenv serialization. Use single-quoted values with explicit delimiter rejection; add actual writer round-trip tests and fixed guard status codes, retain native fail-open behavior. No broadening of eligibility guards.

- D022: accept the isolated fixture context/lifecycle result separately from foreground activation. Preserve focus retry guards and stable runtime; compare previously accepted launcher and ordinary Read-Host against isolated launcher under matched conditions before deciding whether changes are justified. Do not count a harness Pass as foreground success or claim a causal link to isolation.

- D023: proceed with per-child integration design independently of shared foreground reliability. Record isolated retest success and all historical failures; no safety guard relaxation. Use bounded read-only window metadata diagnostic, and retain shared focus verification as a release gate. No automatic replacement of custom launchers or global preload.

- D024: capture bounded callback-time metadata to distinguish Windows Shell window class and input guard status without logging raw input or arbitrary window metadata. Preserve foreground policy, bounded retries and taskbar fallback; do not claim a foreground fix from diagnostic changes. Validate on next installed candidate, not stable v1.2.0.

- D025: cooperative native launch adapter first, source-only and explicitly opted in; exact-version/fingerprint and callsite gating, no automatic replacement of user functions. Preserve native operation once, no retry even on startup failure. Require runtime integration tests before installer/profile wiring.

- D026: source contracts at 91db3b2 PASS. Wire explicit candidate adapter and lifecycle metadata into installer with optional file tracking and version 1.3.0-rc.1; no custom command replacement. Fix overly restrictive stack formatter assumption, validate exact caller on Windows. Require installer rollback and separate foreground acceptance before promotion.

- D027: accept installed rc.1 runtime 18/18 for explicit adapter. Preserve prior focus failures; audit actual stock shim fingerprints, prefix selection and argument mode before cooperative launcher changes. Never silently bypass global-prefix selection or replace existing JSON-aware functions/vendor shims. No installer changes at this gate.

- D028: avoid assigning to PowerShell automatic Matches variable in launcher audit; require Boolean JSON contract on actual audit output before launcher integration. Diagnostic-only fix.

- D029: accept active shim audit. Source-only conservative launch-plan resolver before any profile integration, recheck prefix/version per invocation and retain original launcher for unsupported cases. Never shadow npx.ps1 without preserving its original invocation and pipeline semantics. No vendor modifications or persistent preload.

- D030: fix missing cooperative probe parameter delimiter and avoid automatic Error variable collision in source parser diagnostics; report full path, line and column. Retain source validation as a blocking gate before live fixture execution.

- D031: accept C2-C2 8/8; test temporary local copy of exact audited npm profile function before persistent opt-in wiring. Preserve MarchJson precedence and original native route, require conservative invocation shape, verify original function unchanged. Defer npx automatic wiring until argument semantics supported.

- D032: temporary profile candidate routes correctly, but verification in same Function provider scope failed. Use lexical child-scope declaration and natural unwind, then verify original hash/options and preserve exit; regression test normal/exception paths. No claim of acceptance until full probe passes.

- D033: accept temporary npm runtime/identity; preserve focus guards after CORE_WINDOW timeout. Explicit hash-gated profile opt-in with preview and installer backup; no default custom launcher replacement. Foreground and rollback remain separate gates.

- D034: accept persistent npm rc.2 15/15. Verify actual MarchJson/native reference output and exits using isolated offline project and existing whitelist, without modifying registry/profile. Require read-only rollback preflight before actual restore; retain shared foreground gate.

- D035: accept actual MarchJson regression; correct rollback preflight to compare package files to their pinned installation commits, including expected README change. Require exact shared user-file equality and reject unexplained differences before restoring.

- D036: accept pinned rollback preflight. Perform actual rollback round trip with independent verified rc.2 snapshot and recovery in finally; require byte-exact profile/package restoration and removal of rc.2-only files. Do not conflate disk restoration with rc.1 runtime startup. Preserve recovery snapshot.

- D037: accept actual rollback round trip and rc.2 restart. For npx, establish literal argument parity using exact stock shim in disposable fixtures before any automatic interception; do not assume generic function forwarding preserves stock reparse semantics. No vendor edits or persistent changes at this gate.

- D038: accept npx literal parity 8/8; validate real runtime at the original shim's native boundary through a temporary vendor-derived copy and scoped alias. Preserve original prefix selection and fallback, no profile/vendor edits or arbitrary user invocation evaluation. Automatic persistent deployment remains separate.

- D039: accept temporary npx Accept/Yes runtime contracts; N06 reported pass pending raw log. Retain shared foreground safety gate. Evaluate public post-command lookup API using disposable stock-derived argv fixtures before any persistent npx routing, rather than fixed alias or generic argument replay. Refuse existing lookup handlers; no production hook enabled.

- D040: accept lookup feasibility and N06 raw evidence. Test actual runtime with scoped owned post-lookup handler, no profile edits; guard exact original/candidate bytes, refuse foreign handlers and remove only own delegate. No persistent hook yet.

- D041: accept scoped actual npx lookup runtime N07–N09 (3/3), including N08 cross-process DESKTOP_SHELL foreground activation. Retain historical CORE_WINDOW failure and shared release gate. Before persistent installation, verify command discovery metadata, invocation/pipeline parity, overhead, and actual isolated FNM changes; do not assume temporary handler success proves persistent compatibility. No runtime or profile changes at this checkpoint.

- D042: accept synthetic metadata/invocation routing and cleanup; do not infer causal overhead from single ordered Get-Command timing. Use paired actual synthetic invocation timing and isolated existing-version FNM switch with real vendor fallback parity (adapter absent), verify inherited root unchanged. Treat same-path alternate redirection as an unresolved compatibility finding, not automatic integration approval. No persistent/profile/vendor changes.

- D043: record paired benchmark complete and isolate FNM diagnostic setup failure from lookup acceptance. Remove inherited multishell environment variable by provider deletion, assert absence and recheck child root before each switch. No installed changes; repeat corrected FNM diagnostic, not unchanged benchmark. Persistent integration remains gated.

- D044: record actual same-path FNM alternate bypass failure (identical npx shim bytes/path, redirects 1/1/1), separately accept isolated switching and limited vendor --version fallback parity. Require a test-only runtime identity snapshot and conservative per-match recheck of resolved root, executable metadata and small npm files; reject missing/changed identity, require alternate bypass in retest, preserve ownership and native fallback. Not a cryptographic executable integrity guarantee; no persistent hook or installer changes. Guard-specific cost and actual bridge regression remain gates.

- D045: accept guarded same-path FNM runtime identity and regression evidence; preserve historical unguarded failure. Repeat actual N07–N09 with guard and measure baseline/unguarded/guarded invocation costs using private copied runtime files, rotating mode order. Persistent registration and release remain gated; no installed changes.

- D046: accept guarded timing and automated N07-R–N09-R contracts, preserve operator checklist 14/15 and investigate N07-R discrepancy before persistent wiring. Completion toast may be legitimate; do not classify unseen notification from callback logs or make speculative runtime changes. No repeat of successful benchmark or other cases needed.

- D047: operator clarified N07-R observation was permissible SUCCESS/COMPLETION; reconcile 15/15 without changing completion logic. Prepare rc.3 opt-in session-lifetime npx routing (default off), shared tested primitives, owned handler/candidate lifecycle and installer tracking. Validate source and disposable lifecycle before installation; preserve native and custom launchers. No stable promotion or Actions; shared foreground gate open.

- D048: accept rc.3 source/disposable lifecycle evidence; proceed with local install default-off, preserve existing profile and config bytes and retain installer backup. Add installed persistent npx probe mode, separate actual persistent runtime and rollback acceptance. No npm profile repatching, stable promotion or hosted Actions.

- D049: accept rc.3 installation/default-off 15/15 and verified rc.2 rollback backup; proceed with explicit npx opt-in and installed runtime tests, without reinstalling or altering custom profile/vendor. Startup persistence and rollback remain separate gates.

- D050: accept installed opt-in and seven distinct persistent runtime scenarios, retain operator 20/20 but reconcile transcript coverage to 19/20 because P04 repeated and P05 absent. Run only P05 before lifecycle/startup/rollback; do not treat redirect count alone as scenario coverage. No runtime changes.

- D051: accept P05 native passthrough and reconcile persistent runtime acceptance to 20/20, eight distinct cases and nine executions. Proceed with actual installed disable/re-enable and startup persistence; keep rollback and shared foreground gates independent. No runtime changes or stable promotion.

- D052: accept installed lifecycle/startup 14/14; record uncontrolled whole-profile startup timing observations for M6, not a measured npx cost. Perform rc.3 -> rc.2 -> rc.3 verified snapshot round trip using checkout rc.3 installer, preserve exact opted-in config and backups. No source change, stable promotion or Actions; shared CORE_WINDOW open.

- D053: preserve partial rollback R01-R04 PASS and R09 preflight stop at rc.2; intermediate R05-R08 evidence absent. Resume from verified rc.2 using preserved checkpoint and rc.3 recovery snapshot; no source fix until evidence of defect. No repeat R01-R04.

- D054: accept R05-R07; snapshot hashes pass but raw JSON boolean preflight stops before restore. Validate effective config through hash-verified snapshot loader (default-true keys may be absent); retain raw presence diagnostics and exact config bytes. Resume only R08 then R09-R11; no installer/runtime source changes.

- D055: accept R08 with 22/22 verified files and exact profile/config restoration. Confirm missing InteractionEnabled is a valid default-true config omission, not an installer defect. Restart and run R09-R11 before closing rollback acceptance; retain backups and checkpoint.

- D056: accept rc.3 rollback round trip 15/15 and close persistent npx scoped acceptance; retain opted-in rc.3 and both snapshots, no stable promotion. M4-C1 starts with read-only pnpm/pnpx inventory (666dad2), no package execution or automatic integration until actual runtime and prompt boundary verified. Shared CORE_WINDOW and controlled startup benchmark remain open.

- D057: accept M4-C1 read-only inventory; primary pnpm/pnpx shims are Corepack 0.36.0, standalone secondary. Audit cache and project selection candidates separately before prompt instrumentation. No pnpm execution or persistent integration yet.

- D058: accept M4-C2-A cache inventory; pnpm 12.7.0 LKG and 12.6.0 alternate both have extensionless declared bins. Identify actual entrypoint format and package layout read-only before choosing prompt instrumentation. Do not infer JS runtime from Corepack launcher or absence of dispatcher markers.

- D059: accept M4-C2-B1; cached pnpm versions include native executable candidates. Inspect exact dispatch source and PE identity before selecting diagnostic; native file presence alone does not prove execution. No npm preload reuse, vendor modifications or persistent pnpm integration without evidence.

- D060: accept M4-C2-B2 source/PE evidence; pnpm wrapper spawns native executable with inherited stdio, so spawn lifecycle is not prompt lifecycle. Run M4-C3-A fixed version dispatch proof in private cache and explicit child Node process, no npm preload reuse or automatic prompt notifications. Native prompt feasibility remains open.

- D061: accept M4-C3-A 13/13, six fixed native version executions; spawn lifecycle is not prompt lifecycle. M4-C3-B uses private synthetic offline blocked-build fixture and manual prompt ground truth, never automatically approves builds. Native notification integration remains conditional on reliable supported prompt evidence; no vendor modifications or global hook.

- D062: accept M4-C3-B partial 8/12; actual native picker appears, but timeout prevents accepting decline and final integrity. Correct ignored stateDir fixture setting and timeout evidence handling, retry pending case only. Do not infer user-input failure or automatic detection from timeout; no vendor/global changes.

- D063: accept M4-C3-B 12/12 from combined initial and retry evidence; native prompt and explicit decline established. Explore read-only shared console input-mode telemetry as M4-C3-C, not a reliable prompt classifier. No automatic notifications unless independent positive/negative evidence supports a bounded mechanism; no mode mutation, input capture or vendor modifications.

- D064: accept M4-C3-C 14/14 telemetry, reject console mode as standalone prompt detector (669 samples, zero transitions across positive and negative cases). M4-C4-A verifies existing explicit scope fallback on private pending fixture; not automatic pnpm integration. Keep automatic native prompt detection blocked pending reliable supported evidence. No terminal replacement, input capture, polling in production or vendor changes.

- D065: accept M4-C4-A 16/16 explicit scope only, including operator-confirmed callback and trace-confirmed lifecycle. Correlate exact callback trace read-only. Automatic pnpm remains blocked (C4-B/C5/C6); advance independent M4-D1 SSH/Python inventory without invoking candidates. No automatic native prompt claims, stable promotion, vendor or runtime modifications.

- D066: accept M4-D1 inventory and exact pnpm callback correlation (24ms verified first attempt DESKTOP_SHELL). Begin explicit isolated Python input audit/wrapper comparison across three fingerprinted launchers; audit payloads ignored, no getpass or global instrumentation, no automatic Python claim. SSH remains separate.

- D067: M4-D2-A first invocation blocked at argparse by malformed optional argument forwarding. Replace optional splat with explicit literal argument invocation; retry entire input diagnostic. No Python boundary acceptance or runtime changes yet.

- D068: accept M4-D2-A actual 19/19 input cases and ten true integrity flags plus zero runspaces, but correct final mixed-type assertion before harness closure. Audit result absent on redirected success, so audit events alone are insufficient for paired lifecycle. Use typed assertion regression without repeating 19 cases; proceed with simulated cancellation and synthetic native getpass in isolated processes, no credential capture or actual Ctrl+C claim.

- D069: close M4-D2-A typed assertion regression 6/6 and accept M4-D2-B 16/16, including synthetic hidden input and 27 simulated cases. Reuse existing bounded trace consumer for fixed Python notification fixture, test-only; no automatic arbitrary-script hook or real cancellation acceptance. Require negative control, exact prompt lifecycle and callback correlation, cleanup, no credential data.

- D070: M4-D2-C1 partial 20/21 from actual logs; N01/N02 PASS, N03 bridge/callback/removal/integrity PASS but child combined validation FAIL. Separate synthetic MATCH and restoration evidence and retry N03 only, with no hidden input payload logging or production changes.

- D071: accept M4-D2-C1 cumulative 21/21; N03 retry MATCH and verified callback 20ms, all cleanup PASS. Proceed with native EOF and controlled termination of only the fixture-owned Python process after correlated SENT. Missing END is expected only for forced child death; require parent-driven cleanup. Actual Ctrl+C and parent crash not accepted; no persistent hooks or runtime changes.

- D072: accept C2-A 21/21, including actual EOF and fixture-owned forced child termination without END. Test actual Ctrl+C in separate disposable console, no control-handler mutation or signal injection. Recovery audit evidence is separate from full acceptance; parent crash and automatic launcher integration remain open.

- D073: accept actual N06 KeyboardInterrupt and parent recovery cleanup evidence; keep strict C2-B 17/18 until omitted Python resolution and executable hash checks are verified read-only. Do not repeat Ctrl+C; no full uninterrupted harness or parent-crash acceptance. No production changes.

- D074: close C2-B 18/18 using final identity and exact callback correlation (31ms, DESKTOP_SHELL). Proceed with fixed direct-vs-runpy script compatibility at ordinary site startup; report execution metadata differences separately, do not assert transparent or automatic integration. No runtime modifications or global Python hooks.

- D075: accept D2-D1 18/18, 12/12 selected parity pairs with 12 metadata differences. Reject transparent runpy replacement; test explicit import and direct invocation with instance-level input/getpass delegation, bounded metadata-only trace and existing consumer. No global hooks, production installation or arbitrary-script claims.

- D076: accept D2-D2-A 27/27 including nine contract tests and three native direct cooperative cases. Stage explicit module and native PowerShell launcher with child-only context; do not integrate installer/profile until staged acceptance. No transparent automatic Python interception, no global hooks, trusted cooperative applications only; preserve native exit and no retry.

- D077: accept D2-D2-B1 30/30; stage rc.4 installed explicit Python launcher and module with default-off Boolean configuration, existing hooks preserved, exact snapshot and fresh-session installation gate. No stable release or automatic interception; verify default-off before opt-in and test rollback with rc.4 installer.

- D078: accept B2-A installed rc.4 default-off 22/22; preserve exact rc.3 backup and checkpoint. Enable only PythonIntegrationEnabled and test existing installed probes; npx reload rebuild is expected, per-scenario integrity must remain unchanged. No reinstall, release or production source modification for this gate.

- D079: accept B2-B installed Python opt-in 28/28. Test explicit disable/re-enable and fresh-session persistence against original install snapshot; require exact enabled config hash restoration and owned npx candidate cleanup. Preserve original rollback checkpoint and no installed runtime changes.

- D080: accept B2-C lifecycle L01–L05 and disabled passthrough. L06 callback/notification/cleanup and all 12 integrity flags PASS, but fixture returned MISMATCH because operator typed `masrchsignal-test` instead of required `marchsignal-test`, causing expected exit0/actual1. Keep B2-C pending; retry only installed Input with exact text, no source or runtime edits.

### M4-D2-D2-B2-C operator lifecycle result — 2026-12-03

Operator `e778efa`: repository sync/diff and lifecycle harness parser PASS. L01 Disable PASS in PID45780: PythonIntegrationEnabled false, launcher remains available, npx active, npm cooperative, Git/Read-Host/completion active, old npx candidate removed/new registered, unrelated config unchanged, installed package 22/22 and original backup snapshot 22/22, profile/Python identity/install checkpoint unchanged, zero monitor runspaces. L02 installed Disabled probe PASS: no context/trace/bridge/callback/monitor, passthrough exit0, single invocation and all 12 integrity flags true. L03 Enable PASS in same PID: PythonIntegrationEnabled true, all hooks active, candidate rotated, exact pre-disable enabled config SHA256 restored, 22/22 installed and backup hashes, zero runspaces. L04 fresh PowerShell restart completed; L05 VerifyFresh PASS in PID9916, previous PID45780 exited, enabled config persisted, stale candidate removed, all hooks active, 22/22 package+backup, profile/Python identity and original install checkpoint unchanged, zero runspaces.

L06 Input bridge itself worked: READY/BEGIN/END, one monitor start/stop, active0, callback monitor mi-df6c25227ebf4 verified first attempt in 21ms, notification removed, DISPOSED, 12/12 integrity flags all true, temp directory removed, zero runspaces, single invocation. However operator typed `masrchsignal-test` rather than fixture's exact expected `marchsignal-test` (tests/PythonPackagedApplication.py line 43); fixture correctly reported MISMATCH, raised RuntimeError, actual exit1 vs expected0. Aggregate probe Pass=false solely due application contract/exit mismatch, not runtime integrity or callback failure. Operator checklist 25/26; classify L06 runtime integrity 12/12 as PASS because all 12 emitted booleans are true, while L06 end-to-end MATCH remains pending. Source integrity PASS. Do not edit runtime or harness; rerun only `.	estsInvoke-PythonPackagedProbe.ps1 -Case Input` in fresh PID9916 and enter exactly `marchsignal-test` after clicking INTERACTION, release keys before typing. Then record callback, MATCH, exit0, cleanup and integrity. B2-C not accepted until exact input regression passes. B2-D rollback round trip, installed abnormal exit/cancellation, CORE_WINDOW remain open; no stable release, automatic Python/pnpm interception, or hosted Actions.

- D081: close B2-C 26/26 following exact input retry. Before actual rollback, preserve a separately verified 24-file enabled rc.4 recovery snapshot; use rc.4 checkout installer for rc.3 restore and rc.4 reinstall, require fresh sessions, exact original/default-off then enabled config restoration, final native input regression. Keep original checkpoints and backups intact.

- D082: accept B2-D rollback round trip 29/29; keep all three verified backups and checkpoints. Test installed launcher native EOF and its own bounded timeout cleanup before installed Ctrl+C regression. Distinguish timeout exception and restored prior LASTEXITCODE from normal child exit. No runtime/config/installer changes.

- D083: accept B2-E1 25/25; test actual installed launcher Ctrl+C using isolated disposable console, verified main console nonmembership, direct audited CPython312 and same-session recovery evidence. Require actual KeyboardInterrupt and cleanup evidence; do not invent exit status or accept missing evidence. No installed runtime changes.

- D084: accept installed actual Ctrl+C 26/26 with canceled parent pipeline, sentinel73 preserved and no assumed child exit code. Close planned cooperative Python scope, proceed offline SSH keygen ground truth and read-only console-mode comparison before any automatic detection; no real keys/credentials, server connections, global askpass or trust modifications.

- D085: accept offline SSH boundary 18/18; two native raw intervals are candidate telemetry only. Compare native overwrite decline and deliberately synthetic bounded raw-without-input control in a disposable console; no runtime detector or mode mutation, no real credentials or SSH connections.

- D086: accept SSH specificity 22/22; reject raw-mode-only automatic prompt detection based on native overwrite false negative and synthetic raw false positive. Verify existing explicit operation scope with native keygen passphrase and overwrite decline; no global SSH hooks or input interception.

- D087: accept offline explicit SSH scope 25/25. Do not promote it to automatic SSH prompt detection. Begin Plink 0.85 metadata-only capability gate and existing local fixture inventory; no credentials, network or configuration changes. Select a loopback authentication fixture only after capability evidence.

- D088: accept Plink capability 17/17. Prefer already-running Ubuntu for local fixture readiness, then explicit local Docker Linux engine; no starting stopped distro or service, install, image pull, container launch, SSH connection or trust changes in C2-A. Require isolated synthetic fixture and loopback proof separately before authentication. No automatic prompt claims.

- D089: C2-A remains pending after multiple WSL paths were coerced into a single invalid filename. Select one application in discovery order for both WSL and Docker, expose resolution metadata, and retry C2-A; no PATH or installed runtime changes.

- D090: accept C2-A retry 18/18, cumulative D3 100/100; UNRESOLVED is valid advisory evidence. Prefer explicit operator startup of existing Ubuntu for C2-B readiness preflight, reuse accepted inventory without modifying it, no install, service reconfiguration, SSH fixture startup or connection. Normal distro startup may activate existing configured services. Do not terminate unrelated WSL sessions. Choose fixture implementation only after actual readiness evidence.

- D091: accept WSL preflight 16/16 (D3 cumulative unchanged). Use audited Windows CPython312 and explicitly provision a disposable Paramiko 5.1.0 venv for loopback-only authentication self-test; no WSL SSH server installation, Docker startup, global packages, shell or real credentials. Validate wrong/correct synthetic password, host key match, channel denial and cleanup before any native Plink authentication. Transitive dependency versions reported, not hash-locked.

- D092: accept C2-B1 27/27 (D3 cumulative 127/127). Preserve observed dependency versions for C2-B2 native Plink batch controls. Require conservative read-only default settings guard, literal loopback, explicit synthetic host pin, disabled agent/sharing, synthetic temporary password file and negative host-key/password plus positive-auth/channel-denial controls. No real credentials or saved production session, no trust changes or automatic detection. Default settings guard is not full configuration isolation; stop on unsafe fields.

- D093: C2-B2 preflight stopped on raw Python working-tree blob mismatch despite unchanged remote B1 blobs. Retry with independent exact-byte or CRLF-to-LF-only normalization plus historical/HEAD/index/filtered Git blob equality and EOL evidence. Do not modify checkout attributes or accepted source; C2-B2 not accepted until actual native tests and integrity gates pass.

- D094: accept C2-B2 35/35 reconciled from retry log, D3 162/162. EOL-only source discrepancy resolved. Test S10 native interactive Plink with existing explicit operation scope, same pinned loopback fixture and inherited console, public synthetic password only; require callback/lifecycle, auth/channel counts and console restoration. No automatic SSH detection or production access; operator confirms visible prompt and notification.

- D095: retain S10 partial evidence but do not accept C3-A (console mode 0x1F7 to 0x01). Use a fresh disposable console for unscoped Plink control with read-only mode measurements before/after native child and parent operation. Do not write console mode, weaken S10 restoration gate or attribute cause before differential evidence; diagnostic success not counted as C3-A acceptance.

- D096: D1 diagnostic successful but initial 0x01 differs from S10 0x1F7. No causal conclusion. Explicitly opt in to a controlled test-only 0x1F7 baseline in an exclusive disposable console, preserve pre-cleanup native measurements, restore original test console mode separately in finally. No runtime mode mutation or acceptance waiver; fail closed on shared console or unmatched baseline.

- D097: accept D2 diagnostic 34/34, reproduce exact native mode loss without scope. Pilot explicit test-only recovery after owned fixture exit and scope disposal, exclusive console and exact observed known mode transition; preserve native failure and separate original mode cleanup. No global recovery or native restoration waiver; production implementation remains pending.
