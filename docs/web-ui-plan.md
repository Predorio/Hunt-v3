# HUNT V2 Web UI Plan

**Status:** Planning only — no implementation is authorized by this document.  
**Proposed entry point:** `./web.sh --web <port>`  
**Default listener:** `127.0.0.1`  
**Target branch for this plan:** `main`

## 1. Purpose and non-goals

The proposed web interface should let an operator drive the useful parts of HUNT V2 from a browser, either instead of or alongside the existing `hunt.sh` terminal menu and `ai/hunt-ai.sh` entry point.

The browser must be a second control surface over the existing HUNT implementation, not a second implementation of HUNT's security policy. Existing scope validation, STOP checks, typed approvals, workspace locking, request limits, provider routing, and execution policy remain authoritative.

This PR is documentation only. It must add only `docs/web-ui-plan.md`. It must not add `web.sh`, server code, routes, templates, JavaScript, CSS, tests, dependencies, or modify any existing file.

The inventory below is based on the current `main` tree, especially `hunt.sh`, `core/*.sh`, `modules/*.sh`, and `ai/*.py`. The named paths are the places an implementation must revisit; this is not permission to weaken or bypass their controls.

## 2. Inventory of terminal-only safeguards

### 2.1 Menu input and confirmations in `hunt.sh`

The terminal menu is a large collection of `read -r -p` prompts. A browser cannot simply translate each prompt into an ordinary click: it must preserve the meaning, validation, and explicitness of every answer.

| Current flow | Terminal dependency / current behavior | Required web equivalent guarantee |
|---|---|---|
| Main menu and AI submenu | Reads menu choice, AI mode, workspace label, in-scope host, provider, model, and optional Gemini lab declaration from stdin. | Use explicit, validated fields and enumerated choices. Never infer a mode, host, provider, or lab declaration from a button label or stale browser state. |
| Target workspace | Reads target label, then may attach/create a target-specific tmux session. | A browser workspace view must not pretend it can attach to a terminal tmux session. Workspace selection/creation can be exposed separately; tmux remains terminal-only. |
| Session manager | Reads operation, label, host binding, expected host. | Validate labels and host bindings exactly as the CLI does. Secret entry must use a password-style field and must never be echoed, logged, put in a URL, or passed in process arguments. |
| Login/authentication | Reads target label before invoking `modules/auth.sh`. | Treat this as a high-risk credential workflow, not a normal form. Keep the complete login flow terminal-only in the first version (see section 5). |
| Reconnaissance | Reads domain, target label, and whether to use a saved auth session. | Validate domain and workspace against existing scope checks. Authenticated recon must not be enabled by a casual toggle; keep it terminal-only initially. |
| Authorized scanning | Reads target label and saved-auth yes/no. | Preserve a distinct, explicit authorization decision. Do not equate choosing a scan from a menu with authorization to run it. |
| XSStrike / Dalfox / Commix / SSTImap / SQLmap | Reads target label, URL-list path/default, crawl option, and/or saved-auth yes/no. | Resolve paths only from approved workspace-relative choices; never accept arbitrary server filesystem paths from a browser. Authenticated variants remain terminal-only initially. |
| WPScan / WAF / TLS / Amass / Naabu / fingerprint / CORS / curl | Reads target URL/host, label, URL-list path, or single URL. | Validate and scope-check every target server-side. No browser-supplied command strings, shell fragments, or arbitrary paths. |
| Offline hash analysis | Reads a hash-file path and optional label. | File upload and local filesystem access have different trust boundaries; keep arbitrary file-path operations terminal-only in the first version. |
| Evidence/report scaffold and run history | Reads a target label (history allows blank for all). | Read-only, workspace-scoped views are suitable for an early browser phase. Do not expose arbitrary paths or directory traversal. |
| STOP menu | If STOP exists, asks whether to remove it and resume; otherwise creates it and reports the emergency halt. | STOP activation should be a dedicated, prominent state-changing action. Deactivation must require a typed confirmation string (not a single click), show the exact configured STOP path/state, and be audited. |

### 2.2 Shared typed confirmation helper

- `core/common.sh:hunt_confirm` reads a response and requires the literal word `YES` to continue.
- `core/safety.sh:hunt_require_active` checks STOP and then calls that helper immediately before an active network-touching operation.
- `modules/auth.sh` uses the same typed confirmation before sending a real login request, after displaying the target and authorization reminders.
- `core/session.sh` uses the helper before deleting a stored session.

**Web guarantee:** every equivalent approval must be a separate confirmation step that requires the exact expected text (for example, `YES`) and is bound to the precise action, target, workspace, and displayed summary. A generic “Continue” click, a previously checked box, or approval carried over from another action is insufficient. The server must revalidate STOP, scope, and policy after the confirmation and immediately before starting the operation.

### 2.3 Hidden passphrases and secrets

- `core/session.sh` uses `read -r -s` for the session secret. Its stdin-based helper is an internal data pipe, not an interactive prompt.
- `modules/auth.sh` uses `read -r -s` for the login password. It then passes username/password through file descriptors rather than command-line arguments and encrypts the resulting session through `core/session.sh`; the `age` encryption tool asks for its passphrase through its controlling terminal.
- `ai/provider_vault.py` documents that the passphrase is collected by `age` from its controlling terminal. The vault also uses file locks while reading/updating encrypted credentials.
- Provider API keys are handled through the AI key-management flow; they must never be rendered back into the page or written to browser logs.

**Web guarantee:** if a future browser workflow accepts a secret, it must use a password input, POST only over the protected local origin, avoid browser/local-storage persistence, redact request and application logs, avoid query strings and process arguments, and clear the value from client state after submission. Password masking alone is not sufficient. For the first version, do not expose session-secret entry, login passwords, age passphrases, or provider-vault unlock in the browser.

### 2.4 STOP file and emergency halt

- `core/safety.sh:hunt_stop_check` refuses to start or continue when the configured STOP file exists. `HUNT_STOP_FILE` can override the default `$HUNT_ROOT/STOP`.
- Modules are expected to check STOP at startup and again before active stages; recon and scan paths recheck it during multi-stage work.
- `ai/policy.py:configured_stop_file` resolves the same configured path for AI operations. `ai/tools.py` checks STOP before tool execution, and the AI process runner monitors STOP while a child process is running and terminates the process group.
- `hunt.sh` displays a STOP warning in the menu, but that display check tests `$ROOT/STOP` directly. The stop-menu operation uses `HUNT_STOP_FILE` when configured. An implementation must not copy this display-only assumption: it must report the actual configured STOP path used by the enforcement code.
- The menu's STOP operation creates the file to halt work; removing it resumes work. The CLI explicitly reports the path and how to resume.

**Web guarantee:** show the authoritative configured STOP state and path; activation must be fast and must not wait for a browser confirmation. Deactivation is materially different and must require typed confirmation, fresh authentication, and an audit record. The server must recheck STOP before every state-changing start/approval and the underlying child processes must retain their own STOP checks. A browser disconnect must never clear STOP or resume a process.

### 2.5 Workspace locks and concurrent sessions

- `modules/recon.sh` acquires a non-blocking `flock`-based workspace lock and fails clearly if another recon run is active or the lock cannot be acquired.
- `ai/tools.py:WorkspaceLock` uses `flock` for the workspace while the agent runs tools; the descriptor is intentionally retained across exec so the lock survives into the module process.
- `ai/provider_vault.py` also uses file locks to serialize vault operations.
- `modules/auth.sh` uses a lock directory around its credential/login workflow.
- These are OS-level coordination controls, not UI conveniences. A browser and terminal may be open simultaneously; that must not allow overlapping writes or tool runs to the same workspace.

**Web guarantee:** never replace or emulate these locks only in browser state. Preserve the existing OS locks and surface a clear “workspace busy” result. Add server-side job ownership/state so duplicate form submissions, refreshes, multiple tabs, or a terminal-launched run cannot start a second conflicting job. Lock acquisition failure must fail closed; do not silently wait and then run stale approvals.

### 2.6 Live output, progress, and interactive tool behavior

- Recon stages write diagnostics and run output to workspace run logs (including the recon stdout log); the user currently sees progress in the terminal and can inspect run files afterward.
- `core/runner.sh` creates per-run/per-stage directories and status markers/logs so successful and failed stages can be distinguished.
- `modules/scan.sh` and several active modules pipe tool output through `tee` into run logs while also printing it to the terminal. The user can watch progress and see which URL is being tested.
- SQLmap and Commix have per-URL prompts (`y/n/stop`); SQLmap additionally asks for risk, test level, delay, and one-at-a-time versus batch mode.
- `modules/scan.sh` asks whether to run active nmap/ffuf stages and asks for rate limits.
- `core/nuclei_picker.sh` optionally uses interactive `fzf` multi-selection. If no usable selection is made, recon falls back to its configured severity filter; the picker is not a required authorization gate.
- AI tool execution writes stdout/stderr to stage and run logs; the AI agent also prints status and previews to its terminal.

**Web guarantee:** a browser log must show ordered, timestamped output from the actual child process, plus stage/job state and exit status. It must not fabricate progress or lose failure output. Preserve the run-log files as the durable record. For tools with per-target prompts, do not simply discard the prompt or default to “yes”; keep those tools terminal-only until an explicit non-interactive approval protocol is separately designed and reviewed.

### 2.7 Other stdin use that is not a yes/no prompt

Not every `read` or stdin operation is an operator prompt:

- Shell `while IFS= read -r` loops consume URL/host/category files and process-substitution output in recon, scan, SQLmap, and other modules. These are data pipelines and should remain internal to the subprocess.
- `core/session.sh:set-stdin` reads a secret/cookie payload from a pipe for internal use by `modules/auth.sh`; Python helpers also read that payload from stdin. This is secret-bearing IPC, not a browser input channel.
- `ai/agent.py` uses `input()` for its interactive `you>` conversation loop. Its operator question is not a yes/no confirmation.
- `ai/policy.py:run_with_stop` checks whether stdin is a TTY and tries to foreground an approved module safely. It explicitly refuses when it cannot safely foreground interactive confirmations. A web server's subprocess stdin is not a controlling terminal.
- `ai/tools.py` asks for the exact string `APPROVE` before running an individual tool.
- The AI cloud-routing flow requires the operator to inspect a redacted preview and type the exact word `SEND` before cloud transfer. This is an explicit data-disclosure consent, not a generic prompt.
- The nuclei picker uses `fzf` for terminal multi-selection, with a non-interactive fallback to the default severity scan.

**Web guarantee:** do not attach browser requests directly to arbitrary subprocess stdin. Each supported browser action needs a defined, typed request schema and explicit state transition. Keep AI chat, tool approval, cloud consent, and interactive nuclei category selection terminal-only in the first version. A future browser implementation must preserve exact `APPROVE` and `SEND` semantics as separate action-specific consent steps, never infer consent from opening the AI page.

## 3. Security model for the web server itself

### 3.1 Bind address and exposure

- Default to `127.0.0.1` only. This makes the browser interface available on the same device and avoids exposing a powerful security-testing control plane to the LAN or internet by accident.
- Do not bind to `0.0.0.0` by default, and do not silently interpret a port option as permission to listen on all interfaces.
- A future explicit option such as `--allow-remote` (or a clearly named bind-address option) must be required before binding to `0.0.0.0` or a LAN address. Print a loud warning that remote devices can reach a security-testing control surface, identify the actual address, and require the operator to acknowledge the exposure.
- Validate bind-address arguments. Reject public/network binds unless the remote-access prerequisites below are satisfied.

### 3.2 Authentication and no-auth behavior

Recommend a per-launch, cryptographically random bearer token for the initial local interface:

1. Generate it using the operating system's secure random source.
2. Display it once in the launching terminal (not in the URL, not in logs, and not in the browser page source).
3. Require it to establish a browser session; use a secure, HttpOnly, SameSite cookie where appropriate, with short lifetime and explicit logout.
4. Keep token/session state in memory, not in the repository or a world-readable config file. Do not log credentials or authorization headers.
5. Protect against DNS-rebinding and hostile cross-origin requests by validating the Host header and Origin/Referer on state-changing requests.

Even on localhost, authentication is worthwhile: other local processes, browser tabs, and malicious websites can attempt to reach loopback services. A random launch token reduces that risk.

**Fail-closed rule:** if no authentication secret/session can be established, the server may run only on loopback. Any non-loopback bind must refuse to start unless authentication is explicitly configured and remote-access prerequisites are met. It must never silently expose an unauthenticated interface on a LAN. If the user asks for remote binding without a valid credential, fail with a clear error rather than falling back to an unauthenticated listener.

For remote use, require a separately configured strong secret and recommend a trusted TLS termination or certificate configuration. Do not treat the one-time terminal token as a substitute for a secure remote deployment.

### 3.3 HTTPS/TLS

For the localhost-only default, plain HTTP on `127.0.0.1` is a reasonable first choice. A self-signed certificate adds certificate warnings and setup complexity without providing much practical protection against ordinary remote network interception on loopback. Authentication, Host/Origin checks, and strict loopback binding address the more immediate risks.

This is not a recommendation for HTTP on a LAN. Remote binding must require HTTPS (either a configured certificate/key or a deliberately supported trusted TLS proxy arrangement); refuse remote mode if TLS is absent. Never send credentials or session cookies over an untrusted network in cleartext.

### 3.4 CSRF and browser security hygiene

All state-changing endpoints (including start, stop, resume, approve, credential changes, and configuration writes) must:

- Require an authenticated session and a CSRF token that is unpredictable, session-bound, and checked server-side.
- Validate `Origin` (and, where appropriate, `Referer`) against the exact expected origin; reject missing or mismatched origins for browser mutation requests.
- Use POST (or another non-safe method) for mutations; never mutate state through GET links or image loads.
- Use SameSite cookies, restrictive content security policy, no third-party scripts/CDNs, and correct content types.
- Validate all input server-side using allowlists and fixed action identifiers. Never pass browser-supplied command text to a shell; invoke fixed executable paths with argument arrays.
- Escape output before rendering it in HTML. Tool output, findings, target names, and log lines are untrusted data.
- Apply request-size limits, timeouts, rate limits, and safe error responses. Avoid leaking filesystem paths, secrets, environment values, or tracebacks.
- Re-check STOP, scope, authorization, workspace lock, and approval immediately before starting an action; a CSRF token is not an authorization token.
- Record security-relevant events (login/logout, STOP activation/deactivation, job start/stop, approvals) without recording secrets or full credential-bearing request bodies.

## 4. Architecture sketch (no code)

### 4.1 Server technology

Recommend a small Python standard-library server, initially based on `http.server.ThreadingHTTPServer` (or a carefully serialized `HTTPServer` if the first implementation deliberately supports only one request at a time).

Reasons:

- Python is already a required part of the AI subsystem and is present in the supported environments.
- The standard library avoids introducing Flask/FastAPI/Django and their dependency/version/install burden across Termux, Debian, Kali, and Fedora.
- The first interface is a local, single-operator control surface, not a public multi-user web product.
- Static HTML/CSS/JavaScript and a small fixed set of JSON endpoints are enough for the proposed read-only-first progression.

The standard library server is deliberately minimal and has security limitations. Keep routing explicit and small; do not build a general-purpose framework or expose arbitrary filesystem serving. If later requirements materially outgrow it, evaluate a lightweight framework in a separate decision/PR with dependency and platform tests.

### 4.2 Keep existing HUNT logic as the single source of truth

Prefer subprocess invocation over importing or duplicating shell/Python internals:

- The web process should invoke fixed HUNT entry points using an argument list (not a shell command string), a controlled working directory, a minimal validated environment, and a known executable path.
- Existing modules and `ai/hunt-ai.sh`/`ai/agent.py` remain responsible for scope, STOP, rate limits, locks, redaction, provider routing, and execution policy.
- The web layer should be a thin adapter: validate the request shape, create a job record, launch an approved fixed command, capture output, and report state.
- Do not source `hunt.sh` as a library or parse its menu text as an API. It is an interactive menu program that reads stdin and starts a loop.
- Do not import AI internals and call private classes as a shortcut. Importing or duplicating policy creates a second authority path and risks bypassing checks or drifting from CLI behavior.
- Some existing commands are interactive and cannot safely run with a server's stdin. Before a command is exposed, it needs a separately reviewed non-interactive invocation contract; never pipe fabricated answers into it to make it “work.”

The server must not accept arbitrary command names, paths, flags, environment variables, or shell fragments from the browser. Use an allowlisted action-to-argv mapping.

### 4.3 Jobs and live output

Recommend Server-Sent Events (SSE) for live output:

- The server launches a child process and records a unique job ID, workspace, start time, PID/process group, status, exit code, and log location.
- stdout and stderr should be captured into the same durable run log (or clearly separated streams with stable ordering metadata). The browser receives incremental log events and job-state updates.
- SSE is simpler than WebSockets for a one-way stream from a local tool to one browser. It uses ordinary HTTP, works with browser `EventSource`, and does not require a bidirectional protocol.
- A small polling endpoint can remain as a fallback for status refresh and reconnect. The server should support reconnect/replay from a log offset or event ID so a page refresh does not lose the run.
- Browser disconnection must not kill a job by default; the operator must use an explicit stop action. Process cleanup and STOP enforcement must be handled server-side and by the existing HUNT safety mechanisms.
- Do not rely on an in-memory ring buffer as the only record. The existing run/stage logs and status markers remain the durable source of truth.

## 5. What stays terminal-only in the first version

Do not promise complete parity with `hunt.sh` or `ai/hunt-ai.sh` in the first browser release. Keep these flows terminal-only until their interaction and security contracts have been separately designed and tested:

1. **Authenticated testing and login setup:** `modules/auth.sh`, session-secret entry, saved-auth toggles, and all authenticated recon/scanning. This includes username/password handling, CSRF login setup, cookie jars, and age encryption prompts.
2. **AI agent conversation and tool approvals:** `ai/agent.py`'s interactive chat loop, exact per-tool `APPROVE`, and the AI process runner's TTY foregrounding requirements.
3. **AI cloud-consent flow:** redaction preview plus exact `SEND` consent. It is a sensitive data-transfer boundary and must not be converted into an implicit preference or page-load side effect.
4. **Provider-vault unlock and API-key management:** age passphrases and credential updates remain terminal-only until secure browser secret entry, lifecycle, audit, and threat-model review exist.
5. **Per-target interactive prompts:** SQLmap and Commix `y/n/stop` prompts; scan rate-limit/active-stage questions; brute-force parameter prompts; any other tool that asks for an answer while running.
6. **Nuclei `fzf` template picker:** preserve the current default-severity fallback. Do not attempt to embed a terminal selector in a browser in the first release.
7. **Tmux attach/create and arbitrary local file operations:** a browser cannot safely impersonate a local terminal or accept arbitrary filesystem paths. Keep tmux, hash-file paths, and arbitrary local file selection in the CLI.
8. **Brute-force / credential-guessing:** remain outside the browser interface, regardless of configuration. It is intentionally disabled by default and has unusually high abuse potential.

The first useful web release can still provide read-only workspace, findings, and run-history views, plus a carefully reviewed STOP activation control. Active execution should remain terminal-only until the later approval-gated phases are complete.

## 6. Proposed implementation sequence

Each item below should be a small, independently reviewable PR. Do not begin the next stage until the previous PR's acceptance criteria and regression checks pass. The plan itself does not authorize these implementation PRs.

| Order | Proposed PR | Scope | Must prove before proceeding |
|---|---|---|---|
| 1 | Web launcher and loopback security skeleton | Add `web.sh --web <port>`, minimal stdlib server, loopback-only bind, one-time token, Host/Origin checks, safe shutdown. No HUNT actions. | Termux, Debian, Kali, Fedora launch/stop tests; refuses remote bind without explicit opt-in, auth, and TLS; token not logged or placed in URL; no new large dependency. |
| 2 | Read-only workspace and run-history views | Expose a strict allowlist of workspace labels, run directories, stage status, and history metadata. | Path traversal and symlink tests; read-only endpoints cannot mutate; only HUNT-root data is visible; output is escaped; no secrets or arbitrary file contents exposed. |
| 3 | Read-only findings and report views | Render findings and existing report artifacts from supported structured files. | Malformed/hostile content tests; stable finding IDs and source data preserved; no invented findings; no write endpoint; large files bounded/paginated. |
| 4 | Live job/log viewing foundation (no new active actions) | Add job-state model and SSE/polling against an already-running or controlled harmless test process. | Reconnect/replay, ordering, stderr capture, exit status, output limits, client disconnect behavior, and no shell interpolation are tested. |
| 5 | STOP activation / kill-switch | Add authenticated, CSRF-protected STOP activation and status display. Do not add browser resume yet. | STOP is visible at the configured path; activation works during a running test child; underlying module checks still enforce it; repeated requests are safe; browser disconnect cannot clear STOP. |
| 6 | Carefully scoped non-authenticated action planning / preflight | If approved, expose only a narrow subset of non-authenticated, low-risk actions after defining an explicit non-interactive contract. This PR should still avoid broad tool execution. | Scope and authorization rechecked server-side; no saved-auth path; typed, action-bound confirmation; workspace lock conflict handling; rate limits and STOP rechecks; tests prove no action starts on stale or missing approval. |
| 7 | Approval-gated active execution | Add selected active tools one at a time, with a per-action summary and typed confirmation. No bulk “run all” or implicit approval. | Exact argv allowlist; fixed host/URL allowlist; no arbitrary command/path input; typed approval bound to target/tool/options; lock held through process lifetime; STOP terminates process group; logs/status durable; regression tests for duplicate submissions and concurrent terminal/browser runs. |
| 8 | Optional AI read-only integration review | Consider read-only findings Q&A only after the non-AI web surface is stable. Do not expose agent execution, vault unlock, or Cloud SEND. | No tools reachable from Q&A; local/cloud routing and redaction behavior understood; no accidental provider key exposure; separate consent/security review before any cloud browser workflow. |

### 6.1 Global acceptance gates for every implementation PR

- Existing CLI behavior and terminal safeguards continue to work unchanged.
- No browser endpoint can bypass the existing scope, STOP, authorization, lock, budget, or approval checks.
- No secrets appear in HTML, URLs, logs, process arguments, error messages, or browser storage.
- Tests cover duplicate requests, multiple tabs, concurrent terminal use, browser disconnects, malformed input, and hostile tool output.
- CI remains green on the supported platform matrix. Any dependency addition requires a separate justification and platform compatibility checks.
- Every active operation is opt-in, visible, scoped, rate-limited, and individually approved. There is no automatic discovery or silent fallback to broader execution.

## 7. Decision requested before implementation

Review this plan as a design proposal. In particular, confirm the initial boundary: read-only browser views first, STOP activation next, and no browser-based authenticated testing, AI agent execution, provider-vault unlock, or Cloud SEND in the first version. No implementation branch should begin until this plan has been reviewed and explicitly approved.
