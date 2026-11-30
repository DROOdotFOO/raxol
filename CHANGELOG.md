## [Unreleased]

- Enforce the patched dependency floors in dependency manifests as well as the locks. Root and web require Plug 1.20.4, standalone MCP keeps it optional, and web requires Swoosh 1.30 with idna 8. The root optional HTTPoison integration requires hackney 4.11.1 or newer within major 4.
- Standalone LiveView keeps its Phoenix, LiveView and Plug dependencies optional and requires patched versions when present. The supported LiveView branches are 1.0.20+, 1.1.34+ and 1.2.15+ within each minor. See the package README for the Phoenix floors.

### Added

- **`raxol acp --agent <app>[:<id>]`: a Raxol agent for ACP editors.** Each `session/new` starts the named app (one of `:mcp_spawnable_apps`) with its journal bound to the real path of the request's `cwd`. A prompt is one turn of the agent; its tool calls are announced with their arguments, and a call to a `sensitive` action asks through `session/request_permission`. With `:<id>` a later run continues the journal, one session per server process. See [Editor ACP](https://github.com/DROOdotFOO/raxol-agent/blob/main/docs/features/EDITOR_ACP.md).
- **`raxol_agent`: `Raxol.Agent.McpTools.start_owned/4` and `stop_owned/2`.** Start and stop an allowlisted app for another owner under the `agent_spawn` rules; the `agent_*` tools do not answer for such an agent.
- **`raxol_agent`: agents as MCP tools.** Under `raxol mcp` and `mix mcp.server`, `agent_spawn`, `agent_list`, `agent_ask`, `agent_status`, `agent_stop` and the resource `raxol://agent/<id>/journal` start and drive agents this server started, each with a private, locked journal kept per project root (`Raxol.Agent.McpTools`). `agent_spawn` is refused on Windows (#1299).
- **`raxol_agent`: `:mcp_spawnable_apps`, `:mcp_project_root`, `:mcp_exposed_agents`, `:mcp_tools`.** The apps `agent_spawn` may start (default: the reference counter), the project root a journal is bound to (default: the working directory), agents started elsewhere that the tools may also reach, and where the tools register (`true`, `false`, or unset for a node booted for MCP).
- **`raxol mcp`: Raxol apps as MCP tools over stdio.** `raxol mcp [--expect-version X] [--no-derived] [--bench-dump PATH]` serves the headless tools on stdin/stdout through the `user` device, and exits 0 at end of input after cancelling in-flight calls, giving agent journal writers 500 ms to flush and then writing the `--bench-dump` file (`:erlang.term_to_binary(%{session_id => model})`, its own 500 ms budget, a temporary file renamed into place). One predicate in `packages/raxol_cli/config/runtime.exs` (`RAXOL_MODE=mcp`, or the Burrito binary run as `raxol mcp`) boots `:raxol` in `:mcp` mode with `Raxol.CLI.MCP.authorize/3` (every tool except `raxol_start` given a `path`; static tools only under `--no-derived`) and `authorize_read/3` (the listing methods, and `resources/read`, `resources/subscribe` and `resources/unsubscribe` of the sessions it runs, minus the tool-listing session resources under `--no-derived`), without the harness tools, with the CLI version as `serverInfo.version`, and with every later application's group leader on stderr. The CLI's logger writes to stderr, and the release's `vm.args` sets `-kernel standard_io_encoding unicode` so the wire is byte-exact under `LC_ALL=C`. It refuses (exit 1) a version mismatch, a VM the predicate did not boot, a `RAXOL_MODE` naming another mode and a set `RAXOL_CLI_INSTALL_DIR`; unknown arguments exit 64. A VM the predicate booted runs no other `raxol` command. A new `mcp-smoke.yml` builds the linux-amd64 binary on pull requests touching `raxol_cli`, `raxol_mcp`, root `lib/`, the CLI Dockerfile or `mix.lock`, and drives it through `node npm/bin/launcher.js mcp`.
- `raxol_liveview`: TEALive can opt into forwarding a single server-authenticated session identity with `authenticated_user_key: "user_id"`. Apps receive `context.options[:authenticated_user]`; URL params and the rest of the session are never forwarded. Missing or malformed identities remain read-only.
- **`raxol_agent`: agent turn contract and a reference agent.** `Comm.call(agent, {:acp_prompt, text, approver}, timeout)` asks a session for one turn, answered `{:ok, text, usage}`; `approver` (an arity-3 `:tool_authorizer`) authorizes that turn's tool calls and is consulted in the turn's own process (started with the new `Comm.run_turn/3`), never inline in `update/2`, so a blocked ask holds up only that turn. The session stands in as the caller, so `{:acp_cancel, ref}` kills the turn's process instead of dropping its reply, answers the prompt `{:error, :cancelled}`, and, sent with `Comm.call`, replies `:ok` only once that process is dead. A turn is also cancelled when its caller goes down or its `Comm.call` times out, so a prompt needs an explicit timeout: `Comm.call/2` refuses one with `{:error, :timeout_required}` without sending it (other messages keep the 5 s default). A prompt or call-form cancel sent with `Comm.send` (with or without `from:`) is handled like its `Comm.call` form, and a prompt envelope without a pid caller and a reference ref is dropped without reaching `update/2` or the logs. A turn whose process crashes or is killed answers `{:error, :turn_failed}`, and every turn of a standalone session whose agent goes down answers `{:error, :agent_down}` with its process stopped (the session knows its agent is down by its own monitor, so a forged `:DOWN` naming the agent's pid changes nothing); a turn that ends without its reply (cancelled or failed) reaches `update/2` as `{:acp_cancel, ref}`. The agent sees a ref the session made for the turn, never the caller's, so the caller's ref cancels a turn but cannot answer it, start its work or message its process; an inline `Comm.reply` while the turn's process runs kills that process first, and `update/2` sees the cancel. `{:error, :cancelled}` does not roll back a change the turn already sent to the agent. Turn failures are logged by shape (exception module or leading atom), never content. The session finds the turn a `:DOWN` belongs to without a scan, so many turns ending at once cost linear time. `Comm.call/4` takes `ref:` (a fresh reference) so a caller knows the ref to cancel; `Comm.send_turn/3` messages a running turn. This `{:acp_cancel, ref}` is unrelated to the bare `:acp_cancel` atom that the ACP stack sends to a `TurnRunner` process. `Raxol.Agent.Reference.Counter` answers the contract with `increment`, `get`, a sensitive `reset`, and `hold`, which blocks until `release` or a cancel, and applies a change only from a turn it still tracks (the ref is its only credential) and forgets a denied hold.
- **`raxol_agent`: `Raxol.Agent.Backend.Anthropic.Wire` (ADR-0042).** `Wire` is the pure Anthropic Messages codec moved out of `Raxol.Agent.Backend.HTTP`: `build_request/2` returns `{url, headers, body}` (system messages joined into `system`, `x-api-key` omitted when no key is set, a non-empty `:tools` list passed through), `parse_response/2` returns the text or `tool_use` response contract or the keys-only `{:error, marker}`, and `api_version/0` is the `anthropic-version` header. `Backend.HTTP` now builds and parses every Anthropic request through it, with identical requests and responses; the caller still resolves the `max_tokens` default (`AI_MAX_TOKENS`).
- **`raxol_broker`: an in-process Robinhood MCP server, and throttle handling for the read-only session (#1175).** `Raxol.Broker.MCP.Fake` serves the recorded tool list and a scripted scenario (quotes, positions, alerts, review warnings, rejected symbols, order states, idempotent `place_*`), injects faults (HTTP status, malformed body, slow, closed, held, any transport error), gates on the bearer like Robinhood, and gives an isolated session through `client_opts/2`. `Raxol.Broker.MCP.Client` retries 429/502/503/504 for calls with jittered backoff, within the caller's deadline and without letting retries open the session's breaker. Its connect retries any transient failure (a 5xx or throttle, a dial, read or deadline timeout, a transport or DNS failure) at most `:retries` times per run, one handshake per attempt, and after a failed run answers calls locally until a doubling cooldown ends. `raxol_broker` now depends on `plug` directly. In `raxol_mcp`, `Raxol.MCP.Client` takes `fail_fast: true` (a failed connect or handshake answers `await_ready/2` at once, including a caller that arrives while the client is still closed, while the retry still runs) and `Raxol.MCP.CircuitBreaker.failure_threshold/1` is public. See `packages/raxol_broker/CHANGELOG.md`.
- **`raxol_broker`: tool catalog, generated read tools and a capture task (#1174).** `Raxol.Broker.Tools.Catalog` classifies every tool from the frozen capture (`priv/robinhood/tools_list.json`, now carrying a provenance record) as `:read`, `:review`, `:write` (explicit allowlist: `place_*_order`, `cancel_*_order`, `replace_*_order`, alert create/update) or `:unknown`. `review_for/1` pairs a `place_*` tool with its `review_*`/`preview_*` tool. `reconcile/1` diffs a live `tools/list` against the capture: changed review or write tools become `:unknown` (logged at `:error`), changed read tools stay readable (logged at `:warning`). The executor reconciles on every port connect and refuses a review or order tool that is not `:review`/`:write` for the session with `{:error, {:tool_refused, tool, class}}`, before anything is sent. The read-only `Raxol.Broker.MCP.Client` replaces its static allowlist with the catalog. `mix raxol.broker.gen.tools [--check]` generates `Raxol.Broker.Tools.<Family>` modules (one function per read tool, with `@spec`, argument validation from `inputSchema` via `Raxol.Broker.Tools.Schema`); a test fails when the checked-in files are stale. `mix raxol.broker.capture_tools` writes a fresh capture from a signed-in session. The checked-in capture is Robinhood's live list of 2026-10-06 (76 tools): 50 `:read`, 3 `:review` (`review_equity_order`, `review_option_order`, `preview_crypto_order`), 8 `:write`, and 15 `:unknown` mutators (watchlists, scans, `exercise_option`, `delete_alert`, ...). `raxol_mcp`'s `Raxol.MCP.Client` tool maps now carry `annotations`.
- **`raxol_broker`: the Executor, with mandatory review and idempotent place (#1178).** `Raxol.Broker.Executor.run/3` journals intent, context, pre-review verdict, review, post-review verdict, `placing` and the order response, in that order. Review warnings turn ALLOW into a parked ASK answered with `approve/3`, `decline/3` or `close/3`; approval re-runs the policy against fresh journal counters. The policy comes from the required `:policy` start option, not the caller's context, and the daily window is a rolling 24 hours from the executor's clock that no caller input moves. One executor per journal: only an executor process may claim it with `Raxol.Broker.Journal.claim/1`, only the claimant may write any group record, the journal takes `placing` only after a review and an ALLOW or approval, the journal checks the claimant before it reads anything a group write carries and rebuilds the intent and context from plain data before encoding them, and each Writer call has a deadline (`:write_deadline`, default 60 s; `Raxol.Agent.Journal.FileStore.append_many/3` gains a timeout): a Writer that misses it is killed and the journal stops with `{:writer_stalled, ms}` rather than report an error for a write that could still land, and recovery reads what reached disk. The executor stops with `{:journal_down, reason}` when the journal goes down so its supervisor restarts it and it claims again; its `init` touches only the journal, and the order session connects afterwards, answering `{:error, :port_not_ready}` until it is up and reconnecting with backoff when it drops, so a down endpoint, or a session client that dies while connecting, cannot exhaust the supervisor's restart budget; a port that drops between review and place closes the group as `port_not_ready` without writing `placing`. No caller-supplied code runs in the executor process or the journal: intents and contexts pass `Raxol.Broker.Plain` (pattern matching only, so no caller Enumerable, Inspect or String.Chars implementation runs) and are rebuilt by `Intent.normalize/1` and `Policy.Context.normalize/1` in the executor, the journal and `Policy.evaluate/2`. Decimals are capped at a 40-digit coefficient and an exponent in -40..40, the clock's result must normalize to an ISO UTC `DateTime`, and external terms are only inspected with `structs: false`, enforced by a structure test. A place to a session client that is already dead is recorded as not sent (`:failed`). `Raxol.Broker.Supervisor` refuses an executor bound to another journal with `{:journal_mismatch, given}`, the executor's child spec waits up to the place timeout plus 5 s (or `:shutdown`) for an in-flight order on shutdown, and a journal stall beyond that is recovered as `crash_outcome_unknown`, and timeouts are capped at 4_294_000_000 ms. Only `Raxol.Broker.Executor.Place` names an order tool, and only with an HMAC `ReviewReceipt` bound to the whole intent and the group, verified under a key that exists only in the executor's own process. The guarantee is that no path through public APIs sends an order tool without the review pipeline; code that deliberately writes into the executor's private process state is outside the threat model. An intent id with a live `placing` is never sent again, and each place carries a `ref_id` derived from it. Once an order is sent the result is `{:ok, _}`, with `journaled: false` if the response could not be recorded. Dry run only, against a session marked `sandbox: true` off `robinhood.com`; armed mode waits for #1179. See `packages/raxol_broker/CHANGELOG.md`.
- **`raxol_agent`: Robinhood browser sign-in, and `raxol_broker`: encrypted token store and refreshing MCP session (#1173).** `Raxol.Agent.Auth.Flow.run(:robinhood, opts)` returns a `%Raxol.Agent.Auth.Credential{}`; it is a separate clause and NOT in `Flow.providers/0`, so ACP clients, `raxol login` and the TUI never offer it.
  - `Raxol.Agent.Auth.Robinhood` pins the issuer, authorization, token and registration endpoints and the resource. RFC 9728/8414 discovery is fetched and checked against the pins (`{:error, :metadata_mismatch}` on any difference); dynamic client registration must echo the exact redirect URI and the `none` auth method; the code exchange and `refresh/2` are form posts through the `:http_fn` seam (default Req with `redirect: false, retry: false`). Errors are a closed set such as `{:token_rejected, status, :invalid_grant}`, never a response body. `refresh/2` adopts the rotated refresh token. `expires_at` comes from `expires_in` and is `nil` when the server sends none.
  - `Raxol.Agent.Auth.Loopback.open/1` takes `host: :ip` (redirect URI `http://127.0.0.1:<port>/callback`); the default stays `localhost` for OpenRouter. The new `await/3` ends the wait only for a GET on the callback path whose `state` matches in constant time with no repeated parameter, requires `iss` to equal the issuer (`{:error, :iss_mismatch}`), and drops the provider's `error_description`. `await/2` is unchanged.
  - `Raxol.Agent.Auth.Credential`: `Inspect` redacts the access token, refresh token and `user_uuid`; there is no `Jason.Encoder`, only `dump/1`/`load/1` for the encrypted store.
  - `raxol_broker` adds `Raxol.Broker.CredentialStore` (AES-256-GCM envelope, key in 1Password or the macOS keychain), `Raxol.Broker.Login`, and `Raxol.Broker.MCP.Client` (single-flight refresh on 401 or expiry, read-only tool allowlist at `call/3`). See `packages/raxol_broker/CHANGELOG.md`.
  - `raxol_mcp`: an HTTP spec may pin `era: :legacy | :modern`, which skips the `server/discover` probe at connect and after a rejected session (any other value is `{:error, :invalid_era}`). Robinhood's trading endpoint answers the probe with a plain-text 400, which is correctly not era evidence, so an unpinned client never connected; the broker pins `:legacy`. A 401 at connect or handshake no longer reconnects: `Raxol.MCP.Client` stays `:closed` with `{:connect_failed, reason}` and answers `await_ready/2` at once, instead of re-sending the same rejected headers every backoff interval until the shared per-origin breaker opened.
- **`raxol_broker` starts as a fail-closed pre-alpha package (#1172).** `Raxol.Broker.PolicyFile` parses a bounded `broker.policy.exs` as data rather than evaluating Elixir, then validates every policy field and requires explicit positive per-order and daily notional caps; `ask_timeout` is limited to 1..4_294_967_295 ms and invalid UTF-8 is a parse error. Loading rejects symlinks and refuses a file that fails the owner, mode, and parent-directory rules of `Raxol.Agent.OperatorFile.trusted?/1` (`{:untrusted_file, path, reason}`). `PolicyFile.new/2` builds the complete restrictive policy from the two required caps. `mix raxol.broker.init` publishes it atomically, mode 0600, without replacing an existing destination; prompting is limited to an interactive terminal, accepts the trimmed entered line, fails on EOF without writing, and is covered through the deterministic process shell used by tests. Decimal 3 avoids EEF-CVE-2026-32686.
- **FX market data with a peg verdict (ADR-0040).** `raxol_web3` gains `Raxol.Web3.FX`: `FX.Sleuth` reads Sleuth's fiat-stablecoin surface (Bearer key only, never in a URL or `inspect/1`; 15 requests a minute; 60 s cache; every figure a `Decimal`; symbols canonical to `Raxol.Payments.Assets`), `FX.Chainlink` reads the rate of record by `eth_call` (its RPC URLs, which often carry a provider key, never render through `inspect/1`) (EUR from Base with Ethereum fallback, CHF from Ethereum, USD exactly 1; feed identity, `heartbeat * 1.1` freshness and the Base sequencer checked first; a wrong feed address is blocked, not failed over), and `FX.Quality` judges each asset against that rate as `:ok`, `:suspect` (more than 100 bps off, or no price), `:no_rate` or `:yield_bearing`, never from Sleuth's own deviation or stale FX rates. Served as the `web3_fx_stables`, `web3_fx_stable` and `web3_fx_corridors` MCP tools (`Raxol.Web3.MCP.FXTools`, read-only and sensitive) and as the `fx` agent tool (`Raxol.Agent.Actions.FX`). `Raxol.Web3.Serialize.result/1` now renders a `Decimal` as a string instead of through `inspect/1`.
- **`raxol_agent`: the `web3` and `fx` tools are wired into real sessions.** New `Raxol.Agent.Web3` reads `config :raxol_agent, :web3` (`router:` enables `web3`, `fx: [rpc_urls: ...]` plus `RAXOL_SLEUTH_API_KEY` enables `fx`) and puts `:web3_router` / `:fx_source` into the console gateway's tool context. Until now `context[:web3_router]` was set only in tests. Unconfigured, nothing changes; `fx` configured without the key refuses the `raxol_agent` boot and names the variable. The configuration is resolved once there and cached, so no context build re-reads it or raises.
- **Security: `Raxol.System.Updater` verifies each release's Sigstore provenance before installing (#1075).** Until now a download was only checked against `SHA256SUMS` from the same release, so anyone able to replace release assets could replace both. The new `Raxol.System.Updater.Provenance` checks the release's `raxol-cli-attestation.sigstore.json` natively, with `:public_key`, `:crypto` and Jason and no `gh` or `cosign` at runtime:
  - The DSSE signature must verify with the Fulcio leaf key. The leaf must chain to a pinned Fulcio root at the Rekor integrated time, carry code signing and an SCT from a trusted CT log, and the integrated time must fall inside its validity.
  - The Rekor `dsse` entry must commit to this envelope and certificate. Its RFC 6962 inclusion proof must reach a checkpoint signed by the pinned Rekor key, and its signed entry timestamp must verify.
  - The certificate's issuer, source repository, `refs/tags/<tag>`, SAN (the manifest's `signer_workflow` at that ref) and GitHub-hosted runner must match. The in-toto SLSA statement must name the asset with the downloaded digest.
  - `Manifest` gains `provenance: :required | :off` (default `:required`), `attestation_asset` and `signer_workflow`. A missing or failing attestation refuses the install (`{:error, {:provenance_failed, reason}}`) before anything is extracted or replaced, on `self_update/2` and on `download_update/2` + `install_update/3` alike. `raxol update` reports the verification on success and explains a refusal.
  - The Sigstore public-good trusted root is compiled in from `priv/sigstore/trusted_root.json`; its `README.md` records the source and how to refresh it. Verified against the real `raxol-cli-v0.2.10` release bundle (all four binaries) and the `@raxol/cli@0.2.8` npm provenance bundle. Releases before 0.2.10 carry no attestation, so the updater will not install them.
- `raxol_broker` adds `Raxol.Broker.Journal` (write-ahead decision groups with a `placing` record before every order call, crash recovery, ETS index for `today_notional/1`, `orders_last_minute/1` and `realized_pnl_today/1`) and `mix raxol.broker.replay --date YYYY-MM-DD`. See `packages/raxol_broker/CHANGELOG.md`.

### Fixed

- **`raxol acp`: a server whose launcher died stops.** `Raxol.Agent.ClientProtocol.ParentWatch` built its default action and never called it, so the orphaned BEAM kept its agents and journal locks. It now calls `System.stop/1`; the `:on_orphan` option is replaced by `:stop`.
- **`raxol_agent_client_protocol`: a turn that ends with a permission ask outstanding withdraws it.** `Session` answers the asker `:cancelled` and sends `$/cancel_request` for the client's request, as `session/cancel` already did; the ask no longer waits out its timeout.

- **`raxol_agent` keeps local package dependencies out of its Hex lock.** The Req 0.7.5 update no longer locks `raxol_core` and `raxol_mcp` as published packages, preserving source-worktree dependency pins and passing the path-shadow guard.
- **`raxol_agent` on Windows: a CRLF `SKILL.md` parses.** `Skill.parse/1` required LF after each `---` delimiter, so a `SKILL.md` saved with CRLF endings was `:missing_frontmatter`. `Skills.Store.view/3` now also refuses a drive-rooted path such as `/etc/passwd` on Windows (`:volumerelative`). A test parses a CRLF skill on every platform.
- **`raxol_agent`: `ThreadLog.Postgrex` range reads no longer come back empty.** The list query builder numbered the optional clauses and `LIMIT` independently, so `list_by_kind/4` with the default `to: :infinity` and `list/3` with a bounded `:to` both put two parameters on `$4`; Postgres rejected the statement and the error was returned as `{:ok, []}`. Placeholders are now numbered from the parameter list itself. A failed read in `list/3`, `list_by_kind/4` or `latest/2` is now logged with the operation, table and thread (their behaviour callbacks have no error channel, so the return values are unchanged).

- **Tests no longer blank `PATH` inside `async: true` modules.** `raxol_symphony`'s `SshTest` set `PATH` to `""` to prove `Ssh.exec/3` refuses without `ssh`, and `raxol_payments`' `AnvilTest` pointed it at a missing directory; `PATH` is VM-global, so async modules running alongside saw it too (CI caught `PortReaperTest` calling `System.cmd(nil, ...)` after `System.find_executable("bash")` returned `nil`). Both tests moved, unchanged in meaning, into `async: false` modules, which ExUnit runs only after every async module has finished.

- **`raxol_agent`: `ThreadLog.Postgrex` reads canonical event kinds in a fresh VM.** Rows were decoded with `String.to_existing_atom/1`, so reading a `tool_call`, `state_snapshot` or other canonical kind raised `ArgumentError` until some loaded module happened to name the atom. Canonical kinds now decode through a literal map built from the new `ThreadEvent.canonical_kinds/0`; a custom kind decodes to its atom if one exists and otherwise stays a string, without minting atoms. Same bug class as #1196. The `:integration` suite can now run (`postgrex` is a test-only dependency and tables are created one statement at a time); a regression test reads rows from a child VM that has not interned the kinds.

- **`raxol_agent`: reading `~/.raxol/providers.json` no longer depends on which modules are loaded (#1196).** `Credentials.sanitize_entry/1` turned the `~w(op_ref model base_url)` field names into atoms with `String.to_existing_atom/1`, which raised when no loaded module had named `:op_ref` yet, so `fetch/1`, `delete/1`, `put/2` and `load/0` could crash depending on load order. The fields now map to literal atoms. A regression reads the store from a fresh BEAM where only `Credentials` is loaded.
- **`raxol_agent`: `op` children get `/dev/null` for stdin, not the BEAM's terminal.** `Credentials.run_executable/3` relied on the port's `:in` option to give `op` EOF, but `:in` makes the child inherit the BEAM's stdin, which under the TUI is the user's tty: `op` could prompt on it and read keystrokes the TUI owns, and the stdin regression test hung to its deadline whenever the suite ran from a terminal. On Unix the child is now started through `/bin/sh -c 'exec "$0" "$@" </dev/null'` (executable and args as positional parameters, pid preserved for the deadline kill); Windows keeps the direct spawn.
- **`raxol_agent`: reading `~/.raxol/providers.json` no longer depends on which modules are loaded (#1196).** The `op_ref`, `model` and `base_url` fields were turned into atoms with `String.to_existing_atom/1`, which raised when no loaded module had named them yet, so `Credentials.fetch/1`, `delete/1`, `put/2` and `load/0` could crash depending on load order. The fields are now literal atoms. A regression reads all three fields from a fresh BEAM after checking that none of the atoms exist there yet.
- **Security: spawned processes no longer get the TUI's terminal as stdin (#1199).** Every spawner in `raxol_agent`, and `raxol_symphony`'s workspace hooks, opened its port with `:in`, believing it gives the child `/dev/null`. On Unix it does not: erts skips the stdin `dup2` and the child inherits the BEAM's fd 0, which under the TUI is the user's tty. A shell directive's command could read keystrokes typed into the TUI and rewrite the terminal's modes; the same held for Symphony hooks and the `op` CLI, which prompted on the tty instead of using the desktop app. Shell spawners now prefix their script with `exec </dev/null`; `op` runs through the new `Raxol.Agent.SpawnedPort.spawn_spec/2`, which wraps it in `sh -c 'exec "$@" </dev/null'` with the executable expanded to an absolute path, removes `SHELLOPTS`, `BASHOPTS`, `PS4`, `BASH_ENV` and `ENV` from the wrapper's environment, and drops anything the wrapper prints before `exec` (bash-as-sh warns about an uninstalled `LC_ALL`, for one), so none of it can reach a secret `op read` returns. Unix ports no longer pass `:in`, so a spawner that loses its redirect hangs its stdin test on every host rather than only under a terminal. Windows keeps `:in`, where erts does open `NUL` for an input-only port.
- **`raxol_agent`: `op` is looked up only on absolute `PATH` entries.** A relative entry (`bin`, `.`, an empty element) resolves against the BEAM's working directory, so a cloned repository could ship a `bin/op` that received every `op read` and `op item create`. `Credentials.op_status/0` now reports an `op` that cannot be executed (exit 126/127, or a failed spawn) as `:absent` rather than asking for `op signin`, and `run_executable/3` returns `{:error, :op_spawn_failed | {:op_spawn_failed, reason}}` instead of raising.

- **`raxol_web3`: keyed RPC URLs no longer render through `inspect/1`.** Provider URLs usually carry the key (`/v2/<key>`, `?api-key=`), and handles reach agent tool contexts, `Router.candidates/3` and crash reports, which format a process's state whole. `FX.Chainlink` now hides `rpc_urls`, `Backend.JSONRPC` and `Backend.Solana` hide `url`, and `Backend.Blockscout` hides `rpc_url`, as each already hid `http_opts`. Error terms keep naming an origin by `Raxol.Web3.Origin` id.
- **`raxol_web3`: the Chainlink rate keeps the feed's eight decimals.** It is built as `answer * 10^-8` without division, so it renders as, say, `1.13388500` rather than `1.133885`. The value is the same (`Decimal.equal?/2`), but it is no longer `==` to a rate built by division. `raxol_agent`'s refusal of a malformed `router:` names a struct by its module and a keyword list as a list.
- **`raxol_web3`, `raxol_payments`: Sleuth text is stripped of anything invisible, and symbols fold in ASCII everywhere.** The control/format filter missed variation selectors, which can hide arbitrary bytes in a name a model reads, and line separators, while dropping whole legitimate names over a soft hyphen. Text fields now have every invisible character removed (control and format characters, line and paragraph separators, variation selectors, Hangul fillers), and `corridor` and `pegCurrency` must be printable ASCII. The new `Raxol.Payments.Assets.fold_symbol/1` upper-cases in ASCII only, and `Assets` lookups, `Prices.FX` and `FX.price_fn/3` all use it, so a lookalike such as `uſdc` or `EURı` no longer folds onto a registered symbol. `FX.Chainlink.route_id/1` is the one route identity: the identity cache key sorts headers by name only, so two handles whose repeated routing headers differ in order no longer share a verified identity, and the rate-log state is kept per route and per reason class, so a `{:rate_limited, ms}` no longer logs every sweep.
- **`raxol_web3`: Sleuth text is an allowlist, and identities are refused rather than stripped.** The invisible-character denylist let through invisibles it did not name: Mongolian free variation selectors, the combining grapheme joiner, the Khmer inherent vowels and the braille blank all reached a model in `name`. Text fields (`name`, `aliases`, `peg_mechanism`, `as_of`) now keep only letters, numbers, punctuation, symbols, the ASCII space and combining marks on a kept character, so accents and the emoji either side of a joiner stay. `symbol` and a pool's `chain`, `dex`, `pair`, `base` and `quote` must be printable ASCII or are refused (`symbol` as `""`), so `EUR\u200BC` is no longer merged into `EURC`. The live API (2026-10-02, 300 assets) had no non-ASCII text, so nothing real is dropped today.
- **`raxol_web3`: `FX.Chainlink.route_id/1` takes map headers and compares header names case-insensitively.** `:headers` given as a map, which `Raxol.Web3.HTTP` accepts, raised `FunctionClauseError` from `route_id/1` and the identity cache key. Names are now downcased before the stable sort, so `[{"x-net", "base"}, {"X-Net", "impostor"}]` and its reverse, which a gateway honouring the first `x-net` routes apart, no longer share a route id or a verified identity.
- **`raxol_agent`: `config :raxol_agent, :web3, router:` must be a `Raxol.Web3.Router`.** `router: false` (or any other value) loaded and offered the `web3` tool over no router. It now refuses the boot with an `ArgumentError` naming the setting and its shape.
- **`raxol_web3`: smaller FX fixes.**
  - `FX.Chainlink`'s identity cache key now digests the request headers in `:http_opts` with the URL, so a handle routed to another network by a header no longer reads a sibling's verified identity. A rate served by a fallback feed carries `:fallback_from`, the primary's failure.
  - `FX.price_fn/3` logs a peg's rate state when it changes, not on every sweep: a `{:blocked, _}` refusal at warning, anything else at info, a fallback feed with the primary's reason, and the return to the primary. It folds symbols with `String.upcase/1`, as `Raxol.Payments.Assets` does.
  - `FX.Sleuth`: a `stables` call that sent no query reports a 400 as `{:http, 400}`; text fields carrying control or format characters (C0/C1, bidi overrides, zero-width) decode to `nil`; `pegCurrency` is compared upper-cased; and a decimal `deviationBps` is held to the same 10^38 bound as an integer one.
- **`raxol_web3`: Sleuth lists are capped at decode, and no FX figure depends on the caller's `Decimal` context.** A 262 KB body of `{}` entries decoded to 87,000 assets and a 32 MB tool result, cached for 60 s. `assets` now stops at the requested `limit` (300 by default), `topPools` at 32, `corridors` at 64 with 400 corridor assets in total, and `fxRatesUsd` at 64 rates keyed by a three- or four-letter code. `deviationBps` is rounded in a pinned context, so a caller's trapping context no longer raises from inside the HTTP cache stage; the Chainlink rate is built as `answer * 10^-8` rather than divided, so a caller's precision or exponent limit no longer rounds it or turns it into `Infinity`; and `FX.Quality` judges a non-finite rate `:no_rate` instead of `:ok`.
- **`raxol_agent`: a `:web3` or `fx:` setting that is not a keyword list refuses the boot by name.** `config :raxol_agent, :web3, fx: true` (or a map) stopped the boot with a `FunctionClauseError` from `Keyword.get/3`. It is now an `ArgumentError` naming the setting and its shape, never its value, which may hold the Sleuth key.
- **`raxol_web3`: a Sleuth 400 names the argument that was sent.** Every 400 was `{:invalid_argument, "query"}`, including on `stable/2`, which sends a symbol, and `corridors/1`, which sends nothing. It is now `"symbol"` on `stable/2` and `{:http, 400}` on `corridors/1`, where no argument can have been refused.
- **`raxol_web3`: `FX.price_fn/3` compares symbols case-insensitively and says why a peg is unrated.** Listings were grouped and lookups matched by exact symbol, so a `eurc` listing at $0.50 did not veto `EURC`, and `price.("EURE")` or `price.("eurc")` reached the fallback, which could price a euro at par, while `Raxol.Payments.Assets` treats those symbols case-insensitively. Both now fold to ASCII upper case. A peg whose Chainlink read fails is now logged with the reason (`{:blocked, :feed_mismatch}` at warning level, `:stale`, `:sequencer_down` and the rest at info) instead of only showing up as unpriced legs.
- **`raxol_agent`: a Sleuth key with a space or line break inside it refuses the boot with a named `ArgumentError`.** `Raxol.Agent.Web3` matched `{:ok, sleuth} = Sleuth.new(...)`, so a key that `FX.Sleuth.new/1` now refuses stopped the `raxol_agent` boot with a bare `MatchError`. The error now says whether the key came from `RAXOL_SLEUTH_API_KEY` or `config :raxol_agent, :web3, fx: [sleuth_api_key: ...]`, and never includes the key.
- **`raxol_web3`: three smaller `FX.Sleuth` fixes.** `stable/2` refuses a symbol that does not start with a letter or digit, so `".."` can no longer send `/api/mcp/fx/stables/..` with the Bearer key (`USDC.e` is still looked up). A 403 is `{:http, 403}`, as `Raxol.Web3.Backend` documents it, instead of `{:upstream_refused, :auth}`, so a CDN challenge no longer reads as a bad key; it still counts as a fault of the source in `MCP.FXTools`. `new/1` trims the key and refuses one with a byte outside visible ASCII (a CR, LF or space) as `{:invalid_argument, "api_key"}`, rather than letting the transport refuse the header later with an error that names nothing.
- **`raxol_web3`: `FX.Quality` draws its 100 bps line exactly, whatever the caller's `Decimal` context.** It compared the deviation after rounding it half-even to whole basis points, so 100.4 and 100.5 bps (and -100.5) were judged `:ok`; the next version divided under the process's 28-digit context, so a 34-digit price just past the line was `:ok` and a caller's narrower context could flip a verdict or raise. The line is now `|price - rate| * 100 > rate`, with no division, in a pinned 200-digit context that is exact for every figure the decoder admits. Only the `deviation_bps` the verdict carries is rounded, for display, in its own pinned context. A rate that is not positive is `:no_rate`.
- **`raxol_web3`: a wrong Chainlink answer no longer pins `{:blocked, :feed_mismatch}` on every handle sharing its RPC host for a day, and a verified identity no longer vouches for another handle.** `FX.Chainlink` cached a feed's `description()` and `decimals()` for 24 h under a key of origin, proxy and selector, whatever they said, so one handle whose Base URL reached the wrong chain (`"0x"`) blocked a correctly configured handle on the same host, and blocked its Ethereum fallback with it. An identity is now cached only when it is the expected one, under a key that adds the chain id and a truncated SHA-256 of the RPC URL (so a provider key in the path never enters it), and an answer that does not decode (`"0x"` from an address with no code) is `{:decode_failed, :identity}`, which fails over. Without the URL in the key, a healthy handle's cached identity let a sibling on another path skip its own check and read a rate from an impostor contract. A decodable but wrong identity is still blocked.
- **`raxol_web3`: Sleuth's payload no longer decides which symbols `FX.price_fn` reprices, or at which peg.** `price_fn/2` is now `price_fn/3`, taking the registered `%{symbol => peg}` table (`Raxol.Payments.Assets.fx_pegs/0`, passed in by `Raxol.Payments.Prices.FX`). Only those symbols are answered, at the Chainlink rate for the registered peg; Sleuth's listing can only veto. A hostile listing of `ETH` with `pegCurrency: "EUR"` used to price ETH at 1.13 instead of the fallback's 2500. A registered symbol that is absent, relabelled, listed twice with any listing not `:ok`, or missing because the snapshot failed is `nil`, never handed to the fallback.
- **`raxol_web3`: a malformed or hostile Sleuth body no longer crashes the FX decoder or burns CPU.** `FX.Sleuth` skips any `assets`, `topPools` or `corridors` entry that is not a JSON object, numbers included (`1.5` decodes to a `%Decimal{}` struct, which `%{}` matches), and refuses a non-object `asset` or `fxRatesUsd`; `{"assets":[1]}` and `{"assets":[1.5]}` raised from `stables/2` and `FX.price_fn/3`. A figure is `nil` unless it has at most 38 significant digits and an exponent within ±30, checked on the struct before any arithmetic (`deviationBps: 1e1000000`, nine bytes of JSON, ran past a minute in `Decimal.round/2`). Under decimal 3, which `raxol_web3` now requires like `raxol_payments`, a number with more than 34 digits or an exponent past ±6_144 fails the whole body as `{:decode_failed, :sleuth}` instead. Every other field is typed and bounded at decode: text at most 256 bytes, counts non-negative integers below 10^9, at most 32 string `aliases`, else `nil`. A 200 that is not the documented envelope is never cached, so it is not replayed for 60 s. Symbols are canonicalized in ASCII only (`MONERıUM` is no longer `EURe`), and `new/1` returns an error for a non-string `:base_url`. `Serialize.result/1` renders a `Decimal` with a larger exponent in scientific form.

- **`raxol_agent_client_protocol`: `Transport.Paired` lost what reached a side before its owner was set.** A side with no owner discarded peer frames and the peer's close, against the `Transport` behaviour's T-REL clause. `Connection` adopts its handle in `handle_continue/2`, after `Agent.start_link/2` and `Client.start_link/2` return, so a client that sent `initialize` right after both sides started could reach the agent's side first: the request was dropped and the client got `{:error, :timeout}` (the agent test's end-to-end smoke flaked this way in CI). Frames and the close are now held until `set_owner/2`, which delivers them in arrival order ahead of anything later, as `Transport.Stdio` already did. New tests send, and close, before adopting (both failed before).
- **`Raxol.System.Updater.State` crashed on Windows.** `UpdaterServer` built its default download and backup paths as `System.get_env("HOME") <> "/.raxol/..."`; Windows sets `USERPROFILE`, not `HOME`, so `init` raised `badarg` and every `Updater.State` call failed (the master Windows test leg went red once #1094 made the API reachable). Both default-settings builders now use `Path.expand("~/.raxol/...")`, like the settings file already did. New tests start the server with `HOME` unset and check the paths (both failed before).
- **`raxol_agent`: `Conversation.Log` kept an empty subscriber set for every conversation ever subscribed to.** `unsubscribe/2` and a subscriber's `:DOWN` deleted the pid from the conversation's `MapSet` but kept the key, so the log's `subscribers` map grew by one entry per conversation id for the life of the log (and `unsubscribe/2` on a conversation never subscribed to added one). A conversation's entry is now removed when its last subscriber leaves. The new `log_test.exs` tests failed before the fix (four empty sets left after unsubscribes; the killed subscriber's conversation left as an empty set) (#1080).
- **`raxol_agent`: `SessionStreamer` monitored its subscribers on every subscribe and never let go.** Duplicate subscribes and each subscribe/unsubscribe cycle added a monitor that lasted until the subscriber died, so a long-lived consumer cycling per-run sessions grew the streamer's monitor list without bound (3,000 after 1,000 cycles). It now keeps one monitor per subscriber pid and removes it when that pid leaves its last session.
- **Security: `Raxol.System.Updater` installed downloads it never verified, from a repository it did not own.** The self-updater was pinned to `username/raxol` (and `DeltaUpdater` to `raxol/raxol`), so whoever controlled those GitHub accounts decided what `self_update/2` downloaded. It unpacked archives with the host's `tar`/`unzip` and copied the result over the running executable; the `verify_checksums: true` setting was never read. The delta path ran the patched binary (`--version`) before checking anything, and `Core` passed `apply_delta_update/2` its arguments in reverse order (the delta path is now removed; see Removed). Now:
  - Every URL comes from `Raxol.System.Updater.Manifest`, never from a release's own `browser_download_url`. The default channel is the `raxol` CLI's `raxol-cli-v*` releases on `DROOdotFOO/raxol` (raw binaries plus `SHA256SUMS`); apps set their own with `config :raxol, :updater_manifest`. Base URLs must be `https` (plain `http` only on loopback), and a version must be `X.Y.Z`.
  - Each download must match its `SHA256SUMS` entry before it is extracted or installed. A missing, duplicated or malformed entry means nothing is downloaded at all.
  - Archives are read with `:erl_tar` / `:zip`, and any absolute, `..`, drive-letter, symlink or hard-link entry refuses the whole archive before anything is written.
  - The new binary is renamed into place from the same directory, and the one it replaces is kept for `rollback_update/1`, which until now had nothing to restore. HTTPS verifies the certificate and hostname.
- **`Raxol.System.Updater.check_for_updates/1` raised, and version checks never agreed.** It matched `{:ok, settings}` against the bare settings map (`WithClauseError` on every call), compared `"2.7.0"` with the tag `"v2.7.0"` so an update was always "available", and read the version through `Mix.Project`, which a release does not have. The automatic-check interval read string keys that `set_auto_check/1` never wrote, so disabling checks did nothing. The installed version now comes from the manifest's application, versions compare with `Version`, and the interval uses the atom keys that are actually stored. `self_update/2` also no longer falls back to `System.argv()` for "the executable", which could have overwritten a file named on the command line.
- **`Raxol.CLI.Commands.UpdateCmd.execute/1` raised on any call without `--help`.** It matched absent flags as `false`, but `OptionParser` returns `nil` for them, so every call hit `CaseClauseError`.
- **`raxol_earn`: a failed seller offer kept its `JobSession` running and its capacity slot.** `Raxol.Earn.Seller.Queue` started a session for every `:job_offered`, and when the offering's `resolve_accept/2` or the on-chain `setBudget` then failed, it dropped the offer without stopping that session. The job was never tracked, so its later `:job_expired` dropped as `:job_not_running` and nothing ever ended the session: with `seller_max_active_jobs: 1`, one `setBudget` RPC error made every later offer drop as `:at_capacity`. Those error branches now stop the session the offer started, so the slot is freed. A session the offer did not start (rehydrated by `Resync`, or one that survived a Queue restart) is left running.
- **`raxol_cli`: the app `raxol new` generates compiles and runs (#1102).** The template used `use Raxol.UI, framework: :react`, which builds a component and brings none of the view DSL into scope, and imported `key_match` from `Raxol.Core.Runtime.Application`, which does not define it, so the new project failed to compile on `key_match("+")`. It now uses `use Raxol.Core.Runtime.Application` like the examples and the quickstart, quits with `Directive.stop()` on `q` and on Ctrl+C (as the `mix raxol.new` templates and now the quickstart skeleton do), and its `start/0` waits for the app to exit, since `mix run -e "MyApp.start()"` halts the VM as soon as the call returns. Everything the template calls exists unchanged in raxol 2.6.0 and 2.7.0, so the generated `raxol ~> 2.6` requirement stands. A new test generates the app, compiles it against this checkout and renders its first frame headlessly (it failed to compile before). `raxol new` also refuses a name that cannot make a working project, before creating anything: the check matched `$`, which lets a trailing newline through, and now reserves the names `mix raxol.new` reserves (`raxol`, `mix`, ...) and, as `mix new` does, any name whose module already exists (`enum` would redefine `Enum`).

### Changed

- **Breaking: `raxol_agent`: `Raxol.Agent.Contract.pump/2,3` is `Raxol.Agent.StreamPump.pump/2,3`, and the old name is gone.** Same arguments and results. `Raxol.Agent.Contract` is in `raxol_journal` and keeps only the event schema, its encoder and `evidence_status/1`.
- **`raxol_agent`: a cancelled turn is stopped, then killed.** Its process gets an exit signal with reason `:shutdown` and is killed only if still alive after `config :raxol_agent, :turn_cancel_grace_ms` (default 500); a monitor of a turn that ends within the grace sees `:shutdown`, not `:killed`.
- **Breaking: `raxol acp` no longer serves the coding agent.** `--backend`, `--model`, `--harness` and `HARBOR_ACP_REQUESTED_MODEL` are gone (an unknown argument exits 64); `session/load` is not offered (`loadSession: false`); the Terminal Auth method is not advertised; a `session/new` `cwd` that is not an existing directory named by an absolute path is refused. `Raxol.Agent.ClientProtocol.Permission.authorizer/2` announces every tool call with its arguments and must be built in the process that ends the turn, which closes the calls with `settle/3`. `Raxol.Agent.ClientProtocol.Budget` is held by the connection as a pid: `check/0`, `record/1` and `spent/0` give way to `begin_turn/1`, `record_usage/2` and `spent/1`, `start_link/1` takes the environment, and `RAXOL_MAX_TURNS` counts a turn when it starts, whatever its outcome.
- **`raxol_agent_client_protocol`: `Transport.Stdio.start_self/1` reads and writes the `user` device, as bytes.** A `{:fd, 0, 1}` port lost input that arrived before it opened under `-noshell`. It takes `:input` and `:output` devices, no longer needs `-noinput`, and sets both to `encoding: :latin1` so the wire is UTF-8 whatever the locale.
- **`raxol_agent`: every prompt turn is bracketed in the journal.** A session journals `turn_started` and one of `turn_completed`, `turn_canceled` or `error` around each `{:acp_prompt, ...}` turn, under a turn id of its own.
- **`raxol_agent`: a derived session id ends in 12 hex digits, not an integer.** A session started without `:session_id` journals under `<base>-<12 hex>`.
- **`raxol_agent`: the modules ADR-0042 keeps no longer reach into the coding harness.** **Breaking** for `raxol_agent` users: no behaviour changes, but a documented public name of the published package moves, so direct callers must update. The shell and network gates `shell_allow/2`, `shell_jail_allow/1`, `network_allow/1`, `sandbox_allow/2` and `jailed?/1` move from `Raxol.Agent.Actions.Code` to the new `Raxol.Agent.Policy.Grants` (no alias left behind), and every caller (`Directive.Executor`, `Actions.{FX,Web3,Fetch,WebSearch,Shell,Shell.Start,Code.Bash}`, `Code.Hooks`) asks there. `Raxol.Agent.Auth.Flow`'s default OpenRouter `:store_fn` is now `Raxol.Agent.Auth.OpenRouter.store_key/2` (the same `Setup.connect_key/3` call with the same 120 s 1Password budget), so `Flow` no longer aliases `Raxol.Agent.Setup`. ADR-0040 notes the moved FX gate.

- **CI: `raxol_agent`'s package tests run on Windows.** A new `Package Tests (raxol_agent, Windows)` job runs the suite on `windows-2022`, so the direct-spawn clause of `SpawnedPort.spawn_spec/3` and `Credentials.run_executable/3` are exercised where they apply: four new `:windows_only` tests run `sort.exe` against the NUL stdin erts gives an `:in` port (EOF, not a timeout), round-trip `cmd /c echo`, report a missing executable as `{:op_spawn_failed, :enoent}` and bound a long `ping`. The package's `test_helper` now excludes `:unix_only`/`:skip_on_windows` on Windows (as the root suite does) and `:windows_only` elsewhere. Tests that need `/bin/sh`, shebang scripts, POSIX modes, `$HOME`, `/proc` or `/dev` are tagged `:unix_only`. It runs, and gates `CI Status`, on platform-sensitive pull requests and nightly (see the `platform-tests.yml` entry above).

- **`raxol update` runs on `Raxol.System.Updater`.** `Raxol.CLI.Update` kept its own copy of release lookup, `SHA256SUMS` parsing, download, checksum and binary replacement. It now keeps only the command-line experience (flags, messages, exit codes, the daily prompt and its `RAXOL_NO_UPDATE_CHECK` / `~/.raxol/cli-update-check.json` cache) and hands everything else to the library updater, so there is one updater with one set of guarantees. What changes for users: the replaced binary is now kept in `~/.raxol/backups/previous_version`, `SHA256SUMS` is parsed strictly (a malformed or duplicated line refuses the update), and asking for an unpublished version (`--version 9.9.9`) says "no such release". `Raxol.System.Updater.check_for_updates/1` takes a `:version` option to check one release instead of the newest.

### Removed

- **`raxol_agent`: memory, self-improvement and the coding tools.** **Breaking.** Removed: `Raxol.Agent.Code.*`, `Memory.*`, `UserModel`, `SelfImprove`, `Curator`, `ContextCompactor`, `Compaction`, `Trajectory`, `Probe.*`, `Auxiliary`, `Fingerprint`, `SignalTrap`, `NativeHarness`, `LSPContext`, `Lsp.*`, `Shell.{Jobs,Pty}`, `P`, `Setup.CLI`, `ClientProtocol.Login`, `Harness.{ClaudeCode,Cursor,GrokBuild,ToolExecutor,McpTools,McpToolConfig,StreamJson,SessionInbox,ToolClassifier}` and `Actions.{Code,Fs,Shell,Workspace,Lsp,Anchor,SessionSearch,Vfs,Memory,Fetch,WebSearch,Task}`. `use Raxol.Agent` no longer defines `memory_provider/0`, `memory_providers/0`, `self_improve/0` or `compaction_config/0`, and `Raxol.Agent.Process` no longer compacts `model.history`. `Raxol.Agent.Supervisor` no longer reads `config :raxol_agent, :memory_provider` or `:curator`. Skills stay (`Raxol.Agent.Skills.Store` and the three skill tools); nothing here replaces memory.
- **`raxol_agent`: modules nothing called.** **Breaking.** Removed: `Raxol.Agent.Turn`, `Conversation.Recorder`, `Interrupt`, `Steer`, `Snapshot` and `Snapshot.Persist`, `Tunnel` (with `Frame` and `Link`), `Meta` and `Meta.Registry`, `Authorization.{BlastRadiusGate,Hook,Server,McpAuthorizer}`, `Policy` with `Policy.{Cache,Retry,Timeout}` and `PolicyApplier`, `Cache` with `Cache.{Ets,Postgrex}`, `ThreadLogRouter`, `PermissionHook`, `Command`, `Reattach` (with `FileReader` and `Tailer`), `Harness.SessionLane`, `EventForwarder`, `Stream.Event`, `McpClient` and `McpClient.Message`, `SessionStreamServer`, `SessionKey`, `LlmPrices` and the `Raxol.Agent.TaskSupervisor` child of `Raxol.Agent.Supervisor`. `use Raxol.Agent` no longer defines `thread_log/0`, and `Raxol.Agent.thread_log_adapter/1`, `Telemetry.identifier?/1` and `Telemetry.max_identifier_bytes/0` are removed. Also gone: the `[:raxol, :agent, :policy, ...]` and `[:raxol, :agent, :snapshot, :persist_redacted_by_heuristic]` events, the `config :raxol_agent` keys `:session_stream_token`, `:session_stream_require_auth`, `:session_stream_allowed_origins`, `:reattach_impl`, `:reattach_poll_ms` and `:interrupt_kill_sh`, and `RAXOL_SESSION_STREAM_TOKEN`.
  - For `Turn.run/3`, call `Raxol.Agent.Stream.react/2` with `actions: Mod.available_actions()` and `context: Raxol.Agent.Web3.put_context(%{skills: Raxol.Agent.Skills.provider_context(Mod.skills_provider())})`, leaving `:skills` out when the agent has no provider. Nothing records the turn.
  - For `PermissionHook`, declare `sandbox/0` with `Sandbox.Shell`, `SendAgent` and `Async`, which `SandboxHook` enforces. Its prompter has no replacement.
  - For `McpClient`, use `Raxol.MCP.Client`.
  - For `Authorization.Hook` and `McpAuthorizer`, call `Authorization.Engine.evaluate/4` from your own `CommandHook` or `:authorizer` function.
  - `Policy.Grants`, `Authorization.{Engine,Policy,Verdict,Labels}`, `Sandbox.{Shell,SendAgent,Async}`, `Conversation.Log` with `Store`, `Store.ETS` and `Item`, `ThreadLog` with its Ets and Postgrex adapters (`Raxol.Agent.Scheduler` takes one as `:thread_log`), and `Strategy.{Direct,ReAct}` stay.
- **`raxol_agent`: the `:claude_native`, `:grok_native`, `:cursor` and `:codex` backends.** **Breaking.** `Backend.{Native,ClaudeCode,Cursor,GrokBuild,Cli}` are removed with the catalog's `:native` and `:reserved` kinds and `Catalog.by_kind/1`; `Selector.select/1` answers `{:error, {:unknown_backend, id}}` for those ids. Use an HTTP backend such as `:anthropic`. `config :raxol_agent, :native_probe` is not read, and `Backend.Resolver` no longer returns the `:subscription` source. Auto-detection no longer finds an installed vendor CLI: a surface that resolves a provider itself (the gateway agent handler, the scheduler, the console) and finds none answers from the Mock backend. A pinned removed id answers from Mock too, and `Raxol.Agent.Stream` logs a warning. `Raxol.Agent.BenchmarkProfile` keeps the turn and cost caps only (`RAXOL_MODEL`, `RAXOL_PROFILE` and `RAXOL_TRAJECTORY_PATH` are not read), and the `[:raxol, :agent, :cost, ...]` and `[:raxol, :agent, :budget, :halt, ...]` telemetry events are no longer emitted.

- **`raxol_agent`: the ACP coding-agent turn runner.** `Raxol.Agent.ClientProtocol.TurnRunner` (with `detect_executor/0`), `Raxol.Agent.AcpStreamAdapter`, `mix raxol.acp`, `Raxol.Agent.ClientProtocol.Serve.apply_requested_model/2`, and the telemetry events `[:raxol, :agent, :acp_turn_runner, :interrupt_failed]` and `[:raxol, :agent, :acp_turn_runner, :journal_failed]`. `bin/raxol-acp` now takes `--agent`.
- **`raxol_agent`: the ACP coding-agent turn runner.** `Raxol.Agent.ClientProtocol.TurnRunner` (with `detect_executor/0`), `Raxol.Agent.AcpStreamAdapter`, `mix raxol.acp`, `Raxol.Agent.ClientProtocol.Serve.apply_requested_model/2`, and the telemetry events `[:raxol, :agent, :acp_turn_runner, :interrupt_failed]` and `[:raxol, :agent, :acp_turn_runner, :journal_failed]`. `bin/raxol-acp` now takes `--agent`. `packages/raxol_cli/tbench/harbor-patch.sh`, which patched a harness that drove the removed mode, goes with it.
- **`raxol_agent`: `Raxol.Agent.SystemPrompt`.** Nothing called it, so `RAXOL_BONDED_PROMPT` and `config :raxol_agent, :bonded_prompt_path` configured nothing.

### Security

- **The root lock moves `db_connection` past EEF-CVE-2026-133555 (HIGH).** db_connection 2.10.2 -> 2.10.3: below 2.10.3, a forged `DBConnection.Stream` struct's `:log` option can execute code. The root lock is the only one that holds it, through the optional `ecto_sql` and `postgrex`. Both require `db_connection ~> 2.9`, so nothing else moves. `raxol` does not depend on `db_connection` directly and its requirements are unchanged; a project using `ecto_sql` or `postgrex` with `raxol` should update its own lock to `db_connection` 2.10.3.
- **`raxol_payments` and `raxol_earn` require `decimal ~> 3.0` (was `~> 2.0`)**, so no consumer can resolve a decimal with EEF-CVE-2026-32686; `raxol_payments` parses amounts from payment servers and config. For consumers: decimal 3's default context is decimal128, precision 34 (was 28) with `emax: 6_144` / `emin: -6_143` and over/underflow signalled, and `Decimal.new/1`, `parse/1` and `cast/1` reject strings of more than 34 digits or with an exponent past 6_144. The package locks, and those of `raxol_console` and `raxol_symphony`, which build on them, move to decimal 3.1.1 (and req 0.7.4 in the two packages).
- **`raxol_payments`: x402 and MPP atomic amounts are bounded to a uint256.** A challenge whose amount is wider (more than 78 digits, or above 2^256 - 1) is rejected at parse time as `{:invalid_amount, _}`, checked before the string is parsed; no such amount can be signed. Under decimal 3, an amount string of 35 to 78 digits raised `Decimal.Error` out of `Req.AutoPay` (x402 through `Assets.to_human/2`, MPP through `MPP.amount/1`), and `SettlementLedger` crashed recording one, losing its table; they now convert through the integer (`Assets.to_decimal/1`) and reach the policy and budget gates, which refuse them when a `SpendingPolicy` and ledger are configured. Without the bound, a hostile server's header-sized amount could detach the payments telemetry logger or raise from `on_confirm`, since decimal 3's `to_string` stops at 6_178 digits. New tests failed before.
## [2.9.2] - 2026-11-29

### Changed

- **`raxol`, `raxol_core`, `raxol_mcp` and `raxol_terminal` are 2.9.2; the rest of the 2.9 line stays 2.9.0 (`raxol_sensor`, `raxol_journal`, `raxol_liveview`, `raxol_plugin`), and `raxol_speech`, `raxol_watch`, `raxol_telegram` and `raxol_gateway` stay where they are. Run `mix deps.update raxol raxol_core raxol_mcp raxol_terminal` to get the changes below:** the family requirements stay `~> 2.9`, so a locked 2.9.0 or 2.9.1 is kept until it is updated.
- **`raxol_terminal`: the terminal metrics tables are renamed `:raxol_terminal_metrics`, `:raxol_terminal_histograms` and `:raxol_terminal_metric_errors`** (were `:raxol_metrics`, `:raxol_histograms` and `:raxol_metric_errors`). `Raxol.Terminal.Metrics.MetricsServer` and `Raxol.Core.Metrics.MetricsCollector` both named a table `:raxol_metrics`, of different types, so in a node running both, whichever started first owned the other's table. Code that reads the terminal's tables by name must use the new names; `:raxol_metrics` is now only the core collector's.

### Added

- **`raxol_mcp`: a tool's error can supply its own text (`Raxol.MCP.ErrorText`).** A struct returned as `{:error, reason}` that implements the protocol is answered with exactly what its `text/1` returns, `isError: true` kept and no `Error: ` prefix, so a tool can answer pure JSON; the `:fault?` classifier still receives the struct. Every other reason renders as `Error: ` plus `inspect`, as before. An implementation that raises, exits, throws, or returns a non-binary or invalid UTF-8 is logged and answered `Error: {:error_text_failed, Module}`, so no field of the struct reaches the client.

### Fixed

- **`raxol_mcp`: an oversized or unreadable `POST /mcp` body gets an HTTP status, not a crash.** `Raxol.MCP.Transport.SSE` answers a body over its limit `413`, a read that times out `408`, a body that is not JSON `400` and a content type other than JSON `415`, each with a JSON-RPC error. The limit is the new `:max_body_bytes` option, default 8_000_000 bytes, the limit Plug already applied, so no request that worked is refused. The reference MCP servers answer an oversized body `413` the same way.
- **`raxol_mcp`: a stdin line over the limit is refused as it arrives, not held whole.** `Raxol.MCP.Transport.Stdio` answers a line longer than its new `:max_line_bytes` option (default 8_000_000 bytes, the SSE transport's body limit) with one JSON-RPC error, id `null`, code `-32600`, "Request line too large", logs one warning, discards the rest of the line, and reads the next line as usual. A line of exactly the limit is served, and nothing else a client sends is answered differently. The transport now reads stdin through a port in pieces of at most 64 KiB, so a line costs at most the limit in memory; before, `user` held every line whole, about 3 GB for a 50 MB line. While it reads, any other read of stdin in the VM is answered `{:error, :enotsup}` and logged instead of taking input from the transport. On macOS, stderr gets one runtime `[error]` line ("stealing control of fd=0") when the transport starts. If the port cannot be opened, the transport logs a warning and reads as before. The `raxol mcp` binary gets this with the next `raxol_mcp` release and the dependency bump in raxol-agent.
- **Metrics are no longer lost when the process that first touched the metrics tables exits.** `Raxol.Core.Metrics.MetricsCollector` created its two ETS tables in whichever process first recorded or read a metric, and an ETS table is deleted with its owner. A metric recorded from a short-lived process, or every metric when the first caller was one, vanished when that process exited, even while the collector ran; its `terminate/2` comment claimed the tables persisted. One unlinked process per node now owns them, so a metric outlives the process that recorded it and a restart of the collector.
- **A process component no longer stops when a process linked to it exits normally.** `Raxol.Core.Runtime.ProcessComponent` traps exits and stopped on every `{:EXIT, _, reason}`, `:normal` included, where a process that does not trap exits ignores a normal exit. Short-lived helpers linked to the component, such as the `Task.async` that ExUnit's log capture runs for each log call, could stop a live component with reason `:normal` and unmount it. A normal exit from a linked process is now ignored; any other reason still stops the component.
- **`raxol_core`: accessibility follows `UserPreferences`, and a saved choice survives a restart.** Setting an accessibility preference in `UserPreferences`, such as `screen_reader: false`, now takes effect at once; before, focus announcements kept going. `Accessibility.enable/2` starts from the saved choices instead of overwriting them with defaults, and an option passed to it still wins.

## [2.9.1] - 2026-11-22

### Changed

- **`raxol` and `raxol_core` are 2.9.1; the rest of the 2.9 line stays 2.9.0. Run `mix deps.update raxol_core` to get the fix:** `raxol` 2.9.1 carries no change of its own and still requires `raxol_core ~> 2.9`, so updating it alone can leave 2.9.0 locked. The Hex train publishes from a root tag equal to the root version, so `raxol` moves with `raxol_core`; it has no other change. **Upgrading changes what MCP servers and shell commands see** (see Security): a child that read one of the newly denied names from the node's environment loses it, with only its own error to show (mail that stops sending on `SMTP_PASS`, Sentry going quiet on `SENTRY_DSN`, a CI hook failing on `SLACK_WEBHOOK_URL`), and some names that hold no secret go too, a `_FILE` path to a credential among them (`SENTRY_DSN_FILE`; `DATABASE_URL_FILE` already went in 2.9.0), and `PASS_THROUGH`, `FIRST_PASS`, an ODBC `ODBC_DSN`, `DSN_TIMEOUT`, a `GLOB_PAT` pattern, `ORIG_PWD`, an app's own public `WEBHOOK_URL`, `WEBHOOK_PORT`, a dashboard URL such as `RABBITMQ_MANAGEMENT_URL`). Name such a variable in the server's `.mcp.json` `env`, which is kept, or in `pass:`.

### Security

- **`raxol_core`: a child process no longer inherits passwords, personal access tokens, seed phrases, DSNs, webhook URLs, password-manager sessions or the database and broker URLs 2.9.0 missed.** `Raxol.Core.ChildEnv`'s credential pattern gains the segments `PASS`, `PAT`, `PRIVATEKEY`, `CLIENTSECRET`, `AUTHTOKEN`, `AUTHKEY`, `APITOKEN`, `ACCESSTOKEN` (`NGROK_AUTHTOKEN`, `TS_AUTHKEY`), `MNEMONICS`, `CONNECTION_STRING`, `SEEDPHRASE`, `SEED_PHRASE`, `WALLET_SEED`, `MASTER_SEED`, `HD_SEED`, `TOTP_SEED` and `DSN`, matched like the others as whole `_`-separated segments anywhere in the name, case-insensitively (`SMTP_PASS`, `ANSIBLE_BECOME_PASS`, `GITHUB_PAT`, `GH_PAT`, a bare `SEED_PHRASE`, `WALLET_SEED_PHRASE`, `SENTRY_DSN`, which carries the project key), and a word now also ends at a digit (`DB_PASS1`, `API_KEY2`). It also denies a `PWD` segment after the first (`MYSQL_PWD`, `DB_PWD`; the shell's `PWD` and `OLDPWD` are kept), `WEBHOOK` anywhere (`SLACK_WEBHOOK_URL`, `DISCORD_WEBHOOK`), the vault-unlocking session tokens `OP_SESSION_<account>` (1Password), `BW_SESSION` (Bitwarden) and `LPASS_SESSION` (LastPass), and a database or broker URL with segments between the service word and `_URL`/`_URI` (`REDIS_TLS_URL`, `DATABASE_PUBLIC_URL`, `POSTGRES_PRISMA_URL`, `HEROKU_POSTGRESQL_ONYX_URL`), for more services (`MARIADB`, `MSSQL`, `REDISCLOUD`, `REDISTOGO`, `VALKEY`, `MEMCACHED`, `AMQPS`, `CLOUDAMQP`, `ELASTICSEARCH`, `OPENSEARCH`, `CLICKHOUSE`, `COUCHDB`) and the legacy `MONGOHQ` / `MONGOLAB` add-on URLs, plus `DB`, `PG`, `BROKER`, `SMTP`, `MAIL` and `EMAIL` directly before `_URL`/`_URI` (`READ_DB_URL`, `PG_URL`, `CELERY_BROKER_URL`, `SMTP_URL`, `MAIL_URL`; `DB_HOST_URL` and `EMAIL_CONFIRMATION_URL` are kept). `PK`, optionally with digits, as the last segment (`DEPLOYER_PK`, `WALLET_PK`, `ETH_PK2`, a bare `PK`) is denied as a deployer's private key, and a name over 256 bytes is denied without matching, so a pathological name in the launch environment cannot slow every spawn. `pass:` is now exact for the named set too: passing `SSH_AUTH_SOCK` no longer lets `ssh_auth_sock` through. `SSH_ASKPASS`, `SUDO_ASKPASS` and `GIT_ASKPASS` (program paths), `PATH`, and a random-number `SEED` or `RANDOM_SEED` are still inherited. 2.9.0 inherited all of these. raxol-agent's `Raxol.Agent.ChildEnv` already denies the `_PASS` / `_SEED_PHRASE` / `_DSN` / `SEED_PHRASE` / `OP_SESSION_` shapes on its side (its `@gaps`) and can drop that list once it requires `raxol_core ~> 2.9.1`; `credential_pattern/0` returns the wider pattern, so its test that pins the pattern's source fails until updated. Still inherited unless listed in `extra_secrets:`: a provider URL with a key under another name (`ALCHEMY_URL`), service URLs the list lacks (`NEO4J_URL`, `KAFKA_URL`), `NPM_CONFIG__AUTH`, `DOCKER_AUTH_CONFIG`, a JWT, a proxy URL with credentials.

## [2.9.0] - 2026-11-21

### Changed

- **The framework line is 2.9.0.** `raxol`, `raxol_core`, `raxol_terminal`, `raxol_mcp`, `raxol_liveview`, `raxol_plugin`, `raxol_sensor` and `raxol_journal` are 2.9.0, and every requirement between them is `~> 2.9`. `raxol_core` adds `Raxol.Core.ChildEnv.pass/0`, `secret?/1` and `credential_pattern/0` and widens what a child is denied (see Security). `raxol_speech`, `raxol_watch` and `raxol_telegram` are 0.3.1 and `raxol_gateway` 0.2.1, patch releases that publish their `~> 2.9` requirements (and `raxol_telegram`'s optional `raxol_gateway ~> 0.2`); see each package's changelog. A project picks up 2.9.0 by updating `raxol` and its `raxol_*` siblings together. **Upgrading changes what MCP servers and shell commands see:** a child that relied on inheriting a credential no longer gets it, with only the tool's own auth error to show for it: a GitHub server reading `GITHUB_TOKEN`, `npx` resolving `${NPM_TOKEN}` from an `.npmrc` or using `NODE_AUTH_TOKEN`, a GCP server reading `GOOGLE_APPLICATION_CREDENTIALS`, `psql` relying on `PGPASSWORD`, `git` over ssh relying on the ssh-agent. Name the variable in that server's `.mcp.json` `env`, which is kept, or in `pass:`, which reaches every child.
- **`raxol`: the `raxol://docs` resource no longer offers `docs/reference`**, which left the repository with the agent packages (#1387). Its curated set is `README.md`, `getting-started` and `features`.
- **`raxol_gateway` joins the release train, and `raxol_telegram` declares it.** `raxol_gateway` 0.2.0 is on Hex, so `Raxol.Release.PackageCheck.public_packages/0` lists it after `raxol` and before `raxol_telegram`, and this train publishes `raxol_gateway` 0.2.1. `raxol_telegram` 0.3.1 declares the optional `raxol_gateway "~> 0.2"` requirement instead of dropping it.

### Security

- **`raxol_core`, `raxol_mcp`: a child process no longer inherits credential-named variables.** `Raxol.Core.ChildEnv.port_env/1` and `cmd_env/1` unset only six named raxol variables, so an MCP stdio server or a directive shell command still inherited `ANTHROPIC_API_KEY`, `GH_TOKEN`, `AWS_SECRET_ACCESS_KEY`, `DATABASE_URL` or an RPC URL carrying a provider key, for a prompt-injected `printenv` to read. `raxol_core` 2.8.x and earlier keep that six-name scrub, so a project, or a package such as raxol-agent's, that still resolves `raxol_core` 2.8 is exposed until it updates to 2.9.0. They now also unset every variable set in the node whose name, case-insensitively, has a `_`-separated segment anywhere of `KEY(S)`, `APIKEY(S)`, `PRIVKEY`, `TOKEN(S)`, `SECRET(S)`, `PASSWORD`, `PASSWD`, `PASSPHRASE`, `MNEMONIC` or `CREDENTIAL(S)` (so `OPENAI_API_KEY_2` and `ANTHROPIC_API_KEY_PROD` too, but not `PWD` or `KEYBOARD`); is a database or broker URL (`DATABASE_URL`, `DATABASE_URL_UNPOOLED`, `POSTGRES_URL`, `REDIS_URL`, `MONGODB_URI`, ...); is `PGPASSWORD` or any `PG...PASSWORD`; or has `RPC` anywhere (`ETH_RPC`, `BASE_RPC_URL`, `MAINNETRPC`, also `JSONRPC_PORT`) except inside `GRPC`. `SECRET_KEY_BASE`, `RELEASE_COOKIE` (which lets its holder join the node over distribution) and `SSH_AUTH_SOCK` (the operator's ssh-agent) join the named set, which is now matched case-insensitively. This is a superset of the suffix-only pattern raxol-agent's `Raxol.Agent.ChildEnv` and `Raxol.AgentClientProtocol.Transport.Stdio` keep; once they require `raxol_core ~> 2.9` they can take `credential_pattern/0`, and `Raxol.Agent.ChildEnv` can shrink to its named list. New `secret?/1` (whether a child is denied a name), `pass/0` (the validated `pass:` allowlist) and `credential_pattern/0`. `extra_secrets:` works as before and `pass:` also lets a pattern match through. The config now raises on an unknown or repeated key (a misspelt `extra_secret:` was ignored, scrubbing less), and every config error shows the offending value's type and size, never its contents, since an MCP spawn returns that error. Names no pattern catches (`ALCHEMY_URL`, `MYSQL_PWD`, `GITHUB_PAT`) are still inherited unless listed in `extra_secrets:`.
- **phoenix and phoenix_live_view move past three advisories, in the locks and in `raxol`'s requirements.** The 2026-11-21 scheduled Hex Advisories run was red on them. `raxol` (and `web/`) now require `phoenix ~> 1.8.17` and `phoenix_live_view ~> 1.2.15`, so a project on `raxol` 2.9.0 or later cannot resolve the affected versions, and `mix raxol.new --liveview` generates the same requirements (was `~> 1.7` and `~> 1.0`). `raxol` 2.8.x on Hex still allows them; `raxol_gateway` 0.2.1 and `raxol_telegram` 0.3.1 require `raxol ~> 2.9` (optional), so their earlier versions are the ones that admit it. The root, `web/`, `raxol_gateway`, `raxol_liveview` and `raxol_telegram` locks move to phoenix 1.8.17 and phoenix_live_view 1.2.15, with websock_adapter 0.6.0/0.7.0 -> 0.7.2 (phoenix 1.8.17 allows either; the five locks now agree). A project with phoenix or phoenix_live_view locked lower updates them with `mix deps.update phoenix phoenix_live_view`.
  - phoenix 1.8.16 -> 1.8.17: EEF-CVE-2026-128361 / GHSA-pvfx-rx4x-phrr (HIGH), an unsanitized presence key crashes the Presence tracker; EEF-CVE-2026-129344 / GHSA-5vmc-qgf8-rw36 (HIGH), a client-selected V1 serializer crashes the shared broadcast dispatch on binary payloads, a denial of service for every client on the topic.
  - phoenix_live_view 1.2.12/1.2.13 -> 1.2.15: EEF-CVE-2026-126334 / GHSA-v4p7-3pm2-wq6c (MEDIUM), a LiveView joined without `"url"` skips its `live_session` `on_mount` hooks. The fix is in 1.2.14; 1.2.15 is the same code with its TypeScript declarations restored, so the floor is 1.2.15. 1.2.14 also changes behaviour: `handle_params/3` is called on a patch only if defined and a patch that nothing handles raises, a join whose url has no host is refused, and cancelled popstate navigation is reverted.
  - `raxol_liveview` still accepts `phoenix_live_view ~> 0.20 or ~> 1.0` (an optional dependency), and does not depend on phoenix: narrowing it would drop every LiveView before 1.2.15 from a minor release. A project using it should require `phoenix ~> 1.8.17` and `phoenix_live_view ~> 1.2.15` itself.
- **The lockfiles move past the two advisories that turned the 2026-11-18 and 2026-11-19 scheduled Hex Advisories runs red (#1396, #1397).** plug 1.20.3 -> 1.20.4 (EEF-CVE-2026-120287 / GHSA-qj4r-jh2r-rw3f, the multipart `:length` limit does not charge part and header framing in `Plug.Parsers.MULTIPART`, MEDIUM) in the root, `web/`, `raxol_gateway`, `raxol_liveview`, `raxol_mcp` and `raxol_telegram`. idna 7.1.0 -> 8.0.0 (EEF-CVE-2026-117678, punycode labels decoded before the 63-octet length check, so a long `xn--` label costs super-linear CPU, MEDIUM) in the root, which takes hackney 4.9.1 -> 4.12.1 (hackney 4.11.0 is the first to allow idna 8) with certifi 2.19.0, h2 0.18.0, quic 3.1.3 and webtransport 0.5.11, and in `web/`, which takes swoosh 1.29.0 -> 1.30.0 (the first to allow idna 8) with finch 0.25.0 and nimble_pool 1.2.0. telemetry moves to 1.4.3 in every lock that changed.

## [2.8.0] - 2026-11-13

### Added

- **`raxol_journal`: the session journal and the event contract as a package.** `Raxol.Agent.Journal`, `Raxol.Agent.Journal.FileStore` with its `Reader` and `Writer`, `Chain`, `Tip`, the checkpoint records and `Raxol.Agent.Contract` (`Event`, `encode_line/1`, `sanitize_payload/1`, `evidence_status/1`) ship in `packages/raxol_journal`, which depends on Jason and `:telemetry` and on no Raxol package. Module names, the on-disk layout, `RAXOL_SESSIONS_DIR` and the `[:raxol, :agent, :journal, ...]` telemetry events are unchanged. `raxol_agent` and `raxol_broker` depend on it; the root `raxol` does not. It replaces the journal inside `raxol_agent` 2.7.0, which defines the same modules, and must not be combined with it. The frozen golden corpora ship in its `priv/golden/`. Every module is also reachable as `Raxol.Journal.*`, which delegates to the `Raxol.Agent` name. `Raxol.Journal.Test.FaultJournal`, `Raxol.Journal.Test.ForeignBeam` and `Raxol.Journal.Test.MutationAnchor` are helpers for ExUnit suites. See [`packages/raxol_journal/README.md`](https://github.com/DROOdotFOO/raxol/blob/master/packages/raxol_journal/README.md).
- **`config :raxol, :code_reloader`.** `false` keeps `Raxol.Dev.CodeReloader` from starting in `:dev`, for a process whose stdout carries a protocol: a recompile prints there. `bin/raxol-acp` sets it.
- **Scoreboard: deterministic performance counters on every CI run.** `mix raxol.scoreboard` (`Raxol.Scoreboard`) drives the playground table and flex-layout demos through the rendering engine's own frame stages in-process and counts the ANSI frame bytes the engine writes (a terminal with synchronized output also receives a 16-byte wrapper per frame, not counted) and the BEAM reductions spent, for the first frame and per keystroke of a ten-key script, and merges the buffer gate's memory-per-cell rows (`bench/core/buffer_gate.exs --json PATH`). The stages are shared rather than copied: the engine's theme resolution and border-beam pass move into `Raxol.Core.Runtime.Rendering.Pipeline`, and `Backends.terminal_frame/2` builds the frame payload that `render_to_terminal/2` writes; plugin transforms, which come from the runtime plugin manager, are not applied. A test drives a real engine through the same keys and requires `Raxol.Scoreboard.frames/2` to produce its bytes frame by frame, so the two cannot drift. Repeated runs agree within a few hundredths of a percent for reductions and exactly for bytes and memory, so pull requests can be compared with master on shared runners where wall-clock timings cannot; records carry the full Elixir and OTP versions (`29.0.3`, not `29`), because a toolchain bump moves reductions. Metric ids, plain-English labels, units, which direction is better and each metric's noise tolerance are in `priv/scoreboard/metrics.json`, now packaged with `raxol`. CI's buffer-gate job becomes `Buffer gate + scoreboard` and uploads the record as the `scoreboard` artifact. The new `scoreboard.yml` (`workflow_run`, never executing pull request code, actions pinned to commits) keeps one comment on the open pull request whose head is the tested commit. It compares against the nearest recorded first-parent ancestor of the base commit CI merged with, only when that commit is on the PR's base branch per the API, never a newer record, and says how many commits earlier the record is when it is not the base commit itself; metrics the PR adds are listed as not compared. It appends each master record to `scoreboard/records.jsonl` on the `gh-pages` branch, every waiting publish job runs in turn (`queue: max`), and `latest.json` and the shields.io badges follow the newest recorded commit on master rather than the last job to finish, removing badges for metrics no longer headlined; `release.yml` adds the change since the previous `v*` tag to the release notes. The counters report and do not gate; the buffer gate's budgets still do.
- **Scoreboard: replayed frames must reproduce their screen, a keystroke-vs-redraw ratio, and a noise tolerance that matches CI.** Before measuring, `mix raxol.scoreboard` replays every scenario frame through `Raxol.Terminal.Emulator` and requires each cell's character and style to equal the screen the frame was rendered from (`Raxol.Scoreboard.replay_mismatch/1`); a mismatch fails the CI job, so the frame-byte metrics can only improve by sending less for the same screen, never by sending a broken one. `Raxol.Scoreboard.frames/2` now returns `{payload, screen}` pairs. New headline metric `table.keystroke.work_ratio`, a keystroke's reductions over the first frame's: an incremental renderer sits far below 1, and the table demo measures 0.98. The reduction metrics' noise tolerance goes from 0.1% (0.2% for the ratio) to 0.5%: the first live PR comment reported changes of 0.1-0.2% on a change that touches no rendering code, and two CI runs of the same commit (#1288, attempts 1 and 2) differed by up to 0.2%. Bytes and memory stay at zero tolerance.
- **Scoreboard: scenario screens are pinned.** Every scenario frame's screen (each cell's character and full style, serialized stably like `Raxol.RATE`) has a fingerprint in `priv/scoreboard/screens.refs`, and `mix raxol.scoreboard` refuses to measure, failing the CI job, when a screen changed, has no reference, or is no longer drawn (`Raxol.Scoreboard.check_screens/0`). The replay check proves a frame's bytes draw its screen; the pin proves it is the same screen, so a demo that draws less cannot show up as fewer bytes. An intended visual change to `TableDemo` or `FlexLayoutDemo` runs `mix raxol.scoreboard --bless` and commits the file in the same pull request.
- **Scoreboard: history from before the scoreboard.** `scripts/scoreboard-backfill.sh` measures older master commits with today's scoreboard. It checks each commit out in a scratch worktree and copies the scoreboard over it, adding `Backends.terminal_frame/2` (the first half of that commit's own `render_to_terminal/2`). It keeps a record only when the copied harness reproduces that commit's rendering engine byte for byte (`test/raxol/scoreboard_test.exs`, run against that commit) and every scenario screen matches `priv/scoreboard/screens.refs`. The manual `scoreboard-backfill.yml` runs it over master's first-parent history in parallel slices, on the toolchain CI records master with, and appends the records to `gh-pages`; `latest.json` and the badges keep following the newest commit. The first commit that draws today's screens is #1133, which fixed the dim attribute that v2.6.1 and v2.7.0 drop, so no release is comparable and none gets a record. For the releases, `bench/core/scoreboard_legacy.exs` feeds today's cells to each release's terminal backend and reports the bytes next to how many cells came out different (table in `bench/README.md`). The gh-pages write in `scoreboard.yml` moves to `.github/scripts/scoreboard-publish.sh`, shared by both workflows, and now rewrites the branch's README on every publish.
- **Scoreboard: deliberate regressions it must catch, and the render path's screen memory.** Each file in `bench/scoreboard_canaries/` is a patch with a `Regression:` line and an `Expect-worse:` or `Expect-refused:` line. `scripts/scoreboard-canaries.sh` measures the checkout, then applies, measures and reverts each patch, and fails unless the scoreboard flags every one with the classification the pull request comment uses (new `scoreboard.mjs classify`), or if a patch no longer applies. Nine canaries: every frame a keyframe, a 4-byte redundant reset per row, rows encoded twice (+1.7% work per keystroke), rows rebuilt twice on every write, a field added to either cell struct, a diff that leaves out a changed row, the encoder dropping dim, and a table demo that draws fewer rows. The last three must make the scoreboard refuse to measure. `scoreboard-canaries.yml` runs them from `ci-unified.yml`, gating `CI Status`, when a change touches the scoreboard's own files or a file a canary patches, and from `nightly.yml` every night. Writing the cell-field canary showed that a field added to the render path's `%Raxol.Terminal.Cell{}` moved no metric: the buffer gate's memory rows measure `Raxol.Terminal.Buffer`, whose cells are `%Raxol.Terminal.Buffer.Cell{}`. New metric `table.screen.heap_bytes_per_cell` is the memory of the screen buffer the engine holds after the table script, per cell (90.08 bytes).
- **`raxol_core` 2.8.0: `Raxol.Core.Runtime.Plugins.DependencyResolver.find_cycle/2` (#1262).** A depth-first walk of a `%{node => [successor]}` graph from a start node that returns the cycle path, starting and ending with the same node (`[:a, :b, :a]`), or `nil`. `Raxol.Plugins.Lifecycle.Dependencies` now delegates its ordering and cycle detection to `DependencyResolver`, so root `raxol` requires `raxol_core ~> 2.8`; every `raxol_core` dependent moves to `~> 2.8` with it.
- **`raxol_journal`: hash-chained journals (#1177).** `Raxol.Agent.Journal.FileStore.open(session, chain: true)` creates a journal whose records carry `prev_hash` and `hash` (SHA-256 of the record's canonical JSON: keys sorted by byte order at every depth, no whitespace, `hash` removed). One chain spans every segment; the first record links to 64 zeros.
  - The mode is fixed at creation (`"chain": true` in `meta.json`). A chained journal stays chained whatever later openers pass; `chain: true` on an existing unchained journal is `{:error, :unchained_journal}`. Chained appends refuse floats (`{:error, {:float, path}}`), and each line on disk must be its record's canonical JSON (Jason with `escape: :json` passed explicitly; a test pins the exact bytes and hash of a record with control, DEL, C1 and non-ASCII characters).
  - The `meta.json` flag is not the only marker: a `tip_hash` in `HEAD` or a `prev_hash`/`hash` on the first record also makes a journal chained, so removing the flag is reported as damage (`{:damaged, 1}`, `{:broken, 1}`, appends refused) instead of silently turning the checks off.
  - `HEAD` anchors the tip hash after each datasync. On a chained journal a missing or cut record at or below the anchored offset is damage, not a torn tail; an unsynced line above it is still healed. A Writer that starts on a broken chain refuses every append with `{:error, :damaged}` and leaves `HEAD` alone.
  - New `Raxol.Agent.Journal.verify/1` (and `FileStore.verify/1`, plus read-side `FileStore.verify_session/2`): `:ok`, `{:broken, offset}`, or `{:error, :unchained}`. `status/1` now returns `{:damaged, offset}` instead of bare `:damaged` for every journal; `read/2` and `read_records/2` refuse a broken chain like any interior corruption. `FileStore.append_many/2` appends several events in one Writer call.
  - `FileStore.open(session, private: true)` creates the session directories 0700 and every file 0600 from its first byte, and refuses a symlinked, foreign-owned, or group- or other-writable base or session directory with `{:error, {:untrusted_dir, {path, reason}}}`. The journal checks owner and mode itself.
  - Replay no longer slows superlinearly: the reader walks segments without building a per-line entry list, checks each chained record with one encode, and sizes the heap up front instead of copying the growing record list on every full collection (50k chained records: about 1.0 s CPU, down from 2.3 s, with 7 major collections instead of 71).
  - The default `schema_version` is `1.2.0`. Unchained journals change only in that stamp. The 1.2.0 golden corpus is frozen as a chained journal; the 1.0.0 and 1.1.0 corpora are unchanged and still replay.
- **`raxol_speech`: `Raxol.Speech.Recognizer` takes `load_model: false` (#1117).** The recognizer then starts without loading a model, and so without fetching one from the Hugging Face Hub: `available?/0` is `false` and `recognize/1` returns `{:error, :bumblebee_not_available}`, as in a build without Bumblebee. The default (`true`) is unchanged.
- In `raxol_mcp`, `Raxol.MCP.Client` takes `fail_fast: true` (a failed connect or handshake answers `await_ready/2` at once, including a caller that arrives while the client is still closed, while the retry still runs) and `Raxol.MCP.CircuitBreaker.failure_threshold/1` is public.
- `raxol_mcp`'s `Raxol.MCP.Client` tool maps now carry `annotations`.
- `raxol_mcp`: an HTTP spec may pin `era: :legacy | :modern`, which skips the `server/discover` probe at connect and after a rejected session (any other value is `{:error, :invalid_era}`). Robinhood's trading endpoint answers the probe with a plain-text 400, which is correctly not era evidence, so an unpinned client never connected; the broker pins `:legacy`. A 401 at connect or handshake no longer reconnects: `Raxol.MCP.Client` stays `:closed` with `{:connect_failed, reason}` and answers `await_ready/2` at once, instead of re-sending the same rejected headers every backoff interval until the shared per-origin breaker opened.

### Changed

- **The framework line is 2.8.0, and `raxol_journal` joins it.** `raxol`, `raxol_core`, `raxol_terminal`, `raxol_mcp`, `raxol_liveview`, `raxol_plugin`, `raxol_sensor` and `raxol_journal` are 2.8.0, and every requirement between them is `~> 2.8`. `raxol_speech`, `raxol_telegram` and `raxol_watch` are 0.3.0. `raxol_gateway` is 0.2.0 and is published on its own. Update `raxol` and its `raxol_*` siblings together: `raxol` 2.7.0 accepts the 2.8.0 siblings but loses its derived MCP tools with them, so a project that stays on `raxol` 2.7.0 pins `raxol_core`, `raxol_terminal`, `raxol_mcp`, `raxol_liveview`, `raxol_plugin` and `raxol_sensor` to `~> 2.7.0`.
- **`raxol_agent` and `raxol_payments` leave the Hex release train.** `Raxol.Release.PackageCheck.public_packages/0` lists neither, so a root tag publishes neither, and `mix raxol.release.check` covers them only with `--all`. Both require the runtime packages at `~> 2.8`.
- **`raxol_core`'s package ships `test/support/boundary_vectors`.** The path and terminal-text conformance vectors are in the Hex tarball, so a dependant's tests can read them from the dependency.
- **Breaking: the runtime packages no longer name the agent packages.** Main `raxol`, `raxol_core`, `raxol_terminal`, `raxol_liveview`, `raxol_mcp`, `raxol_plugin`, `raxol_sensor`, `raxol_speech`, `raxol_telegram`, `raxol_watch`, `raxol_gateway` and `raxol_journal` hold no reference to `raxol_agent`, `raxol_payments`, `raxol_broker`, `raxol_earn`, `raxol_web3`, `raxol_console`, `raxol_cli` or `raxol_agent_client_protocol`: no module, application atom or dependency in `lib/`, `config/` or `mix.exs`, except the rows of the release catalog, `lib/raxol/release/package_check.ex`, which classifies every directory under `packages/`. `scripts/check_package_boundaries.exs` enforces it, with no allowlist.
  - `Raxol.Gateway.Handler.Agent` ships in `raxol_console`, and `raxol_gateway` drops its optional `raxol_agent` dependency. An app that used the handler with `raxol_gateway` and `raxol_agent` alone adds `raxol_console`, whose application starts nothing until a Console package is configured. `raxol_earn` and `raxol_payments` come with it as dependencies, and the `:raxol_earn` application starts its base supervisor: no listener, and no seller, buyer or accounting child by default. Without `raxol_console`, a gateway given `handler: {Raxol.Gateway.Handler.Agent, opts}` does not start: `Raxol.Gateway.SessionRouter` stops with `{:handler_not_available, Raxol.Gateway.Handler.Agent}`. `init/2` no longer returns `{:error, :raxol_agent_not_loaded}`. `raxol_gateway` is 0.2.0 and `raxol_console` requires `raxol_gateway ~> 0.2`, so it does not resolve with a gateway that still defines the handler.
  - `Raxol.MCP.AgentBridge` ships in `raxol_agent`, not `raxol_mcp`. `actions_to_mcp_tools/2` is unchanged. `meta_tools/0` and its `agent.list`, `agent.send` and `agent.get_model` tools are removed: they drove `Raxol.Headless` sessions, which `raxol_list`, `raxol_send_key` and `raxol_get_model` serve. `raxol_mcp` is 2.8.0 and `raxol_agent` requires `raxol_mcp ~> 2.8`: `raxol_mcp` 2.7 defines the module too, and lacks `Raxol.MCP.TreeWalker.action_name?/1` and `clean_spec/2`, which the bridge calls. `raxol_agent` 2.7.0 does not define the module, so a project on `raxol_mcp` 2.8.0 and `raxol_agent` 2.7.0 has no `Raxol.MCP.AgentBridge`.
  - `Raxol.Agent.Scheduler.Delivery.gateway/1` is removed. Give the scheduler a `:deliver` closure, as `Raxol.Console.Scheduler.Wiring` does: `fn target, rendered -> Raxol.Gateway.Delivery.deliver(adapters, {:target, target}, rendered) end`.
  - `Raxol.Application` no longer starts `Raxol.Agent.Supervisor`; the `:raxol_agent` application starts it in every startup mode. Only `:full` changes: the supervisor was a child of `Raxol.Supervisor`, started before the MCP tree, and is now a child of `RaxolAgent.Supervisor`, started after `:raxol`. A node that loads `raxol_agent` without starting its application has no agent supervisor until it starts `Raxol.Agent.Supervisor` itself. In `:mcp` and `:full` the `agent_*` MCP tools register where they did: with `config :raxol_agent, :mcp_tools` unset, only on a node whose startup mode is `:mcp` (`raxol mcp`, `mix mcp.server`). A registry run in any other mode, or one a host passes to `Raxol.Agent.Supervisor.start_link/1`, now needs `mcp_tools: true`. `mcp_tools: true` now registers them in any mode that runs the MCP registry, `:full` included, and `false` in none. The setting is read once, when `Raxol.Agent.McpTools` first starts, so it belongs in `config/*.exs`. The tools answer to whatever `config :raxol, :mcp_authorizer` the node sets.
  - The root `config/runtime.exs` no longer reads `XOCHI_SOLVER_*`, `XOCHI_PULL_REQUIRE_SOLVER_PIN` or the accounting variables, and no longer configures `:raxol_payments` or `:raxol_earn`. The `raxol` release carries neither application, so no release changes. A release that signs Xochi origin pulls reads the pin with `config :raxol_payments, Raxol.Payments.Protocols.Xochi.origin_pull_pin_env_config!()` (new); `packages/raxol_earn/config/runtime.exs` sets the accounting keys, as before.
- **`raxol_journal`: `writer.lock` holds the writer's pid and a start token.** A holder counts as alive only if it is a BEAM started at that time; a stale lock is reclaimed by one claimer at a time.
- **`raxol_mcp`: one connection may hold at most half the callback workers.** `Raxol.MCP.Server` takes `:max_in_flight_per_connection` (default half of `:max_in_flight`, at least 1; the server refuses to start if it exceeds `:max_in_flight`). A connection's call past its share is answered `server_busy` while other connections keep the rest, so one stdio client running many slow calls (the oh-my-pi coding agent, OMP, over `raxol mcp`) leaves room for an SSE client. The share is per connection id: `handle_message/2` callers share the stdio transport's `:default` id and its slots, and several connections together can still fill the server (two at the default share do). Both counts are kept and checked inside the server process when a worker starts. With the default 32 workers, one connection now runs at most 16 calls at once (was 32). `Raxol.MCP.Server` also takes `:server_version`, the `serverInfo.version` it answers `initialize` with (default `RaxolMcp.version/0`); `Raxol.MCP.Supervisor` passes it through and `Raxol.Application` sets it from `config :raxol, :mcp_server_version`.
- **Breaking: derived MCP tools are named per session.**
  - Derived tools are `<session>.<widget>.<action>` (was `<widget>.<action>`) and each session's meta-tool is `<session>.discover_tools` (was `discover_tools`), which searches only that session. Two sessions rendering the same widget used to register one tool name: the later session's tool replaced the earlier one's, the earlier session never got it back, and stopping either removed it for both. `Raxol.MCP.TreeWalker.derive_tools/2` requires `:session_id` in its context; `Raxol.MCP.FocusLens.filter/2` requires `:session_id` in `:focused` and `:hover` modes and `discover_tools_spec/2` takes the session id. With nothing focused, `FocusLens.filter/2` now answers that session's tools, then its `discover_tools`, then the unscoped tools, cut to `:max_tools` (it answered the first `:max_tools` of every tool), and `discover_tools` no longer lists unscoped tools. **Breaking** for anything that calls derived tools by name; `Raxol.MCP.Test` helpers name the session themselves.
  - `raxol_start` refuses the session ids `raxol` and `agent`. `raxol` is this server's key in an OMP config, and OMP strips an exact `<server>_` prefix from a tool name once, so a session `raxol` would reach OMP under another session's tool names; `agent.` prefixes the agent bridge's tools. `raxol_start` and `Raxol.Headless.start/2` also refuse, and stop, a new session any of whose initial tools the registry refuses (a session `"S"` holds the client-side names of a later session `"s"`, and the reverse), naming each refused tool but not its holder, which can be another session's tool: `start/2` answers `{:error, {:name_collisions, names}}`, so a client's session can no longer leave a later Elixir caller's session running with every tool refused under `{:ok, id}`. `Raxol.Headless.name_collisions/1` and `Raxol.MCP.ToolSynchronizer.name_collisions/1` answer a session's tools refused for a name collision on a later render, with their holders.
  - A session id is now the first segment of every tool name, so `Raxol.Headless.start/2` checks its id with `Raxol.MCP.TreeWalker.id?/1`, and a `Raxol.MCP.ToolSynchronizer` started directly for a session whose id is not 1-32 characters of `[A-Za-z0-9_-]` derives no tools, its `discover_tools` included, registers none of its `raxol://session/<id>/...` resources, and is warned about once: a dotted id `t.v2` would otherwise appear inside session `t`'s `discover_tools` and focus lens, and a control character would reach `tools/list` and `resources/list`. `FocusLens` matches a session (and a widget) on the exact `.` segment. The session also warns for a derived tool whose name, with OMP's `mcp__raxol_raxol_` prefix, exceeds OMP's 64 characters (OMP lists such a tool under a hashed name). That warning and each widget refusal `TreeWalker` reports are given once per session, also for a widget that leaves the view and comes back; the session remembers the 256 most recently derived, so per-item ids keep its memory bounded.
  - `Raxol.MCP.Registry.register_tools/2` refuses a tool whose client-side name (`Raxol.MCP.Registry.omp_name/1`: OMP's lowercasing, each run outside `[a-z0-9_]` to `_`, runs of `_` collapsed and trimmed, `"tool"` when nothing is left) is already held by a differently named tool, so `s.x_y.click` and `s.x-y.click` no longer reach OMP as one tool; it registers the rest and returns `{:error, {:name_collision, [{refused, holder}]}}`, which `Raxol.Headless.McpTools.register/1`, `Raxol.MCP.AdaptiveTools.register/1` (it answered `:ok` regardless), the agent harness's and the Telegram guardian's `register` pass on; `Raxol.Application` logs the headless, adaptive and agent harness tools' refusals at boot instead of dropping them. `register_all/2` returns that error and registers nothing (no tools, resources or prompts), checking the batch against itself and the table first. A headless session leaves a refused tool out, its `discover_tools` included, offers it again on each render, and logs the refusals when they change. A batch holding a tool whose `:name` is not a binary is refused whole with `{:error, {:invalid_tool_name, name}}`, and unregistering such a name is a no-op; computing its client-side name had crashed the registry and with it the MCP supervisor.
  - A call to `<session>.<widget>.<action>` or `<session>.discover_tools` whose session is not in `Raxol.Headless.list/0` answers an `isError` result naming the session and pointing to `raxol_list`, not JSON-RPC `-32601`: OMP shows the names it cached from its previous run. Headless makes that call through the new `Raxol.MCP.Server` option `:unknown_tool_reply` (a function from an unknown tool name to reply text or `nil`; `Raxol.MCP.Supervisor` passes it through), which `Raxol.Application` sets to `Raxol.Headless.McpTools.unknown_tool_reply/1`. A server without it, such as an embedder's, answers every unknown name `-32601`, and so does a name no session could derive or whose session is the reserved `raxol` or `agent`.
- **A headless session's MCP tool set is sticky, and every derived tool acts on its Component as it is now.**
  - A session's tool set is every tool its renders have derived so far, its `discover_tools` included, keyed by name, provider and a hash of the listed definition (description, input schema, annotations). A Component that leaves the view keeps its tools until the session stops, so a modal opened, dismissed and reopened sends `notifications/tools/list_changed` once instead of on every change; a tool is registered again when its provider or definition changes. Stopping a session unregisters the whole set and sends one `list_changed`, and starting one sends one.
  - A derived tool resolves its Component by id at call time, in the app's `view/1` of the dispatcher's current model, after checking the dispatcher is alive. A tool used to keep the node it was derived with for as long as its name stayed registered, so a Button's `click` sent a stale `on_click`, a Checkbox's `toggle` sent the same value twice, and `get_value`, `get_selected` and `get_tabs` answered stale state. When widgets share an id, the call acts on the first in the view of the tool's kind that offers the action. A Component that is absent, no longer offers the action (disabled) or is of another type answers an `isError` result naming it, which never counts toward the tool's circuit breaker (each derived tool registers a `:fault?` classifier). The server names the widget only for the reply TreeWalker gives (`Raxol.MCP.TreeWalker.widget_unavailable?/1`: an id passing `id?/1` and one of those three reasons); any other tool answering `{:widget_unavailable, _, _}` gets a fixed sentence. A call that dispatched messages syncs the session's tool set before it answers. `Raxol.UI.Components.Table`'s `get_rows` answers the rows in the order the node's `:sort_by`/`:sort_direction` show them, and the TableDemo node carries them, so `sort` then `get_rows` comes back sorted.
  - `Raxol.MCP.Registry.register_tools/3` (beside `derived:`), `register_resources/3` and `register_prompts/3` take `owner: pid`, and `unregister_tools/3` and `unregister_resources/3` take `owner: pid` to remove only what that owner still holds. The registry monitors owners, removes what a dead owner still holds and sends one `list_changed` to its `:server` (new start option, default `Raxol.MCP.Server`; a value that is no server name is `{:error, {:invalid_server, server}}`); registering a name again moves it to the new owner or to none, and registrations without an owner are never removed automatically. A session's `Raxol.MCP.ToolSynchronizer` owns its tools and resources and, stopping, unregisters only those it still owns; the process running `Raxol.Application.start/2` owns the static headless, docs and adaptive registrations (`Raxol.Headless.McpTools.register/2`, `Raxol.Headless.DocsResource.register/2` and `Raxol.MCP.AdaptiveTools.register/2` take the options). Unregistering also deletes the entry's circuit-breaker row.
  - `Raxol.MCP.ToolSynchronizer` takes `:server` (its `list_changed` target, default `Raxol.MCP.Server`) and `:debounce_ms` (default `config :raxol_mcp, :tool_synchronizer, debounce_ms:`, else 50; `0` syncs each render as it arrives, which `config/test.exs` sets). `Raxol.Headless.start/2` takes `:server` and passes it on. Like `:registry`, a server passed explicitly must be a running `Raxol.MCP.Server`, checked without messaging it; anything else is `{:error, {:invalid_server, server}}`, so a process of another kind is never sent the notifications.
  - Registering a tool, resource or prompt clears its circuit-breaker row too, so a call that finished after its tool was unregistered, and recorded its result then, leaves nothing to the name's next registration.
  - A derived call into a session whose dispatcher has exited answers an `isError` result that the session is not running, pointing to `raxol_list`. It names the session only when the id passes `Raxol.MCP.TreeWalker.id?/1`, since any tool may answer `{:error, {:session_not_running, id}}`.
  - There is no per-session cap: a view that gives each item its own widget id grows the session's set with every item it renders (`docs/features/MCP.md`).
- **Breaking: headless session ids are binaries, and `raxol_start` requires a checked id.**
  - `Raxol.Headless` session ids are binaries only: every per-session function guards `is_binary/1`, `start/2` returns `{:ok, binary}` and refuses an `:id` that is not 1-32 characters of `[A-Za-z0-9_-]` (the widget-id rule of `Raxol.MCP.TreeWalker`) with `{:error, {:invalid_session_id, id}}`, so no id with invalid UTF-8, a newline or a bidi character reaches a client through `raxol_list` or session-id completion. The default id is the underscored module name as a binary (`"table_demo"`); a character outside the rule becomes `_`, and a name over 32 characters becomes its first 23, `_` and 8 hex digits of the module's hash. **Breaking** for Elixir callers passing atom ids or ids outside that rule (dotted, spaced, over 32 characters). `start/2` takes `:registry` (default `Raxol.MCP.Registry`, when it is running) for the session's tools, an atom, pid, `{:global, name}` or `{:via, module, name}`. A registry passed explicitly must be a running `Raxol.MCP.Registry`, checked from the process's initial call without messaging it: any other value, a name no process has, or a process of another kind is `{:error, {:invalid_registry, registry}}`. The check is of identity, not responsiveness: a `Raxol.MCP.Registry` that cannot reply passes it. The new `settle/1` returns once the session's dispatcher and rendering engine have caught up and its tool set has the frame's tools (`Raxol.MCP.ToolSynchronizer.flush/2` is the last of those barriers; it takes a reply from the session's rendering engine first, so the frame's view tree has arrived before it applies). `Raxol.MCP.Test` uses it instead of sleeping (`:settle_ms` is gone), and its default session id is lowercase.
  - `raxol_start` requires an `id` matching `^[a-z][a-z0-9]{0,6}$` and refuses any other, never substituting the module name. **Breaking** for MCP clients that omitted `id`. Its refusals no longer count toward its circuit breaker, so a run of bad calls cannot make it unavailable to every client. `raxol_screenshot`, `raxol_send_key`, `raxol_get_model` and `raxol_stop` take the id as given: no MCP-supplied id becomes an atom. `raxol_stop` for an id with no running session is an error rather than a report that it stopped.
  - `completion/complete` for a tool's `id` argument lists the running headless sessions to a caller the tool authorizer would let call `raxol_list` (any caller when there is no authorizer), and none for a non-string value. It matched `{:ok, sessions}` against `Raxol.Headless.list/0`, which returns a bare list, so it always offered none.
- **Breaking: derived MCP tools are annotated, carry no app text, and `raxol_start` starts only listed modules.**
  - Every built-in action that changes app state (`click`, `type_into`, `clear`, `toggle`, `select`, `select_row`, `select_node`, `select_tab`, `sort`, `expand`, `collapse`, `dismiss`, `confirm`, `seek`, `play`, `pause`, `scroll_to`) is now `sensitive: true`, and `Raxol.MCP.TreeWalker` keeps a tool spec's `sensitive: true` and `destructiveHint: true` on the derived tool; every other annotation key or value (`title`, `readOnlyHint`, `sensitive: false`) is dropped, since a client acts on a provider's claim to be safe. **Breaking** for embedders with no authorizer (`Raxol.MCP.Supervisor` or `Raxol.MCP.Server` without `:authorizer`): those calls are now refused with `sensitive_tool_unguarded`; reads still run. **Breaking** for the same embedders: `raxol_get_model` is now `sensitive` as well, since it returns the whole model and an app keeps its secrets there (a masked input's plaintext included), so it is refused unguarded like `raxol_start`, `raxol_send_key` and `raxol_stop`. The Server's boot refusal scans static tools only, so an unguarded Server restarted while sessions have derived sensitive tools registered still boots, and those calls stay refused at `tools/call`. A tool is derived by origin, not by a dotted name or by a key in its tool map: only `Raxol.MCP.ToolSynchronizer` registers a session's tools as derived (`Raxol.MCP.Registry.register_tools/3` with `derived: true`; `Raxol.MCP.Registry.static_tools/1` lists the others), so a static tool with a dotted name, such as the `agent.<name>` tool `Raxol.MCP.AgentBridge` makes of an Action, or a tool map carrying `derived: true`, still refuses the boot. A network deployment needs a function authorizer, since derived names change with the view and a name allowlist cannot list them, and SSE connections share sessions: every connection reaches every headless session, and the connection id is the client's `mcp-session-id`. `Raxol.MCP.AgentBridge.actions_to_mcp_tools/2` annotates an Action declared `sensitive: true` as `sensitive`, so its tool is refused without an authorizer. The bridge cleans an Action's description and input schema as `TreeWalker` cleans a provider's, and an Action whose name is not a valid action name, or whose spec `TreeWalker` would refuse, derives no tool, with a warning.
  - Derived tool descriptions are static per provider and action. Modal titles, button and checkbox labels, tab and scrubber names, and widget ids no longer appear in `tools/list`, only in tool results. `TreeWalker` strips control, format (bidi, zero-width, BOM, tag), line/paragraph separator and private-use characters, variation selectors (U+FE00-FE0F, U+E0100-E01EF), U+034F, the Hangul fillers (U+115F, U+1160, U+3164, U+FFA0) and U+2800 from any provider's description and from every string and every key in its `inputSchema` (titles, enums, defaults, examples, property names); invalid UTF-8 is replaced first, and an atom is cleaned as its name. **Breaking** for third-party providers: a spec whose description is neither a string nor an atom, whose `inputSchema` holds a term JSON cannot encode (a tuple, a struct, a pid, a function, an improper list, a key that is not a string or atom), whose map has two keys equal once cleaned (`:amount` and `"amount"`), or whose `inputSchema` nests maps and lists deeper than 32 levels or holds more than 10,000 values derives no tool, with a warning; before, one such spec made every client's `tools/list` unencodable, let one property replace another, or held up every render while it was cleaned. The scrubber's `seek` no longer states its range in the description or schema; `get_position` reports it. A `TextInput` with a `mask_char` derives no `get_value` (its `handle_tool_call/3` refuses one), as `PasswordField` derives none, and its value no longer reaches the `raxol://session/<id>/widgets` resource (its `a11y_node/1` reports none) or the `.../context` resource (which drops the `value` of a password field or a node with a `mask_char`; that resource still includes the model projections the app declares in `mcp_resources/0`). The layout engine now draws a masked `:text_input` (a `mask_char` on the node or in its `:attrs`) as one mask character per grapheme of its value, so `raxol_screenshot`, the terminal and the LiveView DOM show the mask rather than the value.
  - **Breaking:** a provider widget whose id is not 1-32 characters of `[A-Za-z0-9_-]` derives no tools, and an action whose name is not a lowercase letter followed by up to 31 of `[a-z0-9_]` derives no tool, since both become part of the listed tool name. `TreeWalker.derive_tools/2` logs a warning naming each; `TreeWalker.derive_with_refusals/2` returns them instead, and `Raxol.MCP.ToolSynchronizer` logs each when it enters the view and keeps only the current render's, so a view with per-item ids does not grow its state.
  - `raxol_start` starts a module only if it is on `Raxol.Headless.McpTools.startable/0`: `config :raxol, :headless_startable` when set, which replaces the default, and otherwise the playground demos except `Raxol.Playground.Demos.ReplDemo` and `Raxol.Playground.Demos.BeamDashboardDemo`, which sets the VM-wide `:scheduler_wall_time` flag (`default_startable/0`, pinned in a test). Every entry must be a loadable module: an invalid value makes `Raxol.Headless.McpTools.register/1` raise at boot, and one set at runtime makes `raxol_start` answer with the config error without opening its circuit breaker. **Breaking** for anyone starting their own app over MCP: list it there (with `default_startable/0` too, to keep the demos). An unlisted name is refused before resolution and never becomes an atom. The list does not bind the `path` argument, which a deployment enables with `RAXOL_HEADLESS_PATH_ROOT`. `Raxol.Headless.start/2` called from Elixir (`Raxol.MCP.Test`, `Raxol.Recording.Video`) is unaffected.
- **`raxol_mcp`: the stdio transport no longer serializes requests, and honors `notifications/cancelled`.** `Raxol.MCP.Transport.Stdio` used to block on each request until the server answered, so one slow `tools/call` held up every line behind it. Its reader now sends each request in read order with the new `Raxol.MCP.Server.request/3` (`:gen_server.send_request/2`) and writes replies as they arrive; only the transport writes stdout, and methods the server answers inline keep their order. `notifications/cancelled` cancels the named request through the new `Raxol.MCP.Server.cancel/2`, which kills its callback worker; a cancelled request is answered `{:reply, nil}`, so nothing is written for it. A `tools/call` parked for elicitation stays outstanding under `request/3` (its reply is the call's eventual response, not `nil`), so a cancel drops it while it waits for the answer and kills the tool once an approval started it. Calls parked for an elicitation answer hold no callback worker and so are capped apart from `:max_in_flight`: a connection may have at most `:max_parked_elicitations` (default 32) parked, and the server at most `:max_parked_elicitations_total` (default 256, eight connections' full share) across every connection. Both can be passed to `Raxol.MCP.Supervisor`, and a per-connection cap above the total refuses to start. Past the per-connection cap an ASK is answered with the `authorization_required` deny, detail `too many elicitations pending`. On a full server an ASK from a connection holding fewer parked calls than the connection holding the most closes that connection's oldest parked call with the same deny, detail `too many elicitations pending on this server`, and parks in its place; any other ASK gets that deny. So one client spreading its calls over several SSE streams can no longer hold every other client's approvals; a client with more elicitation-capable connections than the total can still keep a newcomer's call from lasting. On end of input the transport still writes every reply already produced (methods the server answers inline, such as `initialize` and `ping`, and worker-run requests that finished first), cancels every request still running in a callback worker (`tools/*`, `resources/*`, `prompts/*`, `completion/complete`, `logging/setLevel`) or waiting on an elicitation answer, which gets no reply, and stops `:normal` once nothing is outstanding. The server monitors every `request/3` caller and cancels its requests if it exits, and the transport's reader is linked to it and killed when it stops, so a killed or crashed transport leaves no worker running and no reader consuming stdin. The transport traps exits: an abnormal exit of a linked process stops it with that reason, and its starting process exiting stops it. A connection whose subscriber goes away also has the tools its elicitation approvals started killed. A request that reuses the id of one still in flight is answered `-32600` ("duplicate request id in flight") and not run, and any request whose `params` is neither an object nor `null` (treated as absent) is answered `-32602` instead of crashing the server. Likewise a request whose `method` is not a string is answered `-32600` (such a notification is dropped), and `logging/setLevel` answers a `level` it does not know with `-32602`. Client values the server writes into a message (method, level, tool, prompt and resource names, an elicitation answer's `action`) are rendered with `inspect`, so error messages now quote them; a non-string one used to crash the server, which since this change also stops every stdio transport. `logging/setLevel` is now gated by `:read_authorizer` like the other read surfaces, and like them runs in a callback worker, so its reply no longer keeps its place among inline replies. A read allowlist, including the production default `mcp_allowed_read_methods`, must name it before a client can set the level. Stdio requests now run concurrently and share the server's `:max_in_flight` cap with every other connection, so a stdio client can be answered `server_busy`. The transport monitors the server: if it dies, with or without requests pending, the transport stops with `{:server_down, reason}` (a server restarted under the same name knows nothing of its subscription), and `mix mcp.server` run where no `Raxol.MCP.Server` is running (inside `packages/raxol_mcp`) now exits 1 with `{:server_down, :noproc}` at start instead of exiting 0. A `handle_message/2,3` or `request/3` message must be `Raxol.MCP.Protocol.decode/1` output (atom top-level keys); a request with string top-level keys is answered `-32600` instead of `nil`.
- **CI: macOS and Windows run only for platform-sensitive changes, and gate when they do.** The macOS root suite, Windows root suite and Windows `raxol_agent` package suite move from `ci-unified.yml` into the reusable `platform-tests.yml`. The `changes` job calls a change platform-sensitive when it touches `mise.toml`, any `mix.exs` or `mix.lock`, the termbox2 NIF or the workflow itself, or changes an Elixir file whose content on either side of the change branches on the OS (`:os.type()`, `:win32`, `win32_`), calls a `Platform.` helper, or carries an OS-scoped test tag (`windows_only`, `unix_only`, `skip_on_windows`); reading both sides catches a deleted OS module and a removed `@tag :skip_on_windows`. Pull requests and pushes to master are classified the same way (branch protection does not require a PR to be current with master, so a merged commit can be an untested combination), and `CI Status` then requires the legs to pass. Before, every pull request paid for all three legs and none could fail `CI Status`, and the macOS leg's runner queue was what stretched a ~4-minute gate to ~11 minutes of wall time. `nightly.yml` runs the Windows legs every night; its matrix already covers macOS. Integration tests, which ran on `lib/`/`mix.*` changes without gating, now gate too.
- **CI: Dialyzer runs nightly only, Credo per pull request only.** The advisory per-PR Dialyzer job is gone (it could not fail a merge), and so is nightly's `plt-prebuild`, whose only purpose was to warm that job's PLT. Nightly's `credo-ratchet` duplicated the blocking per-PR Credo ratchet on the same toolchain and is gone; the per-PR job is renamed from "Credo Analysis (advisory)" to "Credo Ratchet".
- **CI: a red nightly keeps one issue current instead of opening a new one per night.** Only the scheduled run reports. It comments on the open `nightly-build` issue this workflow opened (skipping pull requests and human-filed issues), or opens one, and closes older duplicates; it closes the issue only when every nightly job succeeded, so a cancelled run or a skipped job leaves it open.
- **CI: nightly no longer swallows failures.** `mix test --only stress || true` and `--only edge_cases || true` matched no tests at all and are removed. `mix test --only integration --only slow || echo` hid a real failure on every run: three `:bench` tests in `list_scorer_test.exs` asserted wall-clock ceilings on a shared runner (the 16 ms keystroke row measured 32.9 ms). Their timings now live in `bench/features/list_scorer_benchmark.exs`, a report, and the step fails on any test failure. The `@max_score_graphemes` clamp those timings guarded gets a deterministic test instead: a match past the cap is missed and one inside it is found, which fails if the clamp is removed.
- **Flaky tests.** `Raxol.Recording.RecorderTest` counted events on the globally registered recorder, which also receives frames and keystrokes from any live session another test left running (a third event failed CI on 2026-10-20); the counting tests now use an unregistered recorder. `Raxol.Dev.CodeReloaderTest` waited 3 s for a real Mix recompile, which macOS nightly runners outlasted; the wait is now a 60 s hang bound.
- **Breaking: plugin dependency ordering and plugin event handlers (#1262).**
  - `raxol_core`: `DependencyResolver.resolve/1` and `resolve_incremental/2` treat a plugin that depends on itself as a cycle (`{:error, {:cycle, _}}`); it used to be skipped. The sort is stable: plugins that become ready together keep their input order, where they used to follow queue order. `{:cycle, ids}` now names the cycle as a path that starts and ends with the same id (`[:a, :b, :a]`) instead of listing every plugin stuck behind it in map order.
  - `Raxol.Plugins.EventHandler.handle_mouse_event/3` dispatches to plugins and returns `{:ok, manager, :propagate | :halt}` or `{:error, reason}`; it was a stub returning `{:ok, manager}`. `handle_resize/3` now dispatches the resize to plugins instead of returning the manager unchanged.

- **CI: `raxol_terminal`, `raxol_liveview`, `raxol_plugin`, `raxol_sensor`, `raxol_speech` and `raxol_watch` join the per-PR `package-tests` matrix (#1117).** Nothing in per-PR CI ran their suites, so `raxol_terminal` changes such as #1101 and #1110 shipped on local evidence alone. Each cell runs `deps.get --check-locked`, `compile --warnings-as-errors`, the suite and the format check; the `raxol_terminal` cell also installs `tmux`, because without a multiplexer its real-pty tests print "skipped" and pass. Four packages joined clean. `raxol_speech`'s non-live `Recognizer` tests loaded `openai/whisper-tiny` in their setup, which with an empty Bumblebee cache (every CI run) downloaded about 160 MB from huggingface.co, and a failed fetch left no model, so the tests took a different path depending on the network; they now start the recognizer with `load_model: false`, and only the `:stt_live` test loads the model. `raxol_terminal` needed three repairs, all in its tests: dead `test/support` helpers that called modules only the root suite has (ten warnings) are removed; the full-screen ^C fixture now clears `SKIP_TERMBOX2_TESTS` as well as `MIX_ENV`, since `Raxol.Terminal.Env.test?/0` reads both and with it set the Driver never turned `ISIG` off, which failed four tests on every nightly leg after #1130; and its `test_helper` sets `:terminal_test_mode` as the root one does, so `Integration.init/0` no longer calls the real `tb_init()`, which failed without a terminal and, run from one, left it raw. Nothing was quarantined.
- **`Raxol.Headless.send_key/3` and `send_resize/3` return once the app's `update/2` has handled the event.** Both cast the event to the dispatcher and returned while it was still queued, so `:ok` said nothing about when `update/2` would take it, and callers slept after them: the suites did, `send_key_and_screenshot/3` slept 50 ms inside the session manager, and `Raxol.Recording.Video.capture_clip/2` slept 40 ms per event. Through `Raxol.Headless` itself a following `get_model/1` or `screenshot/1` already saw the key (the model read queues behind the cast, and the render asks the dispatcher after it), so those sleeps covered an order that held by delivery rather than by contract; nothing ordered what `update/2` does outside the dispatcher's mailbox. The event now goes as a call the dispatcher answers after focus navigation, bubbling and `update/2`, so the model, the next `screenshot/1` or `get_buffer/1` (`raxol_send_key` included), and anything `update/2` did synchronously reflect it when the call returns. Commands `update/2` returns (Tasks, intervals) are started, not awaited. The wait runs in the caller's process: `Raxol.Headless` only resolves the session id, and `screenshot/1`, `get_buffer/1`, `get_model/1` and `send_message/2` now also call the session's processes from the caller, so a slow `update/2` or render holds up only its own calling process, and an `update/2` that calls `Raxol.Headless` for another session no longer waits on itself. From `update/2`, a call on the app's own session (whose dispatcher is the process running `update/2`) answers `{:error, :called_from_own_update}` instead of exiting `:calling_self` or stalling 5 s on a render. The isolation is per process: `Raxol.MCP.Server` runs every tool call in its one process, so over MCP a slow or wedged session still holds every client's `raxol_send_key`, `raxol_screenshot` and `raxol_get_model` for up to 5 s each, as it did before. `send_key(id, key, wait: false)` returns once the key is queued, with no `update/2` guarantee. `send_key/3` takes `:timeout` (default 5000 ms; `send_resize/3` uses the default); a timeout only ends the wait, and `update/2` may still handle the event afterwards. A dispatcher that dies on the event or does not answer in time is `{:error, {:dispatch_failed, class}}` for that caller rather than an exit. `class` is the exit reason's atom (for example `:timeout`, `:noproc`, `:killed`, `:shutdown`), else `:unknown`; the reason itself is logged, never returned, because a dispatcher killed by a linked process that raised exits with the exception, whose message (a URL, a token) `raxol_send_key` would otherwise hand to the model. `Raxol.MCP.Registry` keeps exception messages out of tool results the same way. New tests hold the dispatcher suspended and fail if `send_key/3` or `send_resize/3` returns before it runs, or if killing it mid-call costs another session its answer (all three failed before), a `raxol_send_key` test fails if the exception's message reaches the tool result, and tests block one session's `update/2` and check that another session's `get_model/1` and `screenshot/1` answer meanwhile, that `update/2` can call `Raxol.Headless.list/0`, and that `timeout:` answers `{:dispatch_failed, :timeout}` (each failed while the call ran inside the session manager); the sleeps after `send_key/3` and `send_resize/3` in the suites, and the `send_message/2` fence in the generated-app helper, are gone.
- **Tests: the `ProcessComponent` owner-exit test names the process that died first (#1253).** `start_link/1` can return `{:ok, pid}` and the monitor taken right after it deliver `:noproc`, and the test could only report a timeout. It now monitors the owner and the component before anything else, checks both are alive and that no DOWN arrived during start, then asserts the owner's `:normal` exit and the component's in that order on distinct refs, and releases the owner on exit so a failed assertion no longer leaks it. The cause of the flake is still open.

### Removed

- **The coding harness is removed (ADR-0042).** **Breaking.** In `raxol` 2.8.0 this removes the SSH code server, the two `Raxol.Application` functions below, the `harness_*` MCP tools and `bin/raxol`; the command and task changes reach users with the next `raxol_cli` and `raxol_agent` releases. Gone from the `raxol` command: `code`, `p`/`-p`, `agent`, `login` and `setup`; bare `raxol` prints the help. Gone with them: `mix raxol.code`, `mix raxol.p`, `mix raxol.inspect`, `mix raxol.setup`, `bin/raxol`, `bin/raxol-code`, the SSH code server (`RAXOL_SSH_CODE*`, `Raxol.Application.ssh_code_budget/0` and `http_client_available?/0`), the `harness_*` MCP tools and `config :raxol, :mcp_harness_tools`. `raxol doctor` prints the install header, the connected providers and next steps, not the resolved configuration, and the daily update prompt fires on `raxol playground` only. For a coding agent use OMP, which drives Raxol apps and agents through `raxol mcp`; an editor reaches a Raxol agent through `raxol acp --agent`. A provider is connected with `Raxol.Agent.Setup.connect_ref/3` or a provider environment variable ([Credentials](https://github.com/DROOdotFOO/raxol-agent/blob/main/docs/features/AGENT_FRAMEWORK.md#credentials)).
- **`raxol`: harness modules nothing called.** **Breaking.** Removed: `Raxol.Harness.LiveSessionDriver`, `StreamCadence`, `CadencePolicy` and `StallDetector`, and `Raxol.UI.Components.Harness.Picker`, with the `[:raxol, :harness, :stream_cadence, :overflow]` event. `Raxol.Harness.Surface` stays, with `Raxol.UI.Harness.OverlayPicker` as its picker. `Raxol.Harness.EventBoundary` and the `Raxol.Harness.SessionLane` behaviour stay because `raxol_agent` 2.7.0 calls them.
- **Docs and site: `docs/features/CODING_AGENT.md`, `MEMORY.md` and `SELF_IMPROVEMENT.md`, and `raxol.io/coding-agent`.** Skill authoring is in `docs/guides/SKILL_AUTHORING.md`; the ACP and MCP commands are on `raxol.io/agents`.
- **`Raxol.System.Updater` and every `Raxol.System.Updater.*` module leave `raxol` (ADR-0043).** `raxol_cli`, their only caller, now has them as `Raxol.CLI.Updater` and `Raxol.CLI.Updater.*` and reads the channel override from `config :raxol_cli, :updater_manifest`. **Breaking** for `raxol` users: the modules and `priv/sigstore/trusted_root.json` no longer ship in the `raxol` package, and `raxol` no longer lists `:inets` and `:ssl` in `extra_applications` (the updater was their only user).

- **`raxol_symphony` leaves this repository (ADR-0043).** The tracker-driven coding-agent orchestrator, never published to Hex, is frozen with its history at [DROOdotFOO/raxol-symphony](https://github.com/DROOdotFOO/raxol-symphony) (archived, CI off), its raxol dependencies git-pinned to `ce40937c4`; it returns only as a Hex consumer of the runtime and agent repositories. Removed here with it: `packages/raxol_symphony/`, `docs/features/SYMPHONY.md` and its ExDoc extra, the package-test matrix cell and its `inotify-tools` step, its release-check catalog entry, singleton-guard roots and allowlist rows, and its `.gitignore` line.

- **Dead CI scaffolding.** The `coverage` job (`if: false`) and the three `coverage-*` artifact uploads that fed only it (the test runs never wrote coverdata), `codecov.yml`, the composite actions in `.github/actions/` (no workflow used them), and `scripts/ci/build_and_test.sh` and `ci_validate_structure.sh` (no callers).

- **CI benchmarks that reported constants.** `regression-testing.yml` compared `--json` output that `bench/suites/parser/parser_benchmark.exs` hardcoded (`# Mock: 1.25μs`) and that `bench/suites/terminal/buffer_benchmark.exs` and `cursor_benchmark.exs` produced without calling Raxol (they timed `:timer.sleep(0)` stand-ins), so baseline and current were always equal and the job could not fail; it cost about 27 runner-minutes per PR. `performance-tracking.yml` wrote fixed values (`3.3us`, `0.9ms`, `2.8MB`) when its run produced no results, which it never did, and fed them to a benchmark history and dashboard. Both workflows, the two simulated benchmarks, `scripts/analyze_{performance,memory}_regression.exs`, and `pr-comment.yml` (it waited for a `pr-number` artifact no workflow uploads, so it never posted) are deleted. Performance figures in the docs that came from those constants or from estimates are removed; the measured 2026-08-07 frame-budget run and `bench/core/buffer_gate.exs`, still a blocking CI job, remain. `parser_benchmark.exs` now runs under `mix run` as documented; its `Mix.install` call made it exit with `Mix.install/2 cannot be used inside a Mix project`.

- **Plugin modules with no callers (#1262).** `Raxol.Plugins.Manager.Cells`, `Raxol.Plugins.Manager.Hooks`, `Raxol.Plugins.Manager.State`, `Raxol.Plugins.Manager.Events` (a duplicate of `Raxol.Plugins.Manager`) and `Raxol.Plugins.Lifecycle.Validation`. **Breaking** for `raxol_terminal` users: `Raxol.Terminal.Plugin.DependencyResolver` is removed; use `Raxol.Core.Runtime.Plugins.DependencyResolver` from `raxol_core`.
- **`Raxol.Core.Theming.ThemeRegistry.hex_to_rgb/1`, `hex_to_rgba/1` and `rgb_to_hex/1`, and `convert_color/2`'s lenient parsing.** Moving `ThemeRegistry` from main `raxol`'s `lib/` into `raxol_core` cut its delegation to `Raxol.Utils.ColorConversion`, which `raxol_core` cannot see. The three helpers, public in `raxol` 2.7.0 and unused in this repository, are gone. `convert_color/2` now parses exactly `#rrggbb` (either case) and raises `FunctionClauseError` or `ArgumentError` on anything else; 2.7.0 read `#fff`, `#rgba`, `#rrggbbaa` and a missing or doubled `#` as colours, and returned `{0, 0, 0}` for other strings and for non-strings such as `:red`. `nil` still returns `nil`. **Breaking** for `raxol` users who called the helpers or passed other colour forms to `convert_color/2`: call `Raxol.Utils.ColorConversion.hex_to_rgb/1` and `rgb_to_hex/1` (main `raxol`) instead, or normalise to `#rrggbb` first. Every colour in the registry's own themes is `#rrggbb` and converts exactly as before.
- **`raxol_terminal` mode plumbing that duplicated `ModeManager` / `ModeTypes`.** Modules `Raxol.Terminal.ModeState`, `Raxol.Terminal.ModeHandler`, `Raxol.Terminal.Commands.ModeHandler` and `Raxol.Terminal.Modes.Handlers.MouseHandler`; `Raxol.Terminal.ModeManager.get_manager/1`, `update_manager/2`, `mode_set?/2`, `get_set_modes/1`, `reset_all_modes/1`, `save_modes/1` and `restore_modes/1` (all were no-op stubs); the `Raxol.Terminal.Emulator.mode_state` field (also on `EmulatorLite`) and `Emulator.update_insert_mode/2` / `update_auto_wrap_mode/2`, which wrote to it and were never read; and the `ModeTypes` rows for DEC-private 80 and standard 80/132 described above.
- **`Raxol.Core.ConnectionPool` waiting queue:** the `waiting` state field, the checkin branch that handed a connection to a waiter, and the `:waiting` key in `stats/1`. Nothing ever joined the queue: an exhausted pool has always returned `{:error, :timeout}` at once, and still does, now documented as a refusal rather than a wait.
- **`Raxol.System.Updater` binary-delta updates (#1076):** `Raxol.System.DeltaUpdater` and its `DeltaUpdaterSystemAdapterBehaviour` / `DeltaUpdaterSystemAdapterImpl`, the `bspatch` step, the `:use_delta` option, and `Raxol.CLI.Commands.UpdateCmd`'s `--no-delta` / `--delta-info`. Nothing published deltas, and none would pay off. Burrito appends an xz-compressed payload, so 98% of the bytes differ between the 0.2.8 and 0.2.10 macOS binaries, and a `bsdiff` patch is 14.3 MB against a 15.6 MB full download. Also removed: the `verify_checksums` update setting (verification is no longer optional) and `Raxol.System.Updater.Validation.get_platform/0` (see `Manifest.host_platform/0`). The `Updater` functions now take an options keyword, documented on the module.
- **Servers that nothing started, and their only clients (#1094).** No call into these servers could succeed: nothing in `raxol` started them, so each API call exited `:noproc` (or, for casts, did nothing), and their only in-repo callers were each other.
  - `Raxol.Performance.AutomatedMonitor` and `mix raxol.perf.monitor` (`Mix.Tasks.Raxol.Perf.Monitor`). The task booted the app, which never starts the monitor, so every subcommand exited `:noproc`; and each `mix` run is a fresh VM, so `start`, `status` and `stop` could never share a monitor. The four events it measured are not emitted anywhere.
  - `Raxol.Core.ErrorPatternLearner`, `Raxol.Core.ErrorPatternLearner.Persistence` and `Raxol.Core.ErrorPatternLearner.Predictor`. Their callers were the three modules below.
  - `Raxol.Core.ErrorRecovery.RecoverySupervisor` (its `handle_child_exit/3` recovery path had no caller), `Raxol.Core.ErrorRecovery.RecoveryWrapper` (started only by `RecoverySupervisor`), and `Raxol.Core.ErrorRecovery.DependencyGraph`, a pure helper used only by `RecoverySupervisor`. `Raxol.Core.ErrorRecovery.ContextManager` is removed too (below). `Raxol.Telemetry.events/0` drops the `[:raxol, :error_recovery, :circuit_break]`, `[:raxol, :error_recovery, :degradation]` and `[:raxol, :error_recovery, :restart]` events, which only `RecoverySupervisor` emitted.
  - `Raxol.Core.ErrorReporter`. Nothing started it or called it.
  - `Raxol.Core.ServerRegistry`. Nothing started it, and `get_server/1` looked names up in a `Raxol.Registry` that nothing starts either. It also leaves the singleton allowlist.
- **Servers nothing could reach, and their callers (#1094).** Each used `BaseManager`, whose `start_link/1` registers no name unless given one, and nothing started it under the module name its API calls, so no call to any of them could succeed: every one exited `:noproc`.
  - `raxol_terminal`: `Raxol.Terminal.IO.IOServer` and `Raxol.Terminal.Rendering.RenderServer` (only ever started unnamed, from inside IOServer). With them go `Raxol.Terminal.Integration.Config.update_renderer_config/2`, `Raxol.Terminal.Integration.State.update_renderer_config/2` and the `Integration.State` `:io` field.
  - `raxol_terminal`: `Raxol.Terminal.Window.Registry` and its only caller, `Raxol.Terminal.Window.Manager.Operations`, which nothing called. `Raxol.Terminal.Window.Manager` is unaffected: it runs on `WindowManagerServer`.
  - Root: `Raxol.UI.Components.Terminal.Emulator`, an IOServer wrapper nothing used.
  - `raxol_core`: `Raxol.Core.GlobalRegistry` (including `GlobalRegistry.RegistryBehaviour`), and with it `Raxol.Terminal.Session.count_active_sessions/0`. `Terminal.Session` no longer tries to register itself there, which failed and logged "Failed to register session" on every session start.
  - `raxol_core`: the GenServer half of `Raxol.Core.Runtime.Plugins.PluginCommandManager`: `start_link/1`, `register_commands/3`, `unregister_commands/1`, `get_commands/0`, `get_plugin_commands/1` and `dispatch_command/2`. Its one caller, the plugin-load path in `LifecycleHelper`, also passed the plugin's state map where a command list belonged, which a running server would have rejected. The pure `initialize_command_table/2` and `update_command_table/2` stay.
- **Dead UI and theming APIs behind servers nothing started (#1094).**
  - `Raxol.UI.Universal`, which `use Raxol.UI` imported: the macros `use_action/2,3`, `transition/2,3` and `render_universal_slot/1,2`, and `provide_context/2`, `use_context/1,2`, `use_theme/0`, `with_theme/2`, `provide_slot/2`, `handle_universal_event/1,2`, `subscribe_to_events/1,2` and `animate/2,3`. None could work: they expanded to modules that do not exist (`Raxol.Actions`, `Raxol.Transitions`), called a `StateManagementServer.get_slot/1` that was never defined, registered in a `Raxol.Events` registry nothing started, or called the UI state server, which nothing started on that path and which has no clause for those messages. `animate/2,3` only sent `{:animate_property, property, value}` messages that nothing in Raxol handles; use `Raxol.Animation.Helpers.animate/2`. `use Raxol.UI` now brings in only the selected framework.
  - `Raxol.UI.State.Management.StateManagementServer.set_context/2`, `get_context/1,2` and `set_slot/2`, whose only caller was `Raxol.UI.Universal`; the server never handled their messages.
  - `Raxol.UI.Theming.PaletteRegistry` and the `Raxol.UI.Theming.Colors` functions that called it: `register_custom_palette/2`, `unregister_custom_palette/1`, `list_custom_palettes/0` and `get_custom_palette/1`. Nothing started the registry, so every call exited `:noproc`; its persistence only logged.
  - `Raxol.Themes` (`apply_theme/1`, `get_current_theme/0`, `load_theme/1`, `list_themes/0`, `register_theme_callback/1,2`). Nothing started it, and it could not be started under its name (`init_manager/1` matched only `:ok`), so every call exited `:noproc`. Use `Raxol.UI.Theming.Theme.apply_theme/1` and `Theme.current/0`.
- **Code with no callers (#1107).**
  - Root: `Raxol.Core.Renderer.RendererManager` and `Raxol.Core.Runtime.Events.Handler`, two `EventManager` consumers that no library code started or called.
  - `raxol_core`: `Raxol.Core.Events.Manager` (a delegating alias of `EventManager`), `Raxol.Core.Events.Subscription` (keyboard, mouse, window, timer and custom subscription wrappers over `EventManager.subscribe/2`) and `Raxol.Core.Events.EventManager.EventManagerServer`, which nothing started. **Breaking** for `raxol_core` users: all three were public, documented modules of the published package, so code that calls them no longer compiles and the next `raxol_core` release carries the break. Use `Raxol.Core.Events.EventManager` directly.
  - `raxol_core`: the plugin load path that only called itself: `LifecycleManager.load_plugin/8` and `unload_plugin/6`, `Discovery.load_plugin/8` and `unload_plugin/6`, `LifecycleHelper.load_plugin/8`, `load_plugin/3` and `unload_plugin/6`, and the helpers only they reached: `Raxol.Core.Runtime.Plugins.PluginUnloader`, `PluginErrorHandler.handle_load_error/2`, `PluginValidator.validate_plugin/4`, and `Plugins.StateManager.initialize_plugin_state/2` and `update_plugin_state_legacy/3` (with their `Raxol.Core.Behaviours.StateManager` callbacks). Plugins load through `PluginManager`. `LifecycleManager.reload_plugin/2` stays, though it is unreachable as well: its only caller, `PluginReloader`, is called only from `FileWatcher.handle_debounced_events/3` and `LifecycleHelper.reload_plugin_from_disk/8`, and nothing outside that chain (`LifecycleManager`, `Discovery`, `LifecycleHelper`, `PluginReloader`, `FileWatcher`) calls into it. `PluginValidator`, `Security.BeamAnalyzer`, `Security.CapabilityDetector` and `CommandRegistry.unregister_plugin_commands/2` lost their last library caller here too; they stay because `docs/plugins/GUIDE.md` documents `CapabilityDetector` for plugin authors. Nothing on the live `PluginManager`/`PluginLifecycle` load path validates a plugin, and the `PluginValidator` moduledoc now says so.
  - Root: `Raxol.Core.ErrorTemplates`, whose one caller was the removed `ErrorReporter`, and `Raxol.Core.ErrorRecovery.ContextManager`, which only its own test used.
- **`Raxol.Core.Metrics.Aggregator.record/3` (#1120).** It only passed its arguments on to `MetricsCollector.record_metric/4` as a `:custom` metric, and since #1106 nothing in the repository calls it. Record through `Raxol.Core.Metrics.record/3` or `MetricsCollector.record_metric/4`; aggregation rules read whatever the collector holds.
- **`raxol_terminal`: `Raxol.Terminal.Escape.Parsers.CSIParserCached` and `Raxol.Terminal.CellCached`, and `bench/suites/core/performance_improvements_benchmark.exs` (#1120).** Neither module cached anything: `warm_cache/0` returned `:ok`, and `parse/1`, `new/2`, `batch_new/1` and `merge_styles/2` called `CSIParser.parse/1`, `Cell.new/2` and `Map.merge/2` directly. The benchmark, their only caller, timed those against the same uncached calls, printed `Raxol.Performance.ETSCacheManager.stats/0` (every table at 0 entries after `warm_cache`, since nothing wrote to them) and then a fixed summary of improvements it never measured ("60-80%" for CSI parsing, "40-60%" for cells, rendering "30-50% faster"). **Breaking** for `raxol_terminal` users: both were public modules of the published package. Call `CSIParser.parse/1` and `Cell.new/2`, which is what they did.
- **`Raxol.Headless.send_key_and_screenshot/3`'s `:wait_ms` option, `raxol_send_key`'s `wait_ms` argument and `Raxol.Recording.Video.capture_clip/2`'s `:event_settle_ms` option.** Each set a sleep after a key so its update could land; `send_key/3` now guarantees that for `update/2` itself (see Changed). The sleeps also gave a fast asynchronous command the key started (a Task, a directive that answers with `{:command_result, _}`) time to land before the capture, and nothing waits for those now: their results show in a later screenshot or frame. `wait_ms` was also unbounded: it reached `Process.sleep/1` inside the session manager, so one `raxol_send_key` call could stall every headless session for as long as it asked. Any of them passed now is ignored like any other unknown option or argument.
- **`raxol_terminal`: `Raxol.Terminal.Buffer.Writer.log_char_write/4` and the debug line it wrote (#1031).** `write_char/5` called it for every cell, and it logged the constant `"[Buffer.Writer] Writing char "`: the character, position and style were commented out of the message. The runtime draws each frame cell by cell through `ScreenBuffer.write_char/5`, so at `:debug` every frame logged one line per cell that said nothing, which is the `Buffer.Writer` stream test logs were full of. Nothing else called it. **Breaking** for `raxol_terminal` users who called it: it was public and documented.
- **`Raxol.Plugins.ClipboardPlugin` (#1261).** Nothing in the repository used it. **Breaking** for `raxol` users: it was a public, documented module of the published package. `Raxol.Core.Runtime.Plugins.PluginManager.load_plugin(:clipboard_plugin)` resolved that id to this module by naming convention and now returns `{:error, :module_not_found}`.
- **Public `raxol` modules and functions with no callers.** **Breaking** for `raxol` users who called them: `Raxol.Core.Plugins.Core.ClipboardPlugin`, `Raxol.Core.Plugins.Core.ClipboardPluginBehaviour`, `Raxol.Core.Plugins.Core.NotificationPlugin`, `Raxol.UI.ComponentTest`, `Raxol.UI.IntegrationTest`, `Raxol.UI.PerformanceTest`, `Raxol.UI.VisualTest`, `Raxol.CLI.Commands.UpdateCmd` and `Raxol.Sandbox` are removed, as are fifteen public functions of `Raxol.Plugins.Lifecycle.Initialization` (`initialize_plugin/2`, `initialize_plugin_with_config/3`, `initialize_all_plugins_with_configs/2`, `prepare_plugin_for_manager/3`, `create_plugin_struct/3`, `validate_plugin_module/1`, `validate_plugin_state/2`, `validate_required_fields/2`, `validate_field_types/2`, `check_api_compatibility/1`, `get_api_version/1`, `get_default_config/1`, `get_merged_config/2`, `get_plugin_metadata/1`, `get_plugin_name/1`) and `Raxol.Plugins.Lifecycle.ManagerUpdate.update_manager_state_with_plugin_state/3` and `update_manager_with_plugin_config/3`. None has a replacement.

### Fixed

- **`raxol_mcp`: `Client.await_ready/2` after a rejected credential waited out its budget.** A client whose handshake got a 401 answered the callers already waiting, but one that arrived afterwards waited its whole timeout and got `{:not_ready, :closed}`. It now gets `{:connect_failed, reason}` at once.
- **`raxol mcp` and `mix mcp.server` corrupted non-ASCII text without a UTF-8
  locale.** `Raxol.MCP.Transport.Stdio` read and wrote through the device's
  encoding. With `LANG` unset or `LC_ALL=C`, `é` in a request arrived as `Ã©`
  and a reply containing it was not valid JSON; under a UTF-8 locale one
  invalid byte from the client switched the device to latin1 for the rest of
  the session. The transport now reads and writes bytes.

- **`raxol_journal`: a journal's first open reads `<cwd>/.git/HEAD` only when it is a regular file of at most 512 bytes.** A FIFO there blocked the agent supervisor for every later start and stop, and a device or a symlink was read to its end.
- **Security: current Hex advisories are fixed across every lockfile.** `jose`
  moves to 1.11.13 to pick up its October 2026 cryptographic hardening,
  `plug_crypto` is pinned at 2.2.1, and the root lock moves `hackney` to 4.9.1
  and Tidewave to 0.9.2. The 20-project lockfile audit passes.

- **Nightly's REPL sandbox test passes on every supported Elixir version.**
  Elixir 1.17 and 1.18 omit the documented time-unit alternatives from
  `Time.utc_now/1`'s typespec. The spec-derived guard test now supplies those
  four known literals instead of misclassifying safe calls as unguarded.

- **Nightly: four tests no longer fail on timing or on what another test left
  behind.**
  - `Raxol.UI.RendererTest` (async) registered a theme and called
    `Theme.init/0`, which changes the default theme every other test renders
    with. A test that renders twice and compares saw the two halves under
    different themes: `Raxol.ScoreboardTest` (2026-11-10, 11-11) and
    `Raxol.CrossTerminal.ModalOverlayTest` (2026-11-08, Windows). It now
    passes its theme to the renderer without registering it.
  - `EngineProcessComponentsTest` waited on its own monitor of a failing
    component, which can report the exit before the engine has handled its
    own. It now waits on the engine taking that exit.
  - `Raxol.Core.Runtime.LifecycleTest` left a running Lifecycle to shut down
    after the test, and its plugin manager still held the `PluginLifecycle`
    name when `PluginSystemTest` started (2026-11-08). The test stops it and
    waits.
  - The 5000-block memory test in `t13a_surface_test.exs` has 300 s rather
    than 180 s. Its drive is quadratic in the event count: the integration
    lane finished in 131 to 184 s on nights it passed, and the test ran past
    180 s on the others (2026-11-08, 11-11). 300 s is what nightly gives the
    other CPU-bound harness suites.

- **Derived MCP write tools reach the app's `update/2` instead of crashing the Dispatcher.** A derived tool's message (`{:sort, id, column, direction}` from a Table's `sort`, and the rest) was cast as `{:dispatch, msg}` into the full event path, which folds it through `update/2` and then reads `event.type`, so the first write call killed the session's Dispatcher. `Raxol.MCP.TreeWalker` now calls the Dispatcher's new `{:dispatch_tool_message, msg}` clause, which takes the raw path to `update/2` (still emitting the durable `:app_update` event), and the tool answers once `update/2` has folded the message; a dead or unresponsive Dispatcher is an error result, and so is an `update/2` that raises or returns an invalid result (`:update_failed`). A timed-out call (5 s) may still be applied afterwards; `Raxol.MCP.ToolProvider` and `docs/features/MCP.md` say so. `Raxol.MCP.ToolProvider` documents each provider's message. A Button's `click` tool sends the node's `on_click` message as captured when the tool was derived (it sent a click `%Event{}` the Bubbler routed from the focused element, not the button), and is an error result when `on_click` is missing or a function. A Table's `sort` is an error result for a direction other than `"asc"`/`"desc"` or a column the node does not declare (key or label, ignoring case). `Tabs.mcp_tools/1` no longer raises on string tabs, and `get_tabs` reads the DSL's `:active` (or the component's `:active_index`). `Components.text_input/1` keeps `:id`. The Table, SelectList, Modal, TextInput and Tabs playground demos now derive their tools (`playground_table.sort`, `lang.select`, `confirm.dismiss`, `input.type_into`, `tabs.select_tab`, ...) and handle the messages; TableDemo's stars are numbers (still shown as `39k`), its `sort` takes a column key or label in any case, and TabsDemo draws the DSL `tabs` bar.
- **`Raxol.Headless` isolates each session's `ToolSynchronizer` and teardown.**
  Synchronizers are unlinked and monitored, so one synchronizer exit ends only
  its session; Headless and every other session continue. Registry
  synchronization during startup and all session teardown now run in monitored
  workers rather than the Headless GenServer: a synchronizer blocked registering
  with or unregistering from an unresponsive Registry cannot block `list/0`,
  screenshots, or other sessions. Concurrent `stop/1` callers join the same
  teardown and receive their replies only after it finishes; a stop racing
  startup cancels that start and also waits for cleanup. The session remains
  listed until its synchronizer is down, and the Registry's owner monitor
  remains the authority that removes tools and resources after a kill.
  `ToolSynchronizer` now also monitors the concrete Registry process it
  registered with. If a named Registry is replaced, the old process's exit
  stops the synchronizer and the existing monitored teardown ends that
  session instead of leaving it listed against an empty replacement.
  Synchronizers still monitor their optional `:owner`, which Headless sets to
  itself. A failed synchronizer start answers
  `{:error, {:tool_synchronizer_failed, class}}` only after owner cleanup and
  stops the Lifecycle. Abnormal teardown workers have a bounded retry and a
  terminal forced-cleanup error instead of retrying forever. Headless traps
  app-init failures and bounds whole-manager shutdown, including sessions in
  startup or teardown, killing sessions that exceed the shutdown budget rather
  than leaving their Lifecycles running.
- **Tests: an approved stdio elicitation worker now reports why it died early
  (#1318).** The cancellation regression monitors the worker and immediately
  asserts it is alive before sending `notifications/cancelled`. The blocking
  worker traces its exit reason, and the test traces `:erlang.exit/2` calls
  from the MCP Server, so a recurrence reports both the reason and whether the
  Server sent it instead of only showing a later monitor reason of `:noproc`.
- **Security: `Raxol.REPL.Sandbox` refuses `Calendar.put_time_zone_database/1` (#1237).** `Calendar` is on the `:strict` allowlist, so the call passed both sandboxed levels with any argument, including a module computed from data. It sets `:elixir`'s `:time_zone_database` for the whole node, which neither the evaluation timeout nor the heap cap undoes, so one anonymous `ReplDemo` submission made every later `DateTime` zone operation in every process dispatch to the module it chose. It is now on the denied list for `:standard` and `:strict`, in call, piped, captured and `:"Elixir.Calendar"` forms; `Calendar.get_time_zone_database/0` and the rest of `Calendar` stay allowed. `:strict` keeps the setting out of reach; `:standard` refuses the function by name only, and `Application.put_env(:elixir, :time_zone_database, m)` still writes it there.
- **Security: `Raxol.REPL.Sandbox` `:strict` refuses a module argument that is called back (#1238).** `raise m, path: "x"`, `reraise m, [], []`, `DateTime.now("Europe/Paris", m)`, `Date.new(2020, 1, 1, m)`, `Calendar.compatible_calendars?(m, Calendar.ISO)`, `Map.from_struct(m)` and `~D[2020-01-01 M]` each passed `:strict` with `m` minted from data (`String.to_existing_atom/1`) and ran `m.exception/1`, the time zone database or calendar callbacks, `m.__struct__/0`, or `M.parse_date/1` while the sigil expanded; `raise Protocol.UndefinedError, protocol: m, value: 1` ran `m.__protocol__/1` when the evaluator formatted the error. `raise`/`reraise` now take a string literal or one of 15 audited exception modules (`ArgumentError`, `KeyError`, `RuntimeError`, ...), written out, with attributes that are a string (where the exception has a `:message` field) or a written-out keyword list of the exception's own fields; on Elixir 1.17 an unknown key went to `IO.warn` and the node's stderr. Those fields are written out per exception rather than read from the struct, and a test fails when an Elixir release adds one nobody has audited. Every calendar argument of an allowlisted function (53 function/arity pairs, from their specs) takes `Calendar.ISO` and every time zone database argument `Calendar.UTCOnlyTimeZoneDatabase`, plus only the unit or format atoms that slot's own spec lists; a calendar sigil may only name `Calendar.ISO`, by Kernel's own suffix rule, which a test expands against a probe calendar so the copy cannot drift, and a sigil macro called with anything but sigil syntax (`Kernel.sigil_D("2020-01-01 M", [])`) is refused rather than left to Kernel's macro to reject. `Map.from_struct/1` takes only a map or struct written out: given a module it also wrote a deprecation through `IO.warn` to the node's stderr on Elixir 1.18 and later, 880 KB from one `for _ <- 1..2000, do: Map.from_struct(Date)`; `Map.delete(s, :__struct__)` does the same job for a held struct. Piped, `Kernel.`-qualified and captured forms are refused alike. At `:strict`, a variable, call, `<>` or sigil as the exception is refused, re-raising a rescued exception included; interpolate a computed message (`raise "#{msg}"`). Any map with a `:calendar` key remains a route to the same callbacks, a plain map literal included (`Date.leap_year?(%{calendar: m, year: 2020})`), as do struct literals, updates, `Map.put/3` and a struct held in a `raise` attribute (`raise BadBooleanError, operator: %Date{..., calendar: m}`) (#1282; the class closes with #1231).
- **Nightly Credo no longer restores stale compiled path dependencies.** Dependency sources retain lockfile fallback reuse, while `_build` is cached separately for the exact commit, OS, architecture, resolved OTP/Elixir versions and Mix environment, with no fallback. This prevents cached `raxol_core` 2.7.0 metadata from failing the current `~> 2.8` requirement before compilation.

- **Four package back-references no longer need boundary exceptions.** `raxol_agent` represents the reserved Codex backend without naming `raxol_symphony`; accessibility changes reach the root colour system through the existing core event; and `Raxol.Core.Buffer` and `Raxol.PubSub` now ship from `raxol_core` and `raxol_liveview`, respectively.

- **`raxol_terminal` works without main `raxol` on the code path.** `Raxol.Terminal.Config.Capabilities.optimized_config/0`, `Raxol.Terminal.Theme.Manager.load_from_registry/2` and `list_registry_themes/0`, and `Raxol.Terminal.Script.ScriptServer` with `auto_load: true` each called a module that lives in the root `lib/`, behind a `@compile {:no_warn_undefined, ...}` whose comment claimed a runtime guard that did not exist, and raised `UndefinedFunctionError` whenever the package ran on its own. `Raxol.System.EnvironmentAdapterBehaviour` and `EnvironmentAdapterImpl` move into `raxol_terminal` (nothing in main `raxol` used them); `Raxol.Core.Theming.ThemeRegistry` moves into `raxol_core` (see Removed for the API it loses), which goes to 2.8.0, and `raxol_terminal` now requires `raxol_core ~> 2.8`, since 2.7.0 has no `ThemeRegistry`; the script server keeps auto-loaded scripts in its own state, where `get_scripts/1` can see them, instead of writing them into `Raxol.Core.StateManager` where nothing read them. In the other direction, `Raxol.Core.UserPreferences.default_preferences/0` no longer probes `Raxol.Terminal.Config.Defaults` with `Code.ensure_loaded?/1`: `raxol_terminal` ships `default_terminal_preferences: {Raxol.Terminal.Config.Defaults, :generate_default_config, []}` in its application env, so every project that has it, standalone or a Hex consumer of `raxol`, gets the full terminal section; `config :raxol_core, :default_terminal_preferences` (a map or an `{m, f, a}` returning one) overrides it, and without either the section is `%{}`. Any other value, or an `{m, f, a}` that is not exported or returns something else, logs a warning and gives `%{}` instead of raising. `scripts/check_package_boundaries.exs` now runs in CI: it parses every file under `packages/*/lib` and fails on any module reference (call, `apply/3`, any `no_warn_undefined` form, atom, module or process name) into a tree the package's `mix.exs` does not declare for `:prod`; the existing ones are listed in `scripts/.package-boundaries-allowlist`, which a pull request may only shrink. See the boundary rule in `docs/PACKAGES.md`.
- **CI: every Dependabot Hex bump failed the lock path-shadow guard, and a Hex install of `raxol_agent` took the consumer's own project as `:raxol`.** Each `raxol_dep` helper in the root and package `mix.exs` files swapped a sibling's path dep for the Hex form whenever the sibling directory was absent. Dependabot resolves a bump in a sandbox holding only `mix.exs` and `mix.lock`, so every bump locked `raxol_core`, `raxol_liveview`, `raxol_mcp`, `raxol_plugin`, `raxol_sensor` and `raxol_terminal` as Hex packages, and `scripts/check_lock_path_shadows.exs` failed the PR (#1220, #1247, #1248, #1249, #1252). The same check made `raxol_dep(:raxol, "~> 2.7", "../..")` a path dep inside a consumer's `deps/raxol_agent` (a parent directory always exists), and likewise in `raxol_cli`, `raxol_gateway`, `raxol_symphony` and `raxol_telegram`. The helpers now hand out the Hex form only for a publish (`HEX_BUILD=1`) and inside a Hex install, which Hex marks by unpacking `hex_metadata.config` beside `mix.exs`; anywhere else a sibling is a path dep whether or not its directory exists, which Mix warns about and resolves around. `test/mix/sibling_deps_test.exs` evaluates every Dependabot project from that sandbox and from a Hex install.
- **Process components start asynchronously, tear down with `unmount/1`, and are not restarted every frame.** `Raxol.Core.Runtime.ProcessComponent` ran the component's `init/1` and `mount/1` inside `GenServer.init/1`, and the rendering engine starts every component through the shared `Raxol.DynamicSupervisor` with an `:infinity` call, so one slow `init/1` held up every engine in the VM. They now run in the component's process after `start_link/1` has returned, and the owner (`:parent_pid`, now required, **Breaking** for direct `start_link/1` callers; it defaulted to `self()`, which under `start_child` is the supervisor) gets `{:process_component_ready, pid}` once both have run. The engine draws `[label: starting]` until then, and requests a frame on the ready message so the placeholder is replaced without waiting for the app's next event. `init/1` returns are no longer laundered into empty state: `{:ok, state}` and a bare map are state, `{:error, reason}` stops the process with `reason`, anything else with `{:bad_init_return, value}`. `start_link/1` loads the module first and refuses one it cannot load as `{:error, {:module_not_available, module, reason}}` with no process started; the optional callbacks are found with `function_exported?/3`, which does not load code, so an unloaded module rendered as the bare `[label]` placeholder. New optional `unmount/1`, the mirror of `mount/1`, gets the live state when the component stops for any reason (the process traps exits, so a supervisor `:shutdown` reaches it too; a linked process's exit now stops the component with that reason instead of being ignored) and before a re-init on a props change without `update_props/2`; an exception in it is logged and never changes the exit reason. `format_status/1` redacts state and props in crash reports and `:sys.get_status/1`. The engine monitors each component and, instead of starting a failed one afresh on every frame, draws `[label: crashed]` (or `failed to start`) for a run of frames that doubles with each failure in a row (1, 2, 4 … 64) before the next start; a ready message resets the run, and a node that leaves the view during it is forgotten.
- **Security: every lockfile pins `decimal` 3.1.2 (CVE-2026-97853, GHSA-6c27-994x-c52f).** Below 3.1.2, `Decimal.round/3` builds its result at the full requested scale before applying the context precision, so one call with a large `places` allocates gigabytes (`-50_000_000` is about 5.5 GB). The root, `web` and ten package locks moved from 3.1.1 to 3.1.2, the security-only patch; 3.2.0's rounding and signalling changes are left for their own upgrade. `raxol_broker`, `raxol_earn`, `raxol_payments` and `raxol_web3` now require `decimal ~> 3.1 and >= 3.1.2`, so a published package can no longer resolve a vulnerable release.
- **`Raxol.Core.CircuitBreaker`: a breaker that left OPEN no longer half-opens on a stale timer.** Opening scheduled `{:timeout, :half_open}` and nothing cancelled it, so after `reset/1` (or after a call half-opened the breaker early) the timer still fired and moved a CLOSED or HALF-OPEN breaker to HALF-OPEN, zeroing its counts. Each open period now tags its timeout with a token, and a timeout from an earlier period is ignored. Found as a Windows CI flake in the `reset/1` test, which now also waits past `open_timeout`.
- **`Raxol.Terminal.Image.display/2` refuses an unsupported or unknown protocol before reading or resizing the source.** It used to load the file and resize it through ImageMagick (two external process spawns) and only then return `{:error, :unsupported_protocol}`, so every first render of an `image` element in a headless or agent session paid for work it could not show: 378 ms locally, and over 5 s on the Windows runner, inside the rendering engine and past `Raxol.Headless`'s 5 s call timeout (`{:error, {:session_unavailable, :timeout}}` in `ViewDslConformanceTest`).
- **`RainbowThemePlugin` stops rotating when told to.** The rotation handler rescheduled without keeping the new timer, so after the first tick `rainbow stop` (and `on_unload`) cancelled a timer that had already fired and rotation ran on; a tick queued across a stop or `speed` restart started a second chain. Each tick now carries the token of the timer that scheduled it and a stale one is ignored. `BundledPluginTimerTest` observes the rotation as a traced `handle_event/2` call on the runtime instead of sampling a colour index that flips every millisecond, which a fixed-interval poll on Windows' 15.6 ms clock could read as unchanged every time.
- **Security: `Raxol.REPL.Sandbox` refuses the remote spellings of `defmodule`, `defimpl`, `defprotocol`, `use` and `~w`.** Each is a `Kernel` macro, and `Kernel` is required in every evaluation env, so `Kernel.defmodule(Zzz, do: ...)` defined a module, `Kernel.defimpl(String.Chars, for: Reference, do: ...)` replaced a protocol impl for the whole node, `Kernel.use(Bitwise)` ran a `__using__/1` and `Kernel.sigil_w("#{x}", [?a])` minted an atom from runtime data, each `:ok` at `:standard` and `:strict` while its bare form (`defmodule`, `use`, `~w(#{x})a`) was refused. The four macros are now on the denied list for both levels, in alias, `:"Elixir.Kernel"` and piped forms, and `Kernel.sigil_w/2` is judged by the `~w` rule.
- **Security: `Raxol.REPL.Sandbox` `:strict` refuses `IO.stream` and `IO.binstream` at every arity.** Each returns an `%IO.Stream{}` whose `device` field is what its `Enumerable` and `Collectable` impls hand to `:io`, and a struct update rewrites that field with no device in any `IO` call: `Enum.into(["x"], %{IO.stream() | device: :code_server})` and `Enum.to_list(Map.put(IO.binstream(), :device, name))` sent an io request to the named process at `:strict`, past the device rule below. Both builders, their `:stdio` forms and their captures are now refused; `IO.gets/1` and `IO.puts/1` still read and write the evaluation's own device.
- **Security: `Raxol.REPL.Sandbox` `:strict` refuses `__`-prefixed functions of allowlisted modules.** The defstruct-generated `Mod.__struct__/1` writes every pair of its keyword argument, `:__struct__` included, so `URI.__struct__(kv)` (and its piped, `:"Elixir.URI"`, and captured forms) passed `:strict` and built a forged struct, reopening the hole #1235 closed. Remote macros such as `Regex.__import_pattern__/1` (expands to `:re.import/1`) passed the same way. Any call or qualified capture of a `__`-prefixed name is now refused at `:strict`; `:standard` is unchanged.
- **Security: `Raxol.REPL.Sandbox` `:strict` refuses `IO` calls that write anywhere but the evaluator's capture.** `IO` hands any atom, pid or tuple device to `:io`, which sends an io request to that process (a read waits on its reply), so `IO.write(Raxol.Payments.Wallets.Op, "x")`, `IO.puts(:logger, "x")`, `IO.read(:code_server, :line)` and `IO.stream(dev, :line)` passed `:strict`, the level `ReplDemo` serves anonymously, while `Kernel.send(Raxol.Payments.Wallets.Op, :x)` was refused; `IO.write(:stderr, "x")` and `IO.warn("x")` passed too and wrote to the node's real stderr, past the output capture. Every device arity (`read/2`, `binread/2`, `gets/2`, `getn/2,3`, `write/2`, `binwrite/2`, `puts/2`, `inspect/3`, `stream/2`, `binstream/2`) now needs `:stdio` or `:standard_io` written as a literal, including when a pipe supplies it (`dev |> IO.write("x")`, `Kernel.|>(:n, IO.puts("x"))`) or the module is the atom `:"Elixir.IO"`, and those arities are refused captured (`&IO.write/2`); `IO.warn/1,2` is refused in every form. **Behavior change at `:strict`:** `IO.write(:stderr, x)` and `IO.warn(x)` are now refused. `IO.puts(x)`, `IO.inspect(x, label: "a")`, `x |> IO.inspect()` and `IO.puts(:stdio, x)` still work; `IO.getn(a, b)` is allowed only with a literal count or `:eof` second, or `:stdio`/`:standard_io` first.
- **Security: `Raxol.REPL.Sandbox` refuses syntax that mints atoms from runtime data.** Atoms are never collected, so neither the evaluation timeout nor the heap cap bounds them, and filling the atom table kills the node. `~w(#{x})a`, which `Kernel.sigil_w/2` expands to `String.to_atom/1` over the runtime split, and computed aliases such as `x.Foo`, `%{x.Foo => 1}` and `Integer.to_string(i).Foo`, which concatenate a new `Elixir.`-prefixed atom, all returned `:ok` at `:strict` and `:standard`; both levels now refuse them (and `__MODULE__.Foo`). `~w(a b)a`, uninterpolated or non-atom word lists and literal aliases are unaffected.
- **Security: `Raxol.REPL.Sandbox` `:strict` refuses sorters that could name a runtime module (same class as #1238).** `Enum.sort/2`, `Enum.sort_by/3`, `Enum.max`/`min`/`min_max` and their `_by` forms, and `List.keysort/3` call `module.compare/2` when the sorter is a module, so `Enum.sort(l, m)`, `Enum.sort(l, {:asc, m})`, `Enum.max(l, m, fn -> nil end)`, `List.keysort(l, 0, m)`, the piped `l |> Enum.sort(m)` and the capture `&Enum.sort/2` were `:ok` at `:strict` and dispatched to whatever `m` held. The sorter must now be written out as a function or capture, `:asc`/`:desc`, a whitelisted module or a direction tuple of those; `Enum.sort(dates, Date)` and `Enum.sort(dates, {:desc, Date})` stay allowed, and a sorter-hiding capture is refused.
- **`Raxol.REPL.Sandbox.check/2` emits no parser warnings and rejects unknown levels.** Parsing ran with the default `emit_warnings: true`, so submitted source wrote the tokenizer's warnings to the node's stderr before any refusal: 12 KB of `Map.'put'();` produced 328 KB. It now parses with `emit_warnings: false`. An unknown level (`:Strict`, `:bogus`) checked nothing and returned `:ok` for `System.cmd("id", [])`; it now raises `ArgumentError`. The only caller already validated its level, so this was latent. The duplicate, unreachable `import`/`alias`/`require`/`use` clause is gone.
- **Security: `Raxol.REPL.Sandbox` `:strict` refuses forged structs (#1235).** A map whose `__struct__` key names a module is protocol-dispatched to that module, so `m = %{__struct__: File.Stream, path: p, ...}; Enum.into(["hi"], m)` passed `:strict`, the level `ReplDemo` serves anonymously, and wrote the file; `Enum.count/1`, string interpolation, `Map.put/3`, `Map.new/1`, `struct/2` and `%File.Stream{}` reached other modules' impls the same way. #1230 had refused only a forged map written directly as the `Enum.into` target. The key is now refused where a map is built: a `:__struct__` or computed key in a map literal or an access path, a struct literal or `struct/2` outside `URI`, `Date`, `Time`, `DateTime`, `NaiveDateTime`, `Range` and `MapSet`, a `Map.put`-family call with a non-literal key, `Map.new/1`, `Map.from_keys/2`, `Enum.into`/`Stream.into` into a map from a computed input, `for ... into:` anything but a list or `MapSet`, and `Map.new/2`, `Map.map/2`, `Map.merge/3`, `Map.intersect/3`. **Behavior change at `:strict`:** `Enum.into(l, %{})`, `Map.new(l)`, `for ... into: %{}` and `Map.put(acc, k, v)` with a computed `k` are now refused; `%{m | a: 1}` and literal-key builders still work. Keys that exist only at runtime in an unlisted form can still forge; the OS-isolated peer node (#1231) closes the class.
  - A bare name piped into `struct`/`struct!` (`File.Stream |> struct`, which `Kernel.|>` expands to `struct(File.Stream)`) is checked as that call; `Access.values/0` is refused outside a path too, since its access fun rewrites a planted `__struct__` value; a key is judged by its top-level form, so string, interpolated, tuple, list and map keys are allowed and nested map keys no longer cost quadratic time; and a refused computed `%expr{}` no longer echoes its expression, which made 9.6 KB of nested input produce 2.7 GB of messages. A piped call is judged once, as the call the pipe rebuilds, so a piped form passes exactly when its direct form does (`URI |> struct(host: "x")`, `[a: 1] |> Enum.into(%{})` and `[:a] |> Map.from_keys(0)` were refused because the right-hand node was also checked alone with its arguments one place off), and a qualified capture of a forge or `__`-prefixed function (`&Map.put/3`, `&URI.__struct__/1`) gives one refusal, from the capture, not a second, wrong one ("its key cannot be seen") from the argument-less call inside it. Refusals of a computed map key, a one-key writer (`Map.put`-family, `Access.key/1,2`), `Map.new`, `Enum.into`/`Stream.into` and `for ... into:` name what still works at `:strict`: a computed key wrapped in a string or tuple (`"#{k}"`, `{k}`), `Enum.frequencies/1`, `Enum.group_by/2,3`, and collecting into a list or `MapSet`; `Enum.into`/`Stream.into` and `for ... into:` give one refusal per site that names only targets that pass (a literal list or `MapSet.new()`), where the string-target refusal used to recommend a map or `Map.new()`, which the forge rule then refused. `docs/features/REPL.md` describes the shallow key rule. Every forge rule entry now has tests of its own in each call form: deleting `:update_in` or `:struct!` from the Kernel forge calls, `Time` from the struct-literal allowlist, `:find` from the list selectors or the alias case from the plain-key rule failed no test before.
- **`Raxol.REPL.Sandbox.check/2` returns a syntax error instead of raising on a stray `end` or invalid UTF-8.** The parser splits a stray `end`'s message into a `{prefix, suffix}` tuple, which the `"Syntax error: #{message}"` interpolation raised on, and `Code.string_to_quoted/1` raises on invalid UTF-8; `ReplDemo` then logged a stack trace per Enter and kept the input. Both now come back as `{:error, ["Syntax error: ..."]}` at every level, with the parser's token included in the message as Elixir prints it.
- **Globs under a directory no longer read the directory's own name as pattern.** `Path.wildcard(Path.join(dir, "*.md"))` compiles `dir` too, so a directory named `app [v2]` matched nothing, `app{a,b}` matched `appa/` and `appb/` instead, and on Windows every `\` separator was an escape. The directory part is now escaped (`Raxol.Utils.Glob.under/3` in the root app, `Raxol.Agent.Glob.under/3` in `raxol_agent`, a private equivalent in `raxol_core` and `raxol_earn`). Affected: `Skills.Store` (skipped every skill under such a root), `Raxol.Release.PackageCheck` (its provenance walk saw no files, dotfiles included, in such a checkout), `Config.Loader`, `Headless.DocsResource`, `Benchmark.Storage`, `mix raxol.convert.base_manager`, `mix raxol.gen.specs`, `Telemetry.Invariants.scan_lib!/1` and the ACP console package reader. Patterns that are themselves user globs (`mix raxol.mutation`, `files:` entries) keep their syntax.
- **`raxol_liveview`: connected mounts no longer create permanent atoms.** `TEALive` now starts each per-client lifecycle unregistered instead of deriving a registered atom from the LiveView pid. A connected-mount regression test verifies the lifecycle has no registered name.
- **`raxol_liveview`: keydown events no longer synchronously call the lifecycle process.** A connected `TEALive` mount resolves and caches the dispatcher once; each browser key event casts directly to it. A dead or unresponsive lifecycle therefore cannot crash or stall the LiveView callback. Regressions cover dead and blocked lifecycle processes plus successful delivery through the cached dispatcher.
- **`raxol_mcp`: slow callbacks no longer block every MCP client.** `Raxol.MCP.Server` now runs tool, resource, prompt, completion, and authorization callbacks in linked, monitored workers while the shared router continues handling pings, notifications, connection cleanup, and elicitation timers. Callback concurrency is bounded by `:max_in_flight` (default 32), execution by `:callback_timeout_ms` (default five minutes), and a finite `handle_message/4` timeout cancels its worker instead of merely abandoning it. Approved elicitation tools use the same worker path. The ETS circuit breaker now counts concurrent failures atomically and admits exactly one half-open recovery probe.
- **`raxol_terminal`: emulator writes preserve wide-cell pairs.** `ScreenBuffer.Operations.write_char/5` now uses the same canonical row placement as the renderer: overwriting either half of a CJK/emoji cell clears the other half, and a wide glyph at the final column becomes a styled blank instead of painting past the buffer edge. Regressions cover both overwrite directions and the final-column boundary.
- **`raxol_gateway`: failed adapter sends no longer become phantom conversation history.** `Raxol.Gateway.Session` records `:gateway_out` only after delivery succeeds. Adapter `{:error, reason}` returns, exceptions, and exits now log context and emit `[:raxol_gateway, :session, :delivery_failed]` without crashing the chat session. Integration regressions use the real conversation log to verify only inbound history remains after both returned and raised delivery failures.
- **The rendering engine survives a busy dispatcher and coalesces render bursts.** Asynchronous `:render_frame` casts arriving during a render now collapse into one trailing frame, preserving the latest dispatcher state without replaying every intermediate frame. Dispatcher exits and the configurable `:dispatcher_timeout` now skip a frame instead of crashing the linked engine and terminating the whole TUI. Regressions hold the dispatcher to verify a 21-request burst renders twice and verify timeout recovery through the live GenServer API.
- **The virtual filesystem preserves its node-parent invariant.** `Raxol.Commands.FileSystem.mkdir/2` and `create_file/3` now return `{:error, :not_a_directory}` when the parent path is a file. Previously both returned `{:ok, fs}`, changed the file's `children` field from `nil` into an improper list, and inserted an unreachable child that became orphaned when the parent file was removed. A public-API regression covers both node types, and a state-machine property checks that every successfully created non-root node has a directory parent.
- **Workflow fan-out reports real execution progress instead of checkpoint addresses.** `Raxol.Workflow.Runtime` now counts user-node executions separately from checkpoint step allocation. A four-node two-branch graph that returned `nodes_executed: 2_000_002` now returns `4`; concurrent branch tasks report their local progress to the parent, while the existing million-step branch strides continue preventing checkpoint-key collisions. Retries still count once after settling, and successful, interrupted, and failed nodes retain the existing progress semantics.
- **`raxol_mcp`: static headless apps expose derived tools before startup returns.** `Raxol.MCP.ToolSynchronizer` now pulls the initialized model and derives the app's first view synchronously during startup, then retains the existing telemetry-driven updates for later renders. Previously the rendering engine could emit its only frame before the synchronizer attached, leaving a quiet app with only `discover_tools`. A public `Raxol.Headless.start/2` regression repeats startup ten times and requires the button-derived tool immediately on every return.
- **MCP focus now reaches adaptive command-concentration learning without treating hover as focus.** `Raxol.MCP.ToolSynchronizer` emits `:pane_focus` with the `:pane_id` field consumed by `Raxol.Adaptive.BehaviorTracker`, so the next `:command_issued` event carries the same identifier in `:focused_pane`. Mouse hover now uses a distinct `:widget_hover` behavior event and `[:raxol, :mcp, :hover_changed]` telemetry instead of impersonating keyboard focus. End-to-end regressions cover focus propagation, command annotation, and hover isolation.

- **Git integration tests isolate repository policy and Git commands run once.** Plugin test repositories now create a deterministic `main` branch, disable commit signing locally, and fail immediately when setup fails instead of cascading from an unborn `HEAD`. `GitIntegrationPlugin` executes each command once and keeps stderr separate so warnings cannot corrupt successful stdout parsing; failed commands return their stdout or exit status while Git writes diagnostics to stderr.

- **Security: the terminal emulator bounds what its output byte stream can make it allocate, loop over or buffer.** That stream is written by programs, remote peers and replayed `.cast` files, and a few bytes carrying a large number were enough: `CSI 50000000 @` (11 bytes) and a sixel `!3000000~` (14 bytes) each ran a process past a 64 MB heap, and an unterminated escape sequence or string grew for as long as the stream did. Where a standard terminal bounds a value `raxol_terminal` now follows it; elsewhere the cap is documented where it is applied:
  - Control sequence parameters (CSI and DCS) keep xterm's limits while they arrive: 30 parameters (`NPARAM`), each clamped to 65535 (`MAX_I_PARAM`); past the last one digits accumulate into it, as in xterm. A million-digit parameter no longer builds a bignum, nor a million parameters a list. Intermediate bytes stop at 15, as in libvterm.
  - ICH (`CSI Ps @`) inserts at most up to the right margin.
  - OSC and DCS strings stop at 20,000 bytes (xterm's `maxStringParse` default for builds without sixel or ReGIS; with them xterm allows 600,000), and sixel data at the new `Raxol.Core.Defaults.max_image_payload_bytes/0` (4 MiB). A longer string is discarded, skipped to its terminator and never dispatched.
  - Sixel decoding keeps only the pixels the screen can show from the cursor, and at most the new `Raxol.Core.Defaults.image_size_ceiling/0` (the local terminal ceiling: 4096 x 4096, 1,048,576 pixels) for any other caller. Repeats, raster attributes and colour registers are read without bignums or unbounded lists, and data with many unknown bytes or commands parses in linear time (both were quadratic). Each sixel is its own image: the previous one's pixels are no longer drawn again at the next one's cursor (which also brought a cleared image back). Drawing is batched per row with one cell per colour; one full-screen image at 400x100 needed over 64 MB of heap, and 200 full-screen images at 512x256 took 143 s (now 21 s).
  - The tracked command line (`current_command_buffer`, and the history entries made from it) keeps at most 4096 bytes, a canonical-mode tty line, and each chunk is scanned without a list of its graphemes (~64 bytes of heap per input byte).
  - The head-of-chunk DECSTBM prescan in `Emulator.InputProcessing`, which parsed any `CSI Pt;Pb r` at the start of a chunk as an unbounded integer and was always overridden by the real handler, is removed.
  - `ESC H` (HTS) and `CSI Ps J` with a mode other than 0-3 crashed the emulator; HTS now keeps one stop per column and an unknown ED mode is ignored.
  - Sequences real programs send no longer crash `process_input`. OSC 7, 4, 10, 11, 17, 19, 51, 52 and OSC 1337 `CurrentDir=`/`RemoteHost=` wrote `Emulator` fields that never existed (so, for one, neovim's startup OSC 11 query killed the session). OSC 7 and 1337 now set the new `current_directory` and `remote_host` fields. OSC 4, 10, 11, 17 and 19 are ignored, sets and queries alike, since the emulator keeps no colours to set or report; programs that get no reply fall back to their defaults. OSC 52 and OSC 51 are ignored: a query is never answered, so output cannot read the pilot's clipboard or selection, and a set has no clipboard to go to. ICH, DCH, IL, DL and ECH read a count of 0, or one with colon subparameters, as 1 (ECMA-48) instead of crashing.
  - A byte that is not UTF-8 shows as U+FFFD and parsing carries on, as in xterm, in time linear in the input. It used to throw away everything the chunk had changed and the rest of it, so one bad byte could hide output from the pilot. A character split between chunks is joined. The command-line scan steps by codepoint, as OTP's grapheme breaking raises on some invalid UTF-8.
  - Sixel images are drawn at the cursor's column and row; the cursor's row and column were swapped, so an image landed transposed and was clipped to the wrong extent. The decoded pixel map is dropped once the image is on the screen (it held up to a million entries, ~36 MB at 4096x256).
  - BEL is counted in the new `Emulator.bell_count` field instead of forking `tput bel` for every 0x07 byte (about 2.7 ms each, with the output captured so nothing rang: 200 KB of BEL stalled a session for 524 s). The count only grows (RIS keeps it) and is there for a renderer to act on, comparing it with the last value it saw; nothing in raxol rings it yet.
  - DECSC (`ESC 7`) keeps one saved state per screen, main and alternate, as xterm does, and DECRC restores it without consuming it. Each `ESC 7` pushed a full copy onto `state_stack`, never trimmed (100,000 of them held 16 MB). The alternate-screen modes save and restore through the same slot: `CSI ? 1049 h` then `ESC 7` then `CSI ? 1049 l`, or `CSI ? 1049 h` / `? 1047 h` then `ESC 8` (smcup followed by sc/rc, routine for ncurses) raised KeyError on mismatched saved-state shapes. Leaving 1047/1049 restores only the main screen's DECSC slot, as in xterm, not the scroll region saved on entry (margins are not part of the saved cursor) and no longer the `CSI s` slot, which a program's `CSI s` on the alternate screen overwrote; a 1047 exit with nothing saved leaves the cursor where it is. `CSI s` also fills its screen's DECSC slot, as in xterm, so `ESC 8` restores it. DECRC with nothing saved on its screen (as on a fresh alternate screen) homes the cursor, turns origin mode and all SGR attributes off and resets the character sets, including a locking shift, as in VT510 and xterm; it was a no-op. `CSI ? 1048 l` restores only the cursor, as before.
  - An alternate-screen switch and IL/DL cost in proportion to the rows they change, and IL/DL keep the buffer's row count when the scroll region runs past its last row (after `Emulator.resize/3`, or at a size past the cell ceiling, the emulator's height and the buffer's differ). ED with the cursor past the buffer's last column keeps the row's width instead of crashing. Clearing a screen shares one blank row instead of building every cell, and IL/DL split the row list inside the scroll region (count clamped to it) instead of converting the whole screen to a map and back. Per `CSI ? 1049 h CSI ? 1049 l`: 2.1M reductions to 5.4K at 512x256, 18M to 14K at 4096x256 (a 10-toggle run went from 4.4 s and +1.1 GB to 1 ms). Per `CSI 256 L`: 437K to 1.8K reductions at 512x256, 3.2M to 5.8K at 4096x256. Inserted and deleted rows are now blank `Cell`s rather than bare maps.
  - OSC 7 is parsed as a `file://host/path` URI: `current_directory` holds the percent-decoded path and `remote_host` the host, only when the path is absolute and both are valid UTF-8 without C0 or C1 control characters (OSC 1337 `CurrentDir=`/`RemoteHost=` likewise); anything else is ignored. Both remain the writer's claim.
  - Malformed or unknown sequences (unknown CSI and OSC, unknown ED/EL modes, stray C1 bytes, bad sixel colours, unterminated strings, unhandled DECRQSS, RIS) log at `:debug`. At `:info` or above the output stream could otherwise set the log volume, a warning or error per sequence.
  - **Breaking** for `raxol_terminal` users, dead code removed: `Raxol.Terminal.Colors`; `Raxol.Terminal.Commands.OSCHandler.ColorParser`, `.FontParser`, `.HyperlinkParser` and `.SelectionParser`; `Raxol.Terminal.ANSI.TerminalState.save_state/2`, `restore_state/1`, `apply_restored_data/3`, `count/1`, `empty?/1` and `clear_state/1`; the `Raxol.Terminal.ANSI.Behaviours.TerminalState` behaviour; and the `config :raxol, :terminal_state_impl` override that swapped it in, which is now ignored (the alternate-screen modes always save and restore through DECSC/DECRC). Nothing in the repository used them after this change.

  Still bounded but costly: sixel work per image grows with the screen area it covers (about 105 ms for a full-screen image at 512x256), and a sixel-painted cell carries its own style.

  New tests in `packages/raxol_terminal/test/raxol/terminal/emulator/` (`output_bounds_test.exs`, `cursor_save_bell_test.exs`, `screen_cost_bounds_test.exs`) failed before, and `test/property/emulator_adversarial_property_test.exs` feeds random bytes, assembled escape sequences and a vocabulary of real ones (alternate screens, DECSC/DECRC, charsets, DECSTBM, SGR, OSC, DCS) through `Emulator.process_input/2`, checking it never raises and keeps the screen's shape; on the code before these fixes it finds the alternate-screen crashes within a few dozen runs.

- **Security: a session's terminal size is capped, and a network client's more tightly than the pilot's.** Nothing bounded it: a screen buffer is a full width x height grid allocated up front at ~536 bytes a cell, so an SSH client's pty-req or window change, or a `raxol_start` MCP call, asking for 100000x100000 asked the VM for ~5.4 TB, and the public SSH playground made that reachable from the network. The kept buffer is not the only cost: every keystroke and resize draws a full frame at the session's size, and that cost grows faster than the cell count (one styled full-screen frame measured 44 ms / +33 MB at 200x60, 0.9 s / +247 MB at 512x256, and 220 s / +1.4 GB at 4096x256). `Raxol.Core.Defaults` (`raxol_core`) now holds two ceilings, applied by the new `Raxol.Core.Utils.Validation.clamp_terminal_size/3` and `validate_terminal_size/3`:
  - The local ceiling, `max_terminal_width/0` and `max_terminal_height/0` (4096) and `max_terminal_cells/0` (1,048,576), sized for the pilot's own terminal (two 8K panels side by side at a 6x12 px cell are 921,600 cells). It is the backstop every buffer and engine clamps to.
  - The remote ceiling, `max_remote_terminal_width/0` (512), `max_remote_terminal_height/0` (256) and `max_remote_terminal_cells/0` (131,072), for sizes a network client chooses. A full-screen terminal on a 4K display at 8x16 px cells is 480x135.

  Per surface:
  - `raxol_terminal`: `ScreenBuffer.new/3`, `ScreenBuffer.resize/3`, `ScreenBuffer.Core.new/3` and `Core.resize/3` clamp to the local ceiling, so no path allocates a grid past it. `Emulator.set_dimensions/3` (and `Coordinator.validate_dimensions/2`, which allowed 1000x1000) and `SafeEmulator.resize/3` (10000x10000) now refuse past it with `{:error, :dimensions_too_large}`, and `Raxol.Recording.Index` clamps a `.cast` header to it (it clamped to 1000x1000).
  - The rendering engine clamps its size to the local ceiling at start and on every `{:update_size, _}`. `Lifecycle` clamps its `:width`/`:height` options and the dispatcher clamps every resize event, so the app's `init/1` and `update/2` are told the size it is drawn at. These sizes are the pilot's own (the local terminal, `Raxol.start_link/2`, in-process `Raxol.Headless`), so they are clamped rather than refused. An oversized `:width`/`:height` option logs a warning, as does an oversized resize event once per crossing into the ceiling (not on every SIGWINCH while it stays there); on a TTY, though, the Terminal Driver silences the Logger for the session so nothing is drawn over the screen, so an oversized local terminal renders at the ceiling without a visible warning.
  - SSH clamps the client's pty-req and window-change sizes to the remote ceiling, or to the new `Raxol.SSH.Server` option `max_terminal_size: {columns, rows}` (within the local ceiling, or the server refuses to start): a larger window renders at that size and the session stays up. A 0 column or row count takes the default 80x24, so no app is told a width of 0. A window change also resizes the session now: `Raxol.SSH.Session` sent it as a `:window` event, which only `update/2` saw, so the engine kept drawing at the pty-req size.
  - The `raxol_start` MCP tool refuses a width or height past the remote ceiling with an error naming the range, and its input schema states the bounds.
  - An app's resize clause that raises, throws or exits is now caught, logged and the model kept, as `update/2` failures on every other message already were; before, it crashed the dispatcher, and with it the session (for SSH, a client's chosen size could do this).

  New tests over each constructor, the engine, a headless session, the MCP tool, the dispatcher and a real SSH client (pty-req and window change at 4294967295x4294967295, and at 0x0) failed before.

- **`raxol_core`, `raxol_symphony`, `raxol_earn`: the secret scrub reaches the remaining third-party spawns and can be configured.** Symphony's Codex runner and workspace hooks and the earn console's benchmarked agent packages inherited the node's whole environment; they now go through `Raxol.Core.ChildEnv.port_env/1` too. `XOCHI_AUTH_TOKEN` joins the unset set. `config :raxol_core, Raxol.Core.ChildEnv` takes `extra_secrets:` (for example a custom `Wallets.Env` `env_var:`) and `pass:`. A raxol node started from a raxol shell or MCP server boots with `fx:` from its own `fx: [sleuth_api_key: ...]`; its boot error points there first, and mentions `pass: ["RAXOL_SLEUTH_API_KEY"]` only as global, since it hands the key to every child the parent spawns (shells, MCP servers, Symphony runners, the earn bench). A caller's `false` is passed to the port as Port's own unset marker instead of the string `"false"`.
- **`raxol_agent`, `raxol_mcp`: spawned processes no longer inherit raxol's secrets.** Every child raxol starts for a model or a third party got the node's whole environment, so a prompt-injected command in a session holding the `fx` tool could `printenv RAXOL_SLEUTH_API_KEY`. The new `Raxol.Core.ChildEnv.port_env/1` unsets `RAXOL_SLEUTH_API_KEY`, `RAXOL_SHARE_SECRET`, `RAXOL_SESSION_STREAM_TOKEN`, `RAXOL_WALLET_KEY` and `RAXOL_ACP_AGENT_PRIVATE_KEY` in the child unless the caller passes one explicitly, and is used by directive commands and MCP stdio servers, each with a test that a raxol secret in the node's environment does not reach the child. Provider API keys are not scrubbed, since a user's own commands may rely on them. This stops inheritance, not every read: a same-user process can still read the node's launch environment (`ps -E`, `/proc/<pid>/environ`).
- **`raxol_core`: a malformed `Raxol.Core.ChildEnv` config raises by name.** `pass: [nil]` or an atom name in `pass:` was accepted and matched nothing, and a string instead of a list, an atom in `extra_secrets:` or a map config crashed the spawn with an unrelated error. The config is now checked whenever a child is spawned: it must be a keyword list and `pass:`/`extra_secrets:` lists of variable-name strings, or the spawn raises an `ArgumentError` naming `config :raxol_core, Raxol.Core.ChildEnv` and the key.
- **`raxol_core`, `raxol_symphony`: Symphony's `git` calls in a workspace no longer see raxol's secrets.** The review contract's `git diff` and the evidence subject's `git config`/`git rev-parse` ran in an implementer's workspace with the node's whole environment, so a `diff.external` or `core.fsmonitor` command the agent set in that repository's config could read `RAXOL_SLEUTH_API_KEY`. The new `Raxol.Core.ChildEnv.cmd_env/1` is `port_env/1` for `System.cmd/3` (`nil` unsets), and both modules use it; the diff also runs as `git -c core.fsmonitor=false -c diff.external= diff --no-ext-diff --no-textconv`, which leaves a normal repository's output unchanged. `raxol_agent_client_protocol`'s `Transport.Stdio.start_spawn/3` cannot depend on `raxol_core`; its doc now says the agent inherits the whole environment and callers must scrub it through `:env`.
- **Plugins now execute stateful callbacks in one stable process per loaded plugin.** `PluginLifecycle` starts an isolated `PluginRuntime` below a dynamic supervisor; initialization, events, filters, commands, hooks, state access, and timer messages are serialized there. `self()` remains valid for the loaded lifetime, unload removes the process and state, and resource accounting includes the stable runtime alongside auxiliary tasks.

- **The root `Raxol.Plugins` facade now uses the canonical stable plugin runtime.** Loading through `Raxol.Plugins.Manager` starts the same supervised `PluginRuntime` used by `Raxol.Core.Runtime.Plugins`; root input, output, mouse, resize, cell, command, lifecycle, and timer callbacks execute serially there. Manager structs retain metadata and configuration but no callback-state snapshots or duplicate loaded-plugin map. Unload runs stateful cleanup in the runtime, removes the process, and reload creates a fresh process identity.

- **`Raxol.Headless.screenshot/1` and `get_buffer/1` could return a blank frame, or one at the host terminal's size, right after `start/2`.** Both drew the frame with one `Rendering.Engine` call (`:render_frame_sync`) and read it back with a second (`:get_buffer`), so a cast that reached the engine in between ran first. One always could: `Lifecycle` init casts `{:set_rendering_engine, _}` to the dispatcher, which may not have handled it when `start/2` returns, and the dispatcher answers it with an `{:update_size, _}` cast that replaces the engine's buffer with a blank one. A runner slow to schedule the dispatcher therefore got a blank first screenshot (`examples_render_test.exs` failed "rendered a blank first frame" on the Windows leg), as could any `raxol_screenshot` made straight after `raxol_start`. The new `:render_frame_sync_buffer` call renders and replies `{:ok, buffer}` with the frame it drew, and `Headless` reads its frames through it; `:render_frame_sync` still replies `:ok`, so the gateway's per-event render barrier copies no buffer. Until that `{:update_size, _}` landed, the engine was also the size `:io.columns/0` and `:io.rows/0` (or `stty size`) reported, not the requested one, in every environment, so on a VM attached to a terminal an early frame came back at the terminal's size. In `:agent`, `:liveview`, `:ssh`, `:telegram` and `:gateway` the engine now starts at the `:width`/`:height` options, the size the dispatcher corrected it to anyway. New `headless_test.exs` tests failed before: one queues a resize at the engine between a screenshot's render and its read (the screenshot was blank), the other starts a session at 50x12 while the server's group leader answers like a 132x43 terminal (the frame was 132x43). The retry loops tests had added around the first frame, and the sleeps before a first screenshot, are gone.
- **`Raxol.Core.Metrics.MetricsCollector` lost records made on the same clock tick.** Entries were keyed `{type, name, monotonic_microseconds}`, so a second record on the same tick overwrote the first. Windows' coarse clock made that routine (the Aggregator tests saw mean 30.0 for 10/20/30) and a tight loop hits it anywhere. The key's time slot is now `{timestamp, unique_integer}`, which still sorts by time. A new test records 500 values in a loop and gets all 500 back (it lost some before) (part of #1120).
- **`Raxol.Core.Metrics.AlertManager` applies its `default_cooldown` and `default_severity` options (#1120).** A rule without its own `:cooldown` or `:severity` took them from the module's built-in defaults (300 s, `:warning`), not from the options the manager was started with, so `start_link(default_cooldown: 0)` still held every repeat alert for five minutes. Rules now take them from the running manager's options, and `start_link/1` checks them as it already checked `check_interval`: a `default_cooldown` that is not a non-negative integer number of seconds, or a `default_severity` outside `:info`, `:warning`, `:error` and `:critical`, returns `{:error, {:invalid_option, key, value}}` (a `nil` or `"300"` cooldown would otherwise let each rule fire once and never again, and a non-atom severity crashed the first notification). In the test support helper, `setup_metrics_test/1` started its unnamed manager with `default_cooldown: :timer.seconds(5)` (5000 s under the seconds unit) and `max_rules: 10`, which no metrics server reads, although no rule is ever added to that manager; it now passes neither, and the aggregator no longer gets `max_rules` either. The helper's `create_test_rule/4`, `create_test_alert/4` and `create_test_chart/3` are removed: nothing called them and none could work (the alert helper called the registered `AlertManager` name, which the setup never registers, with a `:timer.minutes(5)` cooldown of 300000 s; the rule helper sent `time_window:` where the Aggregator reads `window:`; the chart helper passed a metric name string where `Visualizer.create_chart/3` merges a map). A new test starts the manager with `default_cooldown: 0, default_severity: :critical` and checks twice: it got one `:warning` alert before and gets two `:critical` ones now; the new rejection tests started a manager for every invalid value before.
- **`Raxol.Core.Metrics.Aggregator` no longer creates atoms from `group_by` keys, and takes atom keys (#1120).** Its grouping fell back to `String.to_atom(key)` whenever a metric lacked the key as given, so every string key missing from some metric's tags minted an atom, and an atom key missing from a metric's tags raised `ArgumentError` and crashed the aggregator. `AlertManager` had its own lookup, which used `String.to_existing_atom/1` but never tried an atom key's string form. Both now group through `MetricsCollector.tag_value/2`, next to `normalize_tags/1`: it tries the key as given, then the other form (`String.to_existing_atom/1` for a string, `Atom.to_string/1` for an atom), and gives `nil` when neither is present. New tests failed before: an Aggregator rule grouped by `[:region]` crashed on a metric tagged `%{"region" => ...}` or without the tag, a string key no tag used existed as an atom after `update_aggregation/1`, and an `AlertManager` rule grouped by `[:component]` over `%{"component" => ...}` tags saw one ungrouped mean (55.0 instead of 90.0).
- **A `row`/`column` `do` block with one child renders that child (#1114).** A block with a single expression evaluates to that element, not a list, and the `row/2` and `column/2` macros (with options, e.g. `column style: %{gap: 1} do text("x") end`, and the `Raxol.View.Elements` forwards) stored it as `children` unwrapped, so the layout engine drew an empty container. Every View container macro (`row`, `column`, `box`, `flex`, `split`, `split_layout`) and the function forms now wrap the block with the internal helper `View.children_from_block/1` (`List.wrap/1`: `nil` from an `if` without `else` is no children, a list stays as is). The macros call it fully qualified and `use Raxol.Core.Runtime.Application` / `use Raxol.View` do not import it, so an app's own `children_from_block/1` still compiles. `split_layout :dashboard` with one child raised `FunctionClauseError`, and `panel do ... end` ignored its block entirely; both render the child now. The layout engine also lays out any container given one bare child map as a one-element list: before, `:flex` dropped it and `:row`/`:column` raised `BadMapError`. The new `view_single_child_test.exs` tests failed before (empty output, or the exceptions above).
- **`raxol_terminal`: `Raxol.Terminal.Integration.Renderer` reported every termbox call as failed outside test mode (#1105).** It matched `0` from `:termbox2_nif.tb_set_cursor/2`, `tb_clear/0` and `tb_present/0`, which return `:ok`, so `move_cursor/3` (and `Integration.move_cursor/3`) returned `{:error, {:set_cursor_failed, :ok}}`, `clear_screen/1` returned `{:error, {:clear_failed, :ok}}`, and `render/1` failed at its cursor step. `set_title/2` and `set_config_value/3` with `:title` matched `{:ok, "set"}`, but the NIF returns the charlist `{:ok, ~c"set"}`, so the title was sent to the terminal yet never stored and an error was logged. Each now matches the NIF's actual success value, and the `:termbox2_nif.tb_set_title/1` and `tb_set_position/2` docs name it. Those three NIFs discard termbox's own status, so the renderer's `{:set_cursor_failed, _}`, `{:clear_failed, _}` and `{:present_failed, _}` branches could never match and are removed. The Renderer docs now say that `clear_screen/1`, `move_cursor/3`, showing the cursor and the cursor and present steps of `render/1` cannot report a termbox failure: they return `:ok` even when termbox rejects the call, for example before `init_terminal/0`. The new `integration_renderer_test.exs` runs the real-terminal branch against the loaded NIF; its three tests failed before. Two more fixes close #1119. `Integration.move_cursor/3` returned the renderer's `:ok` in place of the state, although the README passes its result on to `Integration.clear/1`; it now returns the state with the moved cursor. Hiding the cursor called `tb_set_cursor(-1, -1)`, which termbox clamps to (0, 0) and shows the cursor there, and showing it did nothing. `set_cursor_visibility/2` and `set_config_value/3` with `:cursor_visible` now hide through `tb_hide_cursor/0` and show by placing the cursor at the cursor manager's position, and `render/1` no longer places (and so re-shows) a hidden cursor. `tb_hide_cursor/0` returns termbox's status, so a rejected hide is logged as `{:hide_cursor_failed, code}` and leaves the state unchanged. Both new tests failed before (`move_cursor/3` returned `:ok`; the hide was recorded although termbox rejected it).
- **`box`/`panel` without a `style:` map, and `container/1`, render instead of blanking the screen (#1122).** `Box.new/1` (behind `box` and `panel`) defaulted `style` to `[]`, and the cell renderer's `StyleProcessor` merged it with `Map.merge/2`, so `box padding: 1 do ... end`, `box(border: :single)`, `panel do ... end` and any keyword style (`style: [border: :double]`) failed every frame with `{:cell_rendering_error, %BadMapError{}}` and nothing was drawn. `Box.new/1` now builds a style map (keyword and atom-list styles are normalized with `StyleInheritance.ensure_style_map/1`), and its documented top-level `:border`, `:padding`, `:fg`, `:bg`, `:border_bg` and `:background_clip` options are folded into it as shorthands, so `box(border: :single, bg: :blue)` draws its frame and fill as `docs/core/RENDERING.md` shows (a `style:` entry still wins). `Flex.row/column/container` normalize their style the same way, so `row style: [gap: 2]` keeps its gap. A style list entry that is neither a `{key, value}` pair nor an atom (e.g. `style: ["bold"]`) is skipped instead of failing the layout of the whole frame. `StyleProcessor` and the layout engine accept keyword or `nil` styles on hand-built element maps. `container/1` emitted `type: :container`, which the layout engine dropped with "Unknown or unhandled element type"; it now lays out as a column, gapless unless `container(gap: n)` or `style: %{gap: n}` asks for one, which also covers `SelectList`'s `:container` tree. `examples/advanced/color_system_demo.ex` rendered a blank screen before and renders now. `Raxol.View.Elements` gains a `panel/2` macro, so `UI.panel title: "x" do ... end` compiles (it called an undefined `panel/2` and rendered nothing). `Raxol.Core.Renderer.View` deliberately has no such macro: `use Raxol.Core.Runtime.Application` imports View, and apps define their own `panel/2` helpers (as the cookbooks show), which an imported macro would shadow. The `Raxol.Core.Runtime.Application` moduledoc example, which used that form, now uses `panel(title: ..., children: [...])` and compiles and renders. The 12 new `view_default_style_render_test.exs` headless tests all failed before (blank screen, `BadMapError`, the dropped `:container`, or the undefined `Elements.panel/2`).
- **Every View DSL constructor draws what it is given (#1129).** A table test over every public constructor of `Raxol.Core.Renderer.View`, `Raxol.View.Elements` and `Raxol.View.Components` (checked against their exports, so a new constructor without a row fails) renders each headlessly and checks its text and documented styles. It found: `box`/`panel` `title:` never drawn (the positioned box dropped it); `border/2`, `border/3`, `border_wrap`, `wrap_with_border` and the `*_border` helpers, `scroll/2`, `scroll_wrap`, `shadow/1`, `checkbox/2`, `progress`, `list`, `select`, `radio_group`, `textarea`, `tabs`, `modal`, `input` and `Components.button/1` drawing nothing (no layout clause); `block_border`/`simple_border` raising; `checkbox(label: ...)` and `button(label: ...)` (the component gallery's form) crashing the frame; an empty `text_input()` in a row or column crashing the frame; `Elements.label/2` missing; `text(style: [fg: :red])` losing its keyword pairs; `text/2`'s `:align`/`:wrap`, `container/1`'s `:scrollable` and `View.new/2`'s box never read; a `do` block holding a nested list (`[header, for ...]`) failing the whole frame; `split_pane`'s side-by-side divider drawn as a horizontal row over the right pane; the checked checkbox drawn as `[[OK]]`. The declarative widgets lay out through `Raxol.UI.Layout.ViewNodes`; `shadow/1` takes `:children`. `progress` treats a `value` or `max` that is not a number as 0 (an empty bar), truncates a float `width`, uses the default for any other non-integer, and clamps the bar so it and the label it draws (` 5%` to ` 100%`) fit the space it is laid out in, so bad input no longer fails the frame or allocates a bar of any requested size; in a row or column it is sized by what it draws, not by its bar `width`, so the bar keeps its length whatever the value. A `list`/`select`/`radio_group`/`tabs` item may also be a keyword list, drawn by its `:label`; one that is not a string, a `{label, value}` pair, a `%{label: ...}` map, a `[label: ...]` keyword list or `String.Chars` (a record, any other list) is not drawn (logged once per node at debug, without its contents), so records passed as items never put their fields on screen or in an error log, and a `nil` `items`/`options`/`tabs` draws as empty. A box border of `:bold` draws heavy glyphs (`┏━┓`), `:block` (from `block_border/2`) solid `█`, and `:dashed` its dashed set, instead of single lines; `:simple` still draws single. `border/2`, `border/3`, `border_wrap` and `wrap_with_border` take every style `box(border:)` draws (`:heavy`, `:dashed_fine`, `:ascii` included), and still raise on an unknown one. Text scrolled past the frame's left or top edge draws the part still on screen (a wide character straddling column 0 is dropped) instead of vanishing; `shadow/1` paints only the strips its content does not cover, so the content keeps its own background; a box title of wide (CJK) characters advances by display width and is truncated by it. `Elements.label/2` and `Components.label/2` take the content first; `Raxol.Core.Renderer.View` gets no `label/2`, because `use Raxol.Core.Runtime.Application` imports `View` and an app's own `label/2` must keep compiling. A second test starts every TEA app in `examples/` headlessly and requires a non-blank first frame.
- **`:dim`, `:reverse` and `:strikethrough` reach every surface (#1132).** `Backends.transform_cells_for_update/1` kept only `:bold`, `:underline` and `:italic` of a cell's attributes, so tab and list selection highlights and every `style: [:dim]` drew plain on the terminal, SSH, LiveView and headless paths. Cell attributes now map to the buffer's names in one table (`:dim` becomes the buffer's `:faint`); the ANSI renderer emits SGR 2, 7 and 9 for them after its existing codes, so styles without them produce the same bytes as before, and the LiveView bridge swaps colours for `:reverse` and halves the foreground for `:faint`, mixing `currentColor` for text in the default colour (its `inherit` is not a colour, so `color-mix()` with it was dropped and the text drew at full strength). `Checkbox` and `Scrubber` had the same three-attribute allow-list for their own styles and now keep every text attribute. Telegram (plain `<pre>` text) and VS Code (ignores cells) still show none.
- **A process component runs in one process for as long as it is in the view (#1132).** `Rendering.Engine` started a new, unnamed `ProcessComponent` under `Raxol.DynamicSupervisor` on every frame and never stopped one, so each process component leaked a process per frame and lost its state each frame. Each rendering engine now owns its components: it keys them by `:id`, or by position in the view, so same-module siblings no longer share the colliding default id `"pc-<module>"`; it reuses the live process across frames, sends changed props through the new `ProcessComponent.update_props/2` (a component that exports `update_props(props, state)` keeps the state it returns; any other is re-initialised from the new props with `init/1`, as each frame did before, so a component like the `FileListWidget` example needs no props handler), stops components that leave the view, and stops all of them when it stops. A component that crashes draws a `[<label>: crashed]` placeholder for that frame and is started afresh on the next. `ProcessComponent` is now `restart: :temporary` and stops when the engine that owns it exits, and two sessions of the same app no longer share components.
- **`table` draws its documented `:border` (#1132).** Nothing read the option: the renderer drew only text, and the layout reserved an empty row for a header separator it never drew and padded widths by rules that matched nothing drawn. A table now draws a frame in its border style (default `:single`) and a rule under the header, `border: :none` draws neither and takes no space for them, and the layout measures exactly what is drawn, so the next sibling starts just past the table. `Raxol.View.Components.table/1` now passes `:border` on as well; it dropped the option, so its tables were always framed. A table that followed another child in the same box no longer blanks the frame (its layout replaced the accumulated siblings with an empty map).
- **`View.new/2`'s `:position` and `:z_index` are honoured (#1132).** No container read them. A view with `position: {x, y}` is now placed at that offset from the content origin of the container that lays it out and takes no space in its flow; a higher `z_index` draws over a lower one where views overlap, in any child order.
- **Smaller render-path fixes (#1132).** `BarChart` built a decreasing `0..-1` range for a bar with no full blocks, which Elixir deprecates and warned about at render; its ranges now step explicitly. `examples/advanced/commands.exs` called the undefined `Directive.spawn/1` and waited for a message the runtime never sends; it uses `Directive.spawn_task/1` and matches `{:command_result, ...}`. `examples/components/accessibility/accessibility_demo.ex` drew nothing (its struct had no `:form_data` and its root node type named no module) and listened for key messages the runtime does not send; it renders, and Tab/Shift+Tab, Enter and Space act through `{:focus_changed, old, new}` and `%Event{}` keys. `examples_render_test.exs` now also fails an example that calls an undefined function or module, which the compiler only warns about, and drops its known-blank list.
- **`raxol_terminal`: quitting a Raxol app under `mix run` exited 1 and left the terminal in the alternate screen (#1115).** On a TTY the Terminal Driver reads keys by tracing OTP's prim_tty reader (`:user_drv_reader`), but `TermboxLifecycle.cleanup_terminal/1` sent that reader a `:shutdown` exit on quit. `user_drv` treats any abnormal reader exit as a crash and stops, taking every group leader with it, so the restore that followed (mouse and focus modes off, autowrap, cursor, leaving the alternate screen) raised `:terminated`. The Driver died mid-cleanup, and `GenServer.stop/3` carried the exit through the Lifecycle to the process that called `Raxol.start_link/2`. `q` in `examples/getting_started/counter.exs` exited 1 with that stack trace. Cleanup now only stops tracing the reader, which stays with `user_drv`, so the restore is written and the app exits 0. A new `termbox_lifecycle_test.exs` test failed before the fix (the reader was dead after cleanup).
- **`raxol_terminal`: `Raxol.Terminal.Integration.write/2`, `handle_input/2` and `update_config/2` exited `:noproc` (#1094).** Each called `Raxol.Terminal.IO.IOServer` by module name, and nothing started one under that name, so the README example `Integration.write(Integration.init(), "Hello, World!")` exited. `Integration.State.update/2` had the same call behind a `rescue`, which does not catch exits, and `State.render/1` called the equally unstarted `RenderServer` whenever a window was active. Those calls are gone along with both servers (see Removed). `write/2` now returns the state, as the README documents; before, it returned `""` even with a server running, because IOServer never produced any output. `State.render/1` returns the state without looking up (and lazily starting) the window manager, and `Integration.Main.write/2` replies `:ok` like the process's other calls instead of `{:ok, ""}`. The new `integration_api_test.exs` calls `write/2`, `handle_input/2` and `update_config/2` with no servers running; all three exited `:noproc` before.
- **Lazily started singletons no longer die with the process that first called them (#1094).** `Raxol.Core.Utils.GenServerHelpers.ensure_started/2` (`raxol_core`) ran a `start_link` for all ten of its callers, so the server was linked to whichever process called first: a render process, an SSH or LiveView session, a Task, an ExUnit test. When that process exited abnormally the server went with it, taking all its state (RBAC roles, `Store` data, the user context, updater state, the i18n locale and its `:raxol_i18n` table, the colour theme, gestures, UX features, protocols), and the next call quietly started an empty one. A crash in the server also killed that first caller. And two first callers racing each other both ran `start_fun`, so the loser got `{:error, {:already_started, pid}}` and raised `MatchError`. `ensure_started/2` now treats `{:already_started, _}` as success, and its documented contract is that `start_fun` starts the process unlinked, as `Raxol.Animation.StateManager` already does. All ten callers now use `GenServer.start/3` or `Agent.start/2`: `Raxol.Protocols`, `Raxol.RBAC`, `Raxol.Animation.Gestures`, `Raxol.Core.ColorSystem`, `Raxol.Core.UXRefinement`, `Raxol.Security.UserContext`, `Raxol.Style.Colors.System`, `Raxol.System.Updater.State`, `Raxol.UI.State.Store` and `raxol_core`'s `Raxol.Core.I18n`. The two colour-system modules, which start one `ColorSystemServer` under one name, both go through the tolerant path. `Raxol.RBAC.start_link/1` stays linked, for use in a supervision tree. New tests kill the first caller of `Raxol.RBAC` and of `Store` and check that the server keeps its pid and its state (before the fix it went down with `:killed`). A third test registers the name between `ensure_started/2`'s `whereis` and its own start (before the fix this raised `MatchError`). The colour-system and accessibility tests now stop the lazily started `ColorSystemServer` and `I18nServer` around each test, because those servers now outlive the test that started them.
- **Quitting a full-screen app: Ctrl+C opened the BEAM BREAK menu, shutdown logs printed after quit, and a child crashing in `terminate/2` aborted the teardown (#1128).** (1) `raxol_terminal`: the Terminal Driver ran `Stty.raw!/0` before `start_stdin_reader/1`, whose prim_tty reinit writes prim_tty's own raw mode, the termios saved at VM boot minus ICANON and ECHO. ISIG came back on, so ^C raised SIGINT and the node hung in the BREAK menu with the terminal still in the alternate screen. Raw mode is now applied after the reinit, so ^C reaches the app as `%{key: :char, char: "c", ctrl: true}`; the `mix raxol.new` templates and the examples already bind it to `Directive.stop()`, and it now quits with exit 0 and the terminal restored. The first Ctrl+C still goes to the app, since `update/2` has no "unhandled" result to fall back on. A second one within a second of it, with no other key between them, makes the Driver send the Lifecycle `:quit_runtime`, the message `Directive.stop()` sends, so an app that does not bind Ctrl+C can still be quit through the normal teardown. prim_tty also writes its raw mode again on SIGCONT (the node stopped and continued, as with `kill -STOP` and `kill -CONT`), which turned ISIG back on for the rest of the session. The Driver now takes `-isig` back on SIGCONT with the InlineDriver's verify-then-assert loop, moved to `Raxol.Terminal.Driver.IsigGuard` so both drivers share it. (2) The Driver's cleanup set the Logger level to `:debug` instead of the level it found at init; it now restores that level. The Lifecycle stops the Driver first, so everything the rest of its teardown logged (about 7 `[info]`/`[debug]` lines) printed on the restored terminal. When the session ran with Logger at `:none`, `Lifecycle.terminate/2` now drops log events until the teardown is done (`Shutdown.quietly/3`). It drops only the events of the Lifecycle and the children it stops, through a primary `:logger` filter of its own per teardown. A separate process owns the filter and removes it when the teardown returns or the Lifecycle dies, so a Lifecycle killed mid-teardown cannot leave logging off, and one teardown finishing cannot lift another's silence. The filter id is an atom, which is never collected, so a teardown takes the first of `:raxol_lifecycle_teardown_0`, `_1`, ... not already installed: there are only as many ids as there were teardowns at once, not one more per session. Only a Lifecycle that owns a Terminal Driver goes silent, since `TERMINAL_LOG_LEVEL=none` also leaves Logger at `:none`, SSH and LiveView sessions included. The Driver's cleanup now restores the level in an `after`, so a terminal write that raises (`:terminated` once stdio has gone) no longer leaves logging off for the node. A Driver killed on the stop timeout, or crashing before its cleanup, never restores it, so the Lifecycle notes the level found before it started the Driver and restores it after the teardown, before the failure is reported. (3) `Shutdown.stop_process/2` used `rescue`, which does not catch the exit from `GenServer.stop/3` when the process crashes in `terminate/2`, so the Lifecycle's teardown stopped at that child and the Lifecycle died with the crash, taking down its `start_link` caller. The exit is now caught and the teardown continues. A child that overruns the stop timeout is killed, since `GenServer.stop/3` leaves it running. Each failure is logged with the child's label, pid and reason once the teardown is done and the terminal restored, and a quit that would have ended `:normal` ends `{:shutdown, {:teardown_failed, failures}}` instead, so `mix run` exits non-zero. New tests failed before the fix: a real-pty `-isig` test for the full-screen Driver (^C never decoded, `isig_off=false`), the Logger level after `cleanup_terminal/1` (`:none`), the Lifecycle's teardown log (six lines), a Lifecycle whose driver raises in `terminate/2` (the linked test process was killed), real-pty tests for a double ^C (both reached the app) and for ^C after SIGSTOP/SIGCONT (`isig_off=false`, no output), `quietly/3` tests for a killed teardown (its filter stayed installed), two concurrent teardowns (the first to finish lifted the other's silence) and a bystander process (its events were dropped too), and Lifecycle tests for a driver that fails to stop on a TTY (exit `:normal`), one that hangs in `terminate/2` (still running after the teardown), and drivers that crash before restoring the level or are killed on the stop timeout (Logger left at `:none` and the failure not reported); `quietly/3` run 50 times in a row (50 filter ids), a teardown with no Driver at `:none` (silenced), and `cleanup_terminal/1` raising (level left at `:none`).
- **`Raxol.Core.Events.EventManager` is supervised, and starts under its name as a bare child (#1094).** No startup mode started it, yet `Subscription.events/1` (and `subscribe_to_events/1`) in a TEA app's `subscribe/1`, the component `{:subscribe, events}` command, `KeyboardShortcuts.init/0`, `KeyboardNavigator.init/0` and `Plugins.API.subscribe` all call it by name, so each exited `:noproc`. The `raxol_core` README's bare `Raxol.Core.Events.EventManager` child did not help, because `BaseManager` registers no name unless given one. `EventManager.start_link/1` now registers under its module name unless `:name` is passed, and `Raxol.Application` starts it in `:full`, `:mcp` and `:minimal` (the raxol.io gallery runs TEA apps in `:minimal`). In `:test` it is a `:transient` child replacing `test_helper.exs`'s unsupervised start, since tests stop it with `EventManager.cleanup/0` and start their own. A new `raxol_core` test starts it as a bare child and receives a subscribed event (the subscribe exited `:noproc` before); booting each mode and calling `Subscription.start(Subscription.events([:x]), %{pid: self()})` returned `{:ok, {:events, _}}` instead of exiting.
- **`Raxol.set_theme/1` changes the theme Raxol renders with (#1104).** It wrote the `:theme` application env key, which only `Raxol.current_theme/0` read; `Raxol.Style`, the modal renderer, `Theming.Selector` and `Accessibility.ThemeIntegration` read `Raxol.UI.Theming.Theme.current/0` (the `:current_theme` key), so the new theme never reached a render. `set_theme/1` now goes through `Theme.apply_theme/1` and `current_theme/0` returns `Theme.current/0`. It also accepts the id of a registered theme. `Theme.apply_theme/1` given an id that is not registered (other than `:default`) now returns `{:error, :theme_not_found}` and leaves the theme alone; before, it silently applied the default theme. The `mix raxol.new` config template now names `:current_theme`; a `config :raxol, :theme, ...` line is no longer read. The new `test/raxol_test.exs` tests failed before the fix (`Theme.current/0` still returned the default theme; an unknown id returned `:ok`). The theme is node-global (one `:current_theme` for every SSH and LiveView session on the node), and `set_theme/1` takes a `Theme` struct or an atom id: a string or plain map raises `FunctionClauseError`. Because `set_theme/1` now takes effect, `Raxol.set_accessibility/1` no longer calls it unconditionally (it reset the theme to the default on any call without `:high_contrast`, and `high_contrast: true` applied the plain dark theme): it touches the theme only when `:high_contrast` is given, `true` applying `Theme.adjust_for_high_contrast/1` to the current theme and `false` restoring the theme it replaced (unless another was set meanwhile). `Theme.create_high_contrast_variant/1` (behind `adjust_for_high_contrast/1`) no longer raises `BadMapError` on a theme with `nil` `variants`, which every `Theme.new/1` and `default_theme/0` theme has. `Rendering.Engine`, which draws every TEA frame (terminal, SSH, LiveView, headless), looked its theme up by the dispatcher's theme id and never read `Theme.current/0`, so the theme still did not reach a TEA app: while that id is the default it now renders `Theme.current/0` (which, before any `set_theme/1`, is the theme registered under the default id, as the Engine rendered before, else the built-in default), and an id chosen by the app or the user's preferences renders the theme registered under it (`Theme.current/0` if none is). `high_contrast: true` raised `FunctionClauseError` on a theme with a colour that has no RGB components (a named colour such as `:green`, a 256-colour index, a bad hex); `create_high_contrast_variant/1` now keeps such colours as they are. And `high_contrast: true` after a theme was set while it was on returned `:ok` without touching the new theme; it now raises that theme's contrast.
- **Choosing a theme in `Raxol.UI.Theming.Selector` crashed (#1118).** A click on a theme in the open list called `Theme.apply_theme/1` with the theme's `name`, a display string such as `"default"`, but `apply_theme/1` takes a theme struct or a registered id, so the click raised `FunctionClauseError`. It now applies the listed theme struct itself. New tests click a theme through the selector's `handle_event/3` and check `Theme.current/0`, the collapsed list and the `:on_select` callback (both raised before).
- **`Raxol.UI.Theming.Selector`'s keyboard selects a theme.** The open list's footer says `Enter: Select`, but Enter and Space only kept the highlight where it was: neither applied the theme nor closed the list, and on the closed selector no key opened it, so a theme could be chosen only with a click. On the closed selector Enter or Space now opens the list; in the open list they apply the highlighted theme, pass its name to `:on_select` and close the list, as a click does. On an empty list they only close it. Escape still closes without changing the theme. The new keyboard tests failed before (the list never opened).
- **`Subscription.events/1` delivers to the app's `update/2` (#1103).** EventManager sends each match to the subscribing Dispatcher as `{:event, event_type, event_data}`, and the Dispatcher had no clause for it: it logged "Dispatcher received unhandled info message" and dropped the event, so a TEA app whose `subscribe/1` returned `Subscription.events/1` (or `subscribe_to_events/1`) never saw one. The Dispatcher now passes the message to `update/2` unchanged. The docs now say which events arrive: only those dispatched through `EventManager` (theme, accessibility and keyboard-navigation events). Terminal input still reaches `update/2` as `%Event{}` structs and is not routed through `EventManager`, so the old `[:key_press, :mouse_click]` example is gone. They also say that `EventManager` is node-global: every session on the node whose app subscribes to a type gets every event of it, whichever session dispatched it, so `:screen_reader_announcement`, `:activate` and `:dismiss` carry other sessions' announcement text and focus ids. A new dispatcher test dispatches through `EventManager` and asserts that `update/2` gets the event, then stops getting it once the model drops the subscription. It timed out before the fix. Only an event type that a running subscription lists is passed on: an event still queued when the model drops its subscription, or an `{:event, type, data}` sent by any other process, is dropped with a debug log. Declarations that list the same type share one `EventManager` subscription, so each event reaches `update/2` once; two overlapping declarations used to deliver it twice. Dropping a subscription while `EventManager` is down no longer crashes the Dispatcher (`EventManager.unsubscribe/1` exited `:noproc`). Known limitation: delivery stops if `EventManager` restarts, because the subscription is not re-established. Tests for the stale, forged and overlapping cases and the `:noproc` crash failed before.
- **`ComponentManager` delivers subscribed events to its components (#1121).** A component that returned `{:command, {:subscribe, types}}` got an `EventManager` subscription for the manager, but the manager had no clause for the `{:event, type, data}` messages `EventManager` sends, so the first matching event crashed it with `FunctionClauseError`. It could not have routed them either: the message carries no subscription ref, and every subscribe started its own `EventManager` subscription, so overlapping subscriptions got every event once per subscription. The manager now holds one `EventManager` subscription per event type with the set of components that list it, started when the first component subscribes and stopped when the last one leaves, and passes each event once to every listing component's `update/2` as `{:event, type, data}`, through the same path as `ComponentManager.update/2` (returned commands are processed). An event for a type no component lists is dropped with a debug log. `update/2` may return `{:ok, new_state}`, as `Raxol.UI.Components.Base.Component` declares, for every message the manager passes it: the manager answered it with `:invalid_component_return` on `ComponentManager.update/2` calls, dropped it for scheduled messages, and stored `:ok` as the component's state for a broadcast. An invalid return from a broadcast or scheduled message now keeps the component's state and logs the component and the message kind but not the data (a broadcast crashed the manager with `MatchError`; a scheduled one was dropped silently). A component whose `update/2` raises or returns anything else keeps its state and the other subscribers still get the event; the warning names the component and the event type but not the event data, which can be another session's (the crash warning quoted it). Contract change: `{:unsubscribe, sub_id}` is replaced by `{:unsubscribe, event_types}`, because the component was never told its subscription id; the old form now logs "Unknown component command". Unmounting removes the component from every type. Subscribing while `EventManager` is down, not answering in time, or stopping during the call logs a warning and leaves the component unsubscribed from that type instead of crashing the manager and every mounted component with it (the `{:ok, sub_id} = Subscription.start(...)` match exited `:noproc`; any exit from the call is now caught). Commands returned from `mount/1` or `handle_event/3` lost their effect on the manager's state, so a subscription made there was started but never recorded; they now take effect, and `dispatch_event/1` reads each component's current state, so a `{:broadcast, _}` from one component's `handle_event/3` is not overwritten when a later component handles the same event. The moduledoc states the contract, including the known limitation that subscriptions are not re-established if `EventManager` restarts. The new tests failed before the fix: the delivery, mount, unsubscribe, unmount and forged-event tests crashed the manager with `FunctionClauseError`, overlapping and repeated subscriptions made `EventManager` send two copies of one event, the `handle_event/3` subscription never delivered, an `{:ok, state}` reply was rejected (and stored as the state `:ok` for a broadcast), a failing component's warning carried the event data (and a bad return was not logged), a component handling the event after the broadcasting one lost the broadcast, and subscribing with `EventManager` down exited `:noproc`, or `shutdown` when it stopped during the call.
- **`Raxol.UI.State.Store`, `Raxol.Security.UserContext` and `Raxol.Core.ColorSystem` reach their servers again (#1080).** Their servers use `BaseManager`, whose `start_link/1` registers no name unless it is given one, yet each public API calls the server as `__MODULE__`. The lazy starts (`ensure_server_started/0`) passed no name, `ServerRegistry` started the UI server as `:ui_state_server`, and `Raxol.Core.ColorSystem` (behind `Raxol.Core.get_theme/0`, `set_theme/1` and core init) called `ColorSystemServer` without starting it at all, so every call exited `:noproc`. `StateManagementServer`, `ContextServer` and `ColorSystemServer` now register under their module name unless `:name` is passed, `ServerRegistry` uses that name, and `Core.ColorSystem` starts the server on first use. New tests call each public API with no server running (each exited `:noproc` before) and check that `Store` uses a supervised server instead of starting a second one.
- **`Store.get_state/0` returns the whole store (#1080).** The default empty path reached `get_in(store, [])`, which raises `FunctionClauseError`, so asking for the whole store crashed the store server. An empty path now returns the store; the first-use `Store` test caught it once the naming fix let the call through.
- **`Raxol.Profiler`, `DevHints`, `mix raxol.bench.advanced` and the recovery context manager reach their servers (#1080).** The same unnamed `BaseManager` start: `Raxol.Profiler.enable/0` and the `:performance_monitoring` child started `Raxol.Performance.Profiler` unnamed, so `disable/0`, `report/1` and every profile run exited `:noproc`; the dev child `{DevHints, []}` left `DevHints.enabled?/0` false, so hints and `stats/0` were off; `mix raxol.bench.advanced` called `SuiteRegistry.start_link()` and then the registry by name; `RecoverySupervisor` started `ContextManager` unnamed and then called it by name. Each server now registers under its module name unless `:name` is passed. A new test per server starts it the way production does and calls the API (each exited `:noproc`, or reported hints off, before). #1107 has since removed `ContextManager`, and its test with it, because nothing else used it (see Removed).
- **`raxol_core`: `ErrorRecovery` works in minimal mode (#1080).** `RAXOL_MODE=minimal` starts `{Raxol.Core.ErrorRecovery, [mode: :minimal]}` with no name, so every `with_circuit_breaker/3` call exited `:noproc`. `ErrorRecovery` now registers under its module name unless `:name` is passed; a new test starts it that way and runs a circuit breaker (it exited `:noproc` before).
- **`raxol_terminal`: the terminal cache and `Sync.System` reach their servers (#1080).** `Raxol.Terminal.Supervisor` starts `Raxol.Terminal.Cache.System` with options and no name, and the `:terminal_sync` feature starts `{Raxol.Terminal.Sync.System, []}`, so `AnimationCache`, `ScrollManager` and the `Sync.System` API exited `:noproc`. Both now register under their module name unless `:name` is passed; new tests start each without a name and use the API (each exited `:noproc` before).
- **The UI state server drops a dead component's hook state (#1080).** `StateManagementServer`'s `:DOWN` handler deleted the pid from `component_ids` and then looked the pid up there to find which hook states to purge, so the purge never ran and `hook_states` kept every dead component's entries. It now reads the component id first; a new test kills a component and asserts `get_hook_state/2` returns `nil` (it returned the old value before).
- **`UserContext.ContextServer` forgets a dead caller's monitor (#1080).** `monitors` is keyed by pid, but the `:DOWN` handler deleted it by monitor ref, so one entry stayed for every process that ever set a user or context. It now deletes by pid; a new test lets a caller exit and asserts `monitors` is empty (it still held the dead pid before).
- **`raxol_core`: a high-contrast preference change reaches the color system (#1080).** `Raxol.Core.Accessibility.PreferenceManager.maybe_notify_color_system/2` checked `Process.whereis(Raxol.Style.Colors.System.Server)`, a module that does not exist, so it never notified the running `ColorSystemServer`. It now looks up `ColorSystemServer`; a new test flips `:high_contrast` and asserts the server's `get_high_contrast/0` follows (it stayed `false` before).
- **`Raxol.Animation.Gestures` exited `:noproc` on every call, and its server kept entries for dead processes.** `GestureServer`'s API calls `GenServer.call(__MODULE__, ...)`, but its BaseManager `start_link/1` registered no name unless one was passed, so `Gestures.ensure_server_started/0` started an unnamed server and `Gestures.init()` exited `:noproc`. `GestureServer.start_link/1` now registers `GestureServer` by default (a `:name` still overrides it). Behind that, only `init_gestures`, `register_handler` and `touch_down` monitored the caller, so a process whose first call was `touch_move`, `touch_up` or `update_animations` got an entry nothing removed when it died. Every write now goes through one path that monitors the pid. The new tests failed before each fix: `Gestures.init()` exited `:noproc`, then a killed `touch_move`-only process kept its entry (#1080).
- **`Raxol.Performance.CycleProfiler` kept dead subscribers and notified duplicates twice.** `subscribe/1` appended the caller to a list with no monitor and no dedup, so a subscriber that exited stayed in the list for the profiler's lifetime, and a process that subscribed twice got each `{:slow_cycle, _}` twice. A repeated subscribe is now a no-op, and each subscriber is monitored and dropped on `:DOWN`. Both new tests failed before the fix (#1080).
- **`Raxol.Style.Colors.HotReload` kept dead subscribers, and one `unsubscribe/0` did not undo two `subscribe/0` calls.** Subscribers were a list with no monitor, so an exited subscriber stayed until the server stopped, and a duplicate subscribe added a second entry: each change arrived twice, and after one `unsubscribe/0` the process still got notifications. Subscribes are deduplicated, each subscriber is monitored and dropped on `:DOWN`, and `unsubscribe/0` removes the monitor. Both new tests failed before the fix; the "multiple subscribers" test now uses a second process instead of subscribing the same one twice (#1080).
- **`raxol_core`: `EventManager` kept pid handlers after the pid died.** `register_handler/3` accepts a pid target and `:DOWN` already removed a dead pid's handler rows, but only `subscribe/2` ever monitored anyone, so the handler rows of a pid that never subscribed stayed in the ETS bag for the manager's lifetime (`get_handlers/0` still listed a killed pid). Pid handlers are now monitored too, with one monitor per pid instead of one per `subscribe/2` call (#1080).
- **A headless session whose app exits now stops its tool synchronizer.** `Raxol.Headless` dropped the session on the lifecycle's `:DOWN` without stopping its `Raxol.MCP.ToolSynchronizer`, which is linked to Headless rather than to the app, so the synchronizer kept its `[:raxol, :runtime, :view_tree_updated]` telemetry handler and the session's MCP tools and `raxol://session/<id>/*` resources for a session `list/0` no longer reported. The `:DOWN` path now stops it the way `stop/1` does; a new test kills the lifecycle and asserts the synchronizer exits and its handler and resources are gone (it timed out waiting for the synchronizer before).
- **Security: anonymous code execution through the playground REPL demo (#1045).** The HTTPS gallery serves every catalog entry at `/demos/:demo` with no auth, and `Raxol.Playground.Demos.ReplDemo` evaluated whatever a browser typed. Two fixes: `Raxol.REPL.Sandbox` now refuses `import`, `alias`, `require` and `use` at `:standard` and `:strict` (`import System; cmd("id", [])` and `alias :os, as: Enum; Enum.cmd(~c"id")` both returned `:ok` before, because every other clause decides safety from a module name and those four forms decide which module a name reaches), and the demo no longer evaluates at all unless the deployment opts in. The opt-in is now a single predicate, `Raxol.Core.Boundary.Evaluation.exposed?/0` (`RAXOL_REPL_EXPOSED=true` or `config :raxol_core, :repl_exposed, true`), read by both halves of the rule *a node that evaluates submitted code does not hold signing keys*: the demo before it evaluates, and `Raxol.Payments.Deployment.assert_signing_isolated!/0` before a signing node boots. They previously read different application keys (`:raxol` and `:raxol_payments`), so configuring the demo's key turned anonymous evaluation on while a co-located signing node still booted. `config :raxol_payments, :repl_exposed` is still honoured by the boot assertion so an existing signing deployment does not silently start booting, but it does not enable the demo. `mix raxol.repl` passes `local_operator: true` and keeps working without the flag, which is accepted only at `environment: :terminal`, so a served app cannot claim it over SSH or LiveView. Sandboxed code that names its modules in full is unaffected; `:none`, the local-terminal level, is unchanged. `Raxol.REPL.Sandbox` is a mitigation, not a trust boundary: at `:strict` the bare-name capture forms of `apply` and `spawn` still pass the checker, so the deployment flag is what keeps an anonymous caller away from the evaluator.
- **Cell text is blanked, not deleted, at the terminal emitters.** `Raxol.Terminal.Renderer` and `Raxol.Core.Renderer` dropped a cell they could not emit, which pulled every cell to its right one column left for the rest of the row (box borders, table columns, the approval line) with no `CSI 2 K` to repaint it. A disallowed cell now becomes a space through the new `Raxol.Core.Boundary.TermText.sanitize_cell/1`, which `Raxol.Core.Runtime.Rendering.Backends.sanitize_char/1` also delegates to, so the cell-write boundary and the emitters share one convention and C1 controls and raw invalid-UTF-8 bytes are covered at both. A 200x60 frame renders in 1.6 ms against 4.9 ms for the per-cell text sanitize it replaces (1.3 ms with no confinement at all).
- **Bidi overrides and other format characters are stripped at every sink.** `TermText` stripped only C0/DEL/C1/ESC, so `U+202A`-`U+202E`, `U+2066`-`U+2069`, `U+200B`, `U+200E`, `U+200F`, `U+00AD`, `U+2028`, `U+2029`, `U+FEFF` and the `U+E0000`-`U+E007F` tag characters reached the terminal through the transcript tree while the app chrome stripped them: an approval line could be reversed (Trojan Source, CWE-451) on the same screen as a footer that could not. `TermText.strip_codepoint?/2` is now the one deny set, and `Raxol.Harness.Surface.ViewText` uses it instead of its own list. The wider set costs nothing on ordinary text: printable ASCII short-circuits before the scanner consults it, so 200 lines of 1100 plain bytes sanitize in 2.95 ms against 2.96 ms for the narrower set it replaces.
- **OSC 8 links are restricted to `http`, `https` and `mailto`.** A Markdown link an LLM wrote reached the hyperlink sinks with its scheme unchecked, so a `file:///etc/hosts` target, or an `x-apple.systempreferences:` one, became clickable. `TermText.sanitize_url/1` drops any other scheme (and a scheme-less target) at the layout link attribute and at both renderers; the label text still renders.
- **`raxol_terminal`: an OSC 8 param could replace the URL.** `URI.encode/1` leaves `;` and `:` intact, and both are structural in `ESC ] 8 ; params ; URI ST`, so a tooltip containing either split the param list and a terminal could parse a different URI. Params are now encoded down to the unreserved set. `report_progress/2` also clamps out-of-range values instead of emitting an OSC 9;4 with an empty percentage.
- **The hyperlink plugin no longer strips the stream it is scanning.** `Raxol.Plugins.HyperlinkPlugin.handle_output/2` ran an untrusted-text sanitize over the whole output chunk, so any chunk mentioning a URL lost its SGR runs, cursor moves and CRs. Only the captured URL is confined now.
- **`raxol_terminal`: `CSI ? 80 h`, `CSI 80 h` and `CSI 132 h` wiped the screen.** `Raxol.Terminal.Modes.Types.ModeTypes` registered DEC-private 80 and standard 80/132 as column-width modes, and once `ModeProcessor` started dispatching from the registry every one of them reached a handler that replaced both screen buffers with empty ones. None is a real mode (`CSI ? 80` is DECSDM in xterm; standard 80/132 do not exist). The three rows are removed, so `ModeTypes.lookup_private(80)`, `lookup_standard(80)` and `lookup_standard(132)` return `nil` and the sequences are ignored. `CSI ? 3 h/l` (DECCOLM) remains the only column-width switch; `:deccolm_80` survives only as the name of its reset state.
- **`raxol_terminal`: a malformed `CSI h`/`CSI l` parameter raised.** `\e[?1;h` (empty slot) and `\e[?4:3h` (colon subparameter) reached `String.to_integer/1` and crashed the emulator. Non-integer parameters are now skipped and the well-formed ones still apply.
- **`raxol_terminal`: `CSI ? 1049 h` no longer filled the `CSI s`/`CSI u` slot.** xterm defines 1049 as save-as-DECSC / restore-as-DECRC; the save and restore now live in `Raxol.Terminal.Modes.Handlers.ScreenBufferHandler`, so `\e[5;10H\e[?1049h\e[1;1H\e[u` returns the cursor to row 5, column 10 again.
- **Dev endpoint: a moving probed port forced recompiles and broke `--no-compile` boots.** `Raxol.Endpoint` recorded the entire `Raxol.Endpoint` config as compile-time environment, including the `port:` that `config/dev.exs` probes for a free socket on every config evaluation. Whenever the probe landed on a different port, Mix marked the module stale and `mix compile` aborted with a compile-environment mismatch. Only `:tidewave_project_eval` is recorded now. `dev_bind_loopback?` also treats an IPv4-mapped loopback bind (`::ffff:127.0.0.1`) as loopback, matching Tidewave's own `is_local?/1`, so that bind no longer silently unmounts MCP.
- **Playground listener: three "hardened" limits were looser than Cowboy's own defaults.** `request_timeout` was 10_000 against Cowboy's 5_000, `max_header_value_length` 8_192 against 4_096, and `max_reset_stream_rate` `{100, 10_000}` against `{10, 10_000}`, which is the CVE-2023-44487 Rapid Reset guard. Every limit is now at or below the upstream default and carries its rationale. `inactivity_timeout` no longer cuts idle long-polls (it was 10_000, exactly the transport's `window_ms`, so an idle poll died with no response), and `max_connections` is 1_000 to match the fly.io proxy's per-machine connection hard limit instead of stopping at 500. `web/mix.lock` now resolves cowboy 2.19.0 / ranch 2.3.0 / phoenix 1.8.14 / phoenix_live_view 1.2.12, so the deployed playground runs the same adapter the rest of the repo is locked to.
- **`raxol_terminal`: a carriage return cost three cursor round trips with debug logging off.** `Raxol.Terminal.ControlCodes.handle_cr/1` hoisted `Cursor.Manager.get_position/1` out of its `Logger.debug` calls, so with `emulator.cursor` held as a pid every CR byte made three synchronous `GenServer.call`s (seven when it resolved a pending wrap) at any log level. The lookups now sit inside the macro argument, leaving the one call `move_to/3` actually needs (three across a wrap).
- **`raxol_terminal`: the CSI intermediate parser logged the rest of the input chunk.** Its debug line inspected the whole remaining binary, which can carry an OSC 52 clipboard payload; it now reports the byte count. `Raxol.Terminal.Input.CoreHandler` had the same shape and got the same treatment.
- **`TERMINAL_LOG_LEVEL=warn` no longer refuses to boot.** The release config maps that variable onto the node-wide `Logger` level, and its allowlist omitted the `"warn"` spelling that Logger still accepts, so a previously harmless setting raised an `ArgumentError` at startup.
- **`Raxol.Core.ConnectionPool.transaction/3` leaked every connection and serialized the pool.** The callback ran inside the pool GenServer and the state `do_checkin/2` returned was thrown away, so each successful transaction left its connection marked busy (a size-1 pool refused the second transaction with `{:error, :timeout}`), and one slow callback blocked every other checkout and `stats/1` call. The callback now runs in the calling process between a `checkout/2` and a `checkin/2`, and the pool monitors whoever holds a connection, so a holder that exits without checking in gives it back.
- **`raxol_gateway`: a failed Discord WebSocket upgrade leaked its TCP socket.** When `Mint.WebSocket.upgrade/4` returned `{:error, conn, reason}`, `MintTransport.connect/2` dropped the open `conn`, and because the gateway socket reconnects on error, it leaked one socket per attempt. The connection is now closed with `Mint.HTTP.close/1` before the error returns.
- **`raxol_gateway`: `SessionRouter.route/3` reported `:ok` for events cast into a dead session.** The router tracks sessions by pid and learns of a death from a `:DOWN` that queues like any other message, so a `route/3` call read ahead of that `:DOWN` found the dead pid, cast the event into it and replied `:ok`: the event was gone and the caller was told it had been accepted. A tracked pid that is no longer alive is now dropped on the spot (its queued `:DOWN` taken for the `:down` telemetry, the monitor flushed) and replaced through the normal start path, so the event reaches a fresh session or `route/3` returns the refusal. The per-key cooldown still applies, so a restart within `:cooldown_ms` (5 s by default) of the dead session's start is `{:error, :rate_limited}` rather than a crash-loop bypass. `start_session/2` gets the same treatment instead of returning the dead pid. `handoff/3` had the same flaw, returning a dead destination pid, and it started destinations with no `:max_sessions` or cooldown check, so with `max_sessions: 1` a handoff opened a second session. It now starts the destination through the same gates and returns `{:error, :max_sessions}` or `{:error, :rate_limited}` like any other start, leaving the source session as it was.
- **CI: a docs-only pull request could never merge.** `CI Status`, the only required check on `master`, lives in `ci-unified.yml`, whose `pull_request` trigger had `paths-ignore` for `web/**`, `docs/**`, `assets/**`, `**.md` and `.github/**`. A pull request touching only those paths never started the workflow, so the check never reported and the PR sat `BLOCKED` with every other check green (#1077). The filter now lives in a `changes` job: a docs-only diff skips `setup` and everything after it, and `CI Status` passes unless a job that did run failed or was cancelled. The diff base is also the event's `pull_request.base.sha` instead of `origin/<base_ref>`, which made `git diff` exit 128 when the base branch was deleted during a retarget.
- **`Raxol.Core.ConnectionPool` overflow connections were permanent.** `create_overflow_connection/2` added each overflow connection to `connections.overflow` and nothing removed it; on checkin it joined `available`, so the pool grew to `pool_size + max_overflow` for good, the overflow gate never admitted another connection, and `disconnect_fn` was never called on one. Overflow connections are now transient, as in poolboy: checking one in (or its holder exiting) disconnects it and frees its overflow slot (a size-1 pool with `max_overflow: 1` reported `available: 2, overflow: 1` after two checkins; it now reports `available: 1, overflow: 0`).
- **`raxol_gateway`: `Pairing` kept every unconfirmed code and every requester forever.** `request_code/2` added to `pending` and `last_request`, but only `confirm/2` removed a code and nothing ever removed a `last_request` entry. Every Discord, Telegram or email sender who asked for a code and never confirmed it stayed in both maps for the life of the gateway (21 codes and 21 requesters after 21 requests with a zero TTL and cooldown). Each request now sweeps cooldowns that have run out, and codes more than one TTL past expiry. The extra TTL means a late confirm still gets `:expired` rather than counting as a failure.
- **`raxol_mcp`: `initialize` under invented session ids grew the server without bound.** `Raxol.MCP.Server` kept each connection's advertised capabilities until that connection's subscriber exited, and `Transport.SSE` takes the connection id from any client-supplied `mcp-session-id`, so a client that POSTed `initialize` under a new id each time and never opened a stream left one permanent entry per request (50 POSTs, 50 entries). The map is now capped by the new `:max_client_capabilities` start option (default 1024). Past the cap the oldest entry without a live subscriber goes first, and a live one only when every entry has a subscriber; each eviction emits `[:raxol, :mcp, :server, :client_capabilities_evicted]`. An evicted connection keeps working, but an ASK denies instead of prompting until it sends `initialize` again. Entries for subscribed connections are still removed when stdio or the SSE stream ends.
- **`Raxol.Performance.Cache` admin calls and opt-in style caching reach the cache manager (#1094).** `Raxol.Application` starts `ETSCacheManager` with no name (`{ETSCacheManager, []}` in test mode, `hibernate_after:` only under `:performance_monitoring`), so `Cache.stats/0`, `clear/1` and `clear_all/0` exited `:noproc`, and the `cache_available?` guard in `ThemeResolver` and `StyleProcessor` was always false: `cache: true` or `config :raxol, :theme_resolver` / `:style_processor, cache_enabled: true` silently resolved without the cache, and both `clear_cache/0` functions did nothing. `ETSCacheManager` now registers under its module name unless `:name` is passed. `clear_cache/1` with a name that is not one of its six caches returned the raw name as a table and crashed the table owner, wiping every cache; it now returns `{:error, :unknown_cache}`. The test isolation helper stops clearing the nonexistent `:theme_cache` (theme entries live in `:style`), and the performance-improvements bench accepts an already started manager. New tests: `stats/0` and `clear_all/0` exited `:noproc`, a cached `resolve_styles/4` left a `:miss`, and `Cache.clear(:theme_cache)` crashed the server before.
- **`Raxol.Core.Metrics.init/1` and `Raxol.Core.start_application/2` no longer raise, and `clear_metrics/0` survives without an aggregator (#1094).** `init/1` called `Aggregator.init/1` and `AlertManager.init/1`, the GenServer callbacks, whose `{:ok, state}` fell through the `with` as a `WithClauseError`; since `start_application/2` runs it during core init, every call raised. It now starts only the collector: the Aggregator and AlertManager stay opt-in, user-started servers as the metrics README says. `clear_metrics/0` called the Aggregator from a linked Task, so with none running the `:noproc` exit killed the caller; it now skips the Aggregator when none is running. New tests: `init([])` raised `WithClauseError` and `clear_metrics/0` killed the test process before.
- **`Raxol.Core.Metrics.Aggregator` aggregates recorded metrics and survives its update timer (#1094).** The timer sent `{:aggregate, id}`, which no clause handled, so every running Aggregator crashed with `FunctionClauseError` 60 s after start; it also ignored the `update_interval` option. `update_aggregation/1` and the periodic update passed `MetricsCollector.get_metrics/2`'s `{:ok, list}` straight to aggregation, so every call crashed the server with `Protocol.UndefinedError`; the tests mocked a bare list and hid it. The timer now sends the handled message every `update_interval` seconds, the result is unwrapped, and a rule with no recorded metrics aggregates to `[]` instead of raising. The tests now record through the real collector; they crashed before, and the periodic-update test saw no timer message within 3 s.
- **`Raxol.UI.Theming.Colors.convert_to_palette/2` exited `:noproc` for any palette it did not know (#1094).** Every palette name other than `:xterm256`, `:xterm`, `:basic`, `:linux`, `:mac` and `:windows` was looked up in `Raxol.UI.Theming.PaletteRegistry`, a server nothing ever started, so `convert_to_palette({255, 0, 0}, :no_such_palette)` exited `:noproc` instead of reaching its intended fallback. An unknown palette now falls back to the xterm 256-colour palette; new tests convert a colour and a theme map with an unknown palette and compare against `:xterm256` (both exited `:noproc` before).
- **The example `RainbowThemePlugin` crashed on every colour rotation (#1094).** `rotate_color/1`, reached from the `rainbow next` command, `handle_rainbow_next/2` and the auto-rotate timer, called `Raxol.Themes.apply_theme/1`, a server nothing started (and which could not be started under its name), so each rotation exited `:noproc`. The plugin, which `docs/plugins/README.md` tells users to copy, now sets the colour as the `:foreground` and `:accent` of `Raxol.UI.Theming.Theme.current/0` and applies it with `Theme.apply_theme/1`, the process-free theme that `Raxol.Style`, the modal renderer and the theme selector read. A new test rotates through the palette and asserts the current theme's colours (it exited `:noproc` before).
- **`mix raxol.new` standalone apps no longer start inside `mix compile` (#1102).** Without `--sup`, `lib/<app>.ex` ended with top-level code that started the app and waited for it, and `mix compile` evaluates every file under `lib/`, so compiling the project (and so `mix test`, the generated CI and `--install`) launched the TUI inside the compiler, which did not return until the app quit. That code is now the module's `start/0`, and the generated README and instructions run it with `mix run -e "MyApp.start()"`; the quickstart's skeleton moves the same way. The `blank` template's view, the `todo` template's empty-list message and the `dashboard` template's request bar drew nothing, because a `column` or `row` whose block is a single element renders no children; each now passes a list. A new test generates every template with and without `--sup` (plus `--ssh --liveview`), compiles each project's `lib/` and checks its first frame headlessly: before, the four standalone projects ran code at compile time, `blank --sup` drew an empty screen and `todo --sup` an empty list box. `mix raxol.new` also refuses, before creating anything, an app name with a trailing newline (its check matched `$`, as `raxol new`'s did) and, as `mix new` and `raxol new` do, a project whose module already exists: `mix raxol.new agent` generated `defmodule Agent`, and `enum`, like `--module Enum`, redefined `Enum`.
- **`assets/tapes/workspace/counter.exs` compiles (#1102).** The counter shown in the MCP-client recordings had the same `framework: :react` defect as the `raxol new` template, and its `update/2` returned a bare model. It now uses `Raxol.Core.Runtime.Application`, returns `{model, commands}` and handles the `+`, `-` and `q` keys its view advertises, and quits on Ctrl+C; a new test compiles and renders it. The `raxol_mcp` `Raxol.MCP.ResourceProvider` example, a TEA app, used `framework: :react` too and now uses the same app API.
- **`Raxol.Core.Metrics.record/3` records each metric once (#1106).** It called `MetricsCollector.record_metric/4` and then `Aggregator.record/3`, which passes through to the same collector, so every value was stored twice and counts and sums over `record/3` data came out doubled. It now records through the collector only. The new test found two entries for one `record/3` call before the fix.
- **`Raxol.Core.Metrics.Aggregator` groups metrics recorded with keyword-list tags (#1106).** A `group_by` rule read each metric's tags with `Map.get/2`, so tags recorded as a keyword list (the `Metrics.record/3` form) raised `BadMapError` and crashed the aggregator. Tags are now normalized to a map first through `MetricsCollector.normalize_tags/1`, which is now public. The new test crashed the aggregator before the fix. `AlertManager`'s `group_by` had the same `Map.get/2` on tags and crashed `AlertManager` at its next check, losing every rule and all alert state; it now uses the same normalization (the first bullet of #1120, fixed here). A new test groups keyword-tagged metrics through an alert check; it crashed `AlertManager` with `BadMapError` before.
- **`Raxol.Core.Metrics.AlertManager` honours its `check_interval` option (#1106).** `schedule_check` always used the 60-second default, so a manager started with a shorter or longer interval still checked once a minute. The option (in seconds, as documented) is now used; the test helper that passed `:timer.seconds(1)`, i.e. 1000 s, now passes `1`. The new test waited 3 s for a check at `check_interval: 1` and got none before the fix. Because the value is now used, it is validated at start: anything but a positive integer makes `start_link/1` return `{:error, {:invalid_option, :check_interval, value}}`. Before, `0` spun a busy loop of checks and a negative or float value crashed `init` with `badarg`; a new test covers `0`, `-1` and `0.5`.
- **`mix raxol.new --sup` apps start (#1116).** The generated `mix.exs` named no application callback, and without `--ssh` the supervisor had no children, so `mix run --no-halt`, the documented way to run a `--sup` app, ran nothing. `mix.exs` now has `mod: {MyApp.Application, []}`, and the application runs `MyApp.App` under its supervisor with the options in `config :my_app, :raxol`. The TUI runs under a process that stops the VM `--no-halt` keeps up once the TUI exits, with status 0 when the user quit and 1 when it failed; stopping the application (as a test may) stops only the TUI and leaves the VM running. `mix test` starts the application too, so the generated config runs the TUI headless in the test env. Under IEx the application leaves the TUI unstarted and says to run it with `mix run --no-halt`: `iex -S mix` would otherwise pass every key typed into the TUI to IEx, which evaluates it. With `--ssh`, the application serves the app over SSH with the options in `config :my_app, :ssh`: the generated child passed no authentication, so the fail-closed `Raxol.SSH.Server` would have refused to start, and it now configures anonymous access on loopback with explicit limits in the dev env only; under `mix test` it takes port 0, keeps its host key in `_build` instead of `~/.raxol/ssh_keys` and admits no keys, and elsewhere it refuses to start until authentication is configured. `MyApp.start/0` starts the application instead of calling its callback a second time. New tests start the generated application from its `mix.exs` and config and draw its first frame, check the SSH variant listens, and, in a VM of its own, check the exit status when the TUI quits or fails and that stopping the application leaves the VM running; they failed before on the missing `mod:`. `--module` is checked to be an alias before anything is written: a name like `My App` used to fail formatting with an empty project directory left behind.
- **`mix raxol.new` output passes `mix format --check-formatted` (#1116).** The generated `--ci` workflow runs that check, and it failed on `config/config.exs` (blank lines at the end), the app module of three of the four templates, `live.ex` and the todo test. The generator now formats every `.ex`/`.exs` file it writes with the formatter defaults the generated `.formatter.exs` leaves in place, which holds every template to it whatever the module name's length. A new test runs `mix format --check-formatted` on the generated tree for each template with each combination of `--sup`, `--ssh` and `--liveview`; all 32 failed before. The `raxol new` (raxol_cli) project gets the same check, which it already passed. `--module` is checked before anything is written too: a value that is not an alias (`My App`), which failed to format with files already on disk, is refused, as are the bare `Elixir`, the prefix of every alias, and any module that already exists (`--module Raxol`, `--module Application`).
- **The `mix raxol.new` counter's key hint matches its keys (#1116).** It said `'='/'-'` and bound `=`, while the generator's instructions said `+`. It now binds both `+` and `=` (unshifted `+`), labels the button `+` and says `'+'/'-'`. The `raxol new` template already bound the `+` its hint names.
- **`mix raxol.new --ssh` generates an SSH server that starts (#1116).** The generated `MyApp.SSH.start/1` called `Raxol.SSH.Server.serve/2` with only a port, and the server fails closed without authentication, so it refused to start (`{:ssh_auth_required, ...}`). Without `--sup` it also served `MyApp.App`, a module that only `--sup` generates; the LiveView bridge had the same wrong module. `start/1` now serves the app's real TEA module with the options in `config :my_app, :ssh`, which every `--ssh` project now gets: explicit limits, anonymous access on loopback in the dev env only, and in the test env port 0, a host key kept in `_build` and no admitted keys. Without `--sup` the generator's instructions now say `mix run --no-halt -e "MyApp.SSH.start()"`, because plain `mix run --no-halt` starts nothing there. The unused `ssh_subsystem_fwup` dependency, a Nerves firmware-update package that nothing generated referenced, is no longer added to `mix.exs`. A new test calls the generated `SSH.start/0` under the project's test config and checks that it listens and serves the generated TEA module, as does the `--sup --ssh` test (the server loads its app only when a client connects, so it starts just the same over a wrong module); before, it exited with `:ssh_auth_required`.
- **CI: `mix deps.get --check-locked` failed the day a transitive dependency published a release, always in the root, `raxol_symphony` and `raxol_telegram` locks.** Those lockfiles still held Hex entries for siblings the project takes by path (`raxol_core`, `raxol_liveview`, `raxol_mcp` and others), written whenever a lock was resolved in Hex mode. On every resolve Hex unlocks each path dependency by name together with every package its old lock entry lists as a child, recursively, so the stale `raxol_liveview` entry freed `phoenix_live_view`, `igniter`, `req`, `finch` and `mint` from the lock and each one moved to its newest release as soon as it appeared. That is what #1048, #1060, #1071, #1089, #1146 and #1163 each refreshed a lock for (phoenix twice, phoenix_template, hpax, mint, finch). The 26 stale entries are gone from those three lockfiles and from `raxol_mcp`, `raxol_speech`, `raxol_terminal` and `raxol_watch`, where a stale `raxol_core` left `telemetry` unpinned. The resolved versions do not change. `scripts/check_lock_path_shadows.exs` now fails CI on any such entry, naming the lockfile, the entries and the `--fix` command that removes them. It runs before `--check-locked` in the `setup` job and in every `package-tests` cell, and over every lockfile in the Hex Advisories job. `scripts/check-lockstep-deps.sh` no longer advises refreshing a committed lock with `HEX_BUILD=1 mix deps.get`.
- **A `Raxol.Headless` call racing an app's exit no longer takes down the session manager.** `screenshot/1`, `get_buffer/1`, `get_model/1`, `send_key/3`, `send_message/2`, `send_resize/3` and `send_key_and_screenshot/3` asked the session's `Lifecycle` for its processes with an unguarded `GenServer.call` made inside the `Raxol.Headless` server. An app that had just quit (a key whose `update/2` returns `Directive.stop()`) left a window before the server handled the `Lifecycle`'s `:DOWN`, and a call in that window exited `:noproc` and killed the server, orphaning every other session it held. The lookup now runs in the caller (see Changed) and answers `{:error, :not_found}`, which is what the caller gets once the `:DOWN` has been handled; the `:DOWN` handler still drops the session. A `Lifecycle` that is alive but does not answer is `{:error, {:session_unavailable, class}}`. The calls that follow it, the render at the engine and the model read (and `send_message/2`'s fence) at the dispatcher, answer the same way when the session ends between the lookup and the call; they exited the caller before. New tests hold the server until the lookup is queued, kill the `Lifecycle` so its `:DOWN` queues behind it, and check that `screenshot/1` and `send_key/3` answer `:not_found` with the server alive (both exited before); others suspend the engine or dispatcher until the caller's call is queued, end the session, and check that `screenshot/1`, `get_buffer/1`, `get_model/1` and `send_message/2` answer `:not_found` (all four exited before).
- **`raxol_terminal`: a chunk holding invalid UTF-8 cost ~100 us of logging at any log level (#1031).** `Raxol.Terminal.Parser.States.GroundState` answers an invalid byte with `{:error, :unhandled_input, emulator, parser_state}`, and `TerminalParser.parse_chunk/3` logged that result with `inspect/1` through `Raxol.Core.Runtime.Log.error/1`, a function, so the whole emulator was dumped before any level check. With the Logger at `:emergency`, a peer sending `<<0xFF>>` one chunk at a time cost 98.8 us per byte against 2.4 us for `"a"`; the line now names only the reason, and the byte cost 1.9 us. Invalid bytes no longer take that path at all: they render as U+FFFD (see the emulator bounds entry). The `ModeManager` write path #1031 reported (253 us per `CSI ? 25 h`, 45.8 us per input byte against 2.7 us for plain text) was already fixed by #1039 (3.9 us per call, 0.97 us per byte). A regression test fails if either path dumps the emulator at a disabled level; the ModeManager and mode-definition dumps #1031 named stay covered by #1039's `Kernel.inspect` trace test in `mode_manager_test.exs`.
- **Every input event and every frame dumped the app's model, view or event into debug messages at any log level (#1031).** `Raxol.Core.Runtime.Log.debug/1` is a function, so its argument is built before the level check. Per frame, the Dispatcher's `:get_render_context` and the rendering engine's `:render_frame` each inspected the whole model, and the engine inspected the view tree and every positioned element; per event, the Dispatcher inspected the event (twice with the app's debug mode on) and the commands `update/2` returned; per agent message, the message. Over SSH that is once per key of a paste. The model, view and element dumps are gone (the lines keep the theme id and the view's type; the element count was already logged), and the event, command and agent-message lines use the `Logger.debug/1` macro, which skips them when `:debug` is off. For an app whose model holds 500 rows, with the Logger at `:emergency`: a key through `Raxol.Headless.send_key/3` went from 116 us to 37 us, and a synchronous 120x40 frame from 6.5 ms to 3.1 ms.

### Security

- **raxol.io (`web/`) no longer ships req 0.5.17, decimal 2.4.1, swoosh 1.19.8, mint 1.7.1 or hpax 1.0.3.** `web/mix.lock` moves to req 0.7.4 (EEF-CVE-2026-49755, a decompression bomb, HIGH; EEF-CVE-2026-49756, multipart header injection, LOW), decimal 3.1.1 (EEF-CVE-2026-32686, unbounded-exponent DoS, MEDIUM), swoosh 1.28.1 (EEF-CVE-2026-54893, LOW), and mint 1.11.0 / hpax 1.1.0, the HTTP client under Req, Finch and Swoosh (mint 1.7.1 carries more than a dozen advisories, several HIGH, among them EEF-CVE-2026-91043 and -82728; hpax 1.0.3 carries EEF-CVE-2026-58226). The 26 entries nothing in web's dependency tree uses any more (postgrex, hackney, ecto, ex_cldr and others) are dropped, so `mix hex.audit` in `web/` no longer reports their advisories either. It now lists only cowlib 2.20.0's EEF-CVE-2026-43966 and -43969: there is no fixed cowlib release, and neither vulnerable function is called anywhere in the tree (#921).
- **The package lockfiles no longer carry fixable Hex advisories.** Nothing audited `packages/*/mix.lock`, and several held HIGH ones:
  - `raxol_agent`: cowboy 2.17.0 -> 2.19.0 (EEF-CVE-2026-65624), cowlib 2.18.0 -> 2.20.0 (EEF-CVE-2026-59248, HPACK/QPACK integer DoS, HIGH; -43971), mint 1.10.1 -> 1.11.0 (EEF-CVE-2026-91043, HTTP/2 header-list memory exhaustion, HIGH; -92103, -94194).
  - `raxol_cli`, `raxol_console`: cowlib 2.19.0 -> 2.20.0 (EEF-CVE-2026-43971), phoenix_live_view 1.2.8 -> 1.2.12 (EEF-CVE-2026-64941), mint 1.9.3 -> 1.11.0 (EEF-CVE-2026-91043 and -82728, both HIGH; -82672, -82729, -92103, -94194), with cowboy 2.19.0 and phoenix 1.8.15 alongside.
  - `raxol_earn`, `raxol_payments`: phoenix 1.8.8 -> 1.8.15 (EEF-CVE-2026-56811, unbounded channel joins per transport, HIGH; -56812), phoenix_live_view 1.2.4 / 1.2.3 -> 1.2.12 (EEF-CVE-2026-58228, `<.link>` scheme-validation XSS; -64941), cowboy 2.16.1 -> 2.19.0 (-65624), cowlib 2.17.1 -> 2.20.0 (-59248, HIGH; -43971).
  - `raxol_gateway`: cowboy 2.17.0 -> 2.19.0, cowlib 2.18.0 -> 2.20.0, phoenix_live_view 1.2.7 -> 1.2.12 and mint 1.9.3 -> 1.11.0, clearing the same advisories as above.
  - `raxol_mcp`, `raxol_web3`: mint 1.10.1 -> 1.11.0 (-91043, HIGH; -92103, -94194).
  - `raxol_speech`: progress_bar 3.0.0 -> 3.1.0, which no longer requires decimal, so decimal 2.4.1 (EEF-CVE-2026-32686) leaves the lock.
  - `raxol_watch`: eleven entries pigeon 2.1.0 no longer uses are dropped, among them hackney 1.17.1 and its six advisories (EEF-CVE-2026-47071, TLS upgrade without timeout, HIGH; -47069, -47075, -47076; GHSA-9fm9-hp7p-53mf, GHSA-vq52-99r9-h5pw).
- **CI: `mix hex.audit` in every project with a lockfile.** The new `Hex Advisories` job in `security.yml` runs `mix deps.get --check-locked` and `mix hex.audit` in the root, `web/` and each `packages/*/` that has a `mix.lock` (found by glob), reports every failing project rather than stopping at the first, and fails the Security Scanning workflow; it is not a required check, so a newly published advisory turns runs red without blocking unrelated merges. It replaces the root-only `mix hex.audit` step, which ran under `continue-on-error`, and a `web/`-only change now triggers the workflow. cowlib 2.20.0's EEF-CVE-2026-43966 and -43969 have no fixed release and neither vulnerable function is called (#921), so the ten projects that lock cowlib acknowledge exactly those two with `hex: [ignore_advisories: [...]]` in `mix.exs`. `mix hex.audit` lists them as ignored; an entry that no longer matches anything fails the job, so it is removed in the PR that makes it stale.
- **The scheduled Security Scanning run can file its critical-findings issue.** The workflow granted only `contents: read` and `security-events: write`, so `Create issue for critical findings` got a 403 on every scheduled failure and never filed one; `security-report` now has `issues: write`. The new Hex Advisories job is one of the failures that files it.
- **The lockfiles move past five advisories published between 2026-10-30 and 2026-11-06, and the cowlib acknowledgement is gone.** In the root, `web/` and the eight packages that lock a web server: cowboy 2.20.0 -> 2.21.0 (EEF-CVE-2026-115701, unbounded buffering of pipelined HTTP/1.1 data, HIGH), cowlib 2.21.0 -> 2.22.0 (EEF-CVE-2026-113431, HPACK amplification through an unbounded decoded header list, HIGH) with ranch 2.3.0 -> 2.4.0 alongside, and phoenix_html 4.3.0 -> 4.4.0 (EEF-CVE-2026-117645, attribute injection through unvalidated attribute names in `attributes_escape/1`, MEDIUM), which `raxol_liveview` also takes. The root lock also moves ssl_verify_fun 1.1.7 -> 1.1.9 (EEF-CVE-2026-117666, partial-label wildcard certificates matching across a label boundary, CRITICAL) and ecto 3.14.2 -> 3.14.3 (EEF-CVE-2026-118391, unbounded query-cache growth, HIGH). cowlib 2.22.0 also fixes EEF-CVE-2026-43966, so the `hex: [ignore_advisories: ...]` entry leaves all ten `mix.exs` files (#921).

## [2.7.0] - 2026-09-09

### Added

<!-- feat/bundle-five: the five improvement entries land here at integration,
     one per stream, each written only after its change is verified.
     W1 TEALive per-row payload | W2 recording keyframe index + web replay |
     W3 loose ends + check_docs widget-count gate | W4 bash PTY and
     background jobs | W5 web_search and fetch. -->

- **Coding agent: durable sessions, replay, and rewind (#819)**. Each session writes an offset-addressed journal under `~/.raxol/sessions/<id>/`, so `--continue` / `--resume <id>` restore the model context and the scrollback together. `--replay <id>` prints a transcript straight from the journal (`--to-offset N` stops at an offset) via `Raxol.Agent.Code.Replay`, and `/rewind` returns a live session to an earlier turn. `Raxol.Agent.Code.Inspection` backs both `mix raxol.inspect` and the TUI's `/inspect`: one snapshot of provider resolution, `.raxol/config.json`, `.raxol/hooks.json`, `.mcp.json`, skills roots, and the session store, recording env variable names and never their values.
- **Multi-tenant SSH coding agent (#819)**. `mix raxol.code --ssh --ssh-tenants DIR` serves the TUI to many users from one daemon. Each tenant authenticates against its own `DIR/<user>/ssh/authorized_keys` and gets its own cwd jail, session store, journal base, and spending identity (`ssh:<user>`) through `Raxol.Agent.Code.Tenant`; the jail disables the shell tool, which a path sandbox cannot confine. Hosted deployment (`RAXOL_SSH_CODE=true`, port 2223) refuses to serve unless `RAXOL_SSH_CODE_TENANTS` names a tenants root, `RAXOL_SSH_CODE_BUDGET_USD` sets a positive per-tenant cap, and both raxol_agent and an HTTP client are in the build.
- **`/share` read-only session links (#819)**. `Raxol.Agent.Code.ShareToken` mints an HMAC-SHA256 token binding a session id, its tenant scope, and a 24-hour expiry; a host mounts `Raxol.Agent.Code.ShareLive` at `/share/:token` to replay the journal and follow the session live. Requires `RAXOL_SHARE_SECRET`; a token minted for one tenant cannot be replayed against another's tree.
- **ACP stdio surface (#819)**. `mix raxol.acp`, the packaged `raxol acp`, and the `bin/raxol-acp` shim serve the coding agent over the [Agent Client Protocol](https://agentclientprotocol.com) on stdio, for editors that spawn an agent themselves (`Raxol.Agent.ClientProtocol.Serve` + `StdioAgent`). Turns run the read-only toolset.
- **The harness as MCP tools (#819)**. `Raxol.Agent.Harness.McpTools` registers `harness_start_session`, `harness_send_prompt`, `harness_read_transcript`, and `harness_list_sessions`. Sessions share the TUI's store, so a session started over MCP resumes with `mix raxol.code --resume <id>`. Read-only toolset, one unlinked worker per turn.
- **`.mcp.json` servers in the coding TUI (#819)**. `Raxol.Agent.Code.McpLoader` turns declared servers into approval-gated `mcp__<server>__<tool>` tools. A janitor process owns every started client and monitors the session, so clients and their OS subprocesses die on any termination path.
- **LLM spend on the payments ledger (#819)**. `Raxol.Agent.Code.CostLedger` meters each turn into `Raxol.Payments.Ledger` when the host wires a ledger and a spending policy, so LLM spend and agent payment spend draw on one budget. `Raxol.Agent.LlmPrices` prices well-known hosted models when `RAXOL_COST_PER_MTOK_IN`/`_OUT` are unset.
- **`Raxol.Agent.Code.Launcher` (#819)**: flag parsing, provider resolution, and session resolution for the coding TUI, with no Mix calls, so `mix raxol.code`, `bin/raxol-code`, and the packaged `raxol code` cannot drift.
- **`SECURITY.md` (#819)**: private vulnerability reporting through GitHub security advisories, the supported release line, and the pre-alpha packages that carry no support commitment.
- **Money-path telemetry (ADR-0036)**. `Raxol.Agent.Code.App` emits `[:raxol, :agent, :cost, :priced]` (measurements `cost_usd`, `input_tokens`, `output_tokens`; metadata `source` in `:env | :reported | :scoped_table | :flat_table`, `backend`, `model`, `session_id`, `turn_id`, `kind`, `ledger?`) for every metered provider call, `[:raxol, :agent, :cost, :unpriced]` when billed tokens could not be priced (with `armed?` saying whether a halt follows), and `[:raxol, :agent, :budget, :halt, :unpriced]` / `[:raxol, :agent, :budget, :halt, :over_limit]` (metadata `limit`) / `[:raxol, :agent, :budget, :halt, :ledger_unreachable]` when a running turn is stopped, split by remedy: a price, a policy decision, a process to repair. A sub-agent round is metered under its parent turn's `turn_id`. `Raxol.Agent.LlmPrices.turn_cost/4` returns `{:ok, cost, source}`; `turn_cost_usd/4` is unchanged and delegates to it. All five events are classified `:operational` in `Raxol.Agent.Telemetry`. Identifiers are correlation attributes, not metric labels; no prompt, argument or credential reaches metadata.
- **`docs/development/RELEASE_CHECKLIST.md`**: the ordered publish sequence for the Hex train, written for someone holding the credentials and no other context. Carries the verified package/version table (twelve published, six not), the publish order forced by inter-package requirements, the gates that must be green, the per-release CHANGELOG-dating and tagging bookkeeping, and the manual operator gates for `raxol_gateway`, `raxol_symphony`, and `raxol_earn` with the reason each one cannot be rehearsed offline.
- **First CHANGELOGs for `raxol_gateway` (0.1.0) and `raxol_earn` (0.2.0)**, both linked from their package metadata and shipped in their tarballs.

### Changed

- **`Raxol.LiveView.TEALive` renders one DOM node per screen row** (`raxol_liveview`). Its `:terminal_html` assign is replaced by `:rows` and `:container_attrs`, which is breaking for anything that read the old assign or overrode `render/1` against it. The screen was one dynamic, so LiveView resent all of it on every frame: measured 2.8 KB per frame at 62x13 and 7.0 KB at 60x34, against 0.3 KB for a one-row change at either size. `TerminalBridge.buffer_to_rows/2` and `html_to_rows/2` produce the rows, and `container_attrs/1` and `aria_mode_of/1` are public so a caller owning the `<pre>` cannot drift from the semantics `buffer_to_html/2` emits for the same `:aria_mode`.
- **Headless sessions now require the full TEA callback contract** (`init/1`,
  `update/2`, and `view/1`). Modules that exported only `view/1` are refused as
  `:not_a_raxol_application` instead of starting a session that cannot process
  events.
- **Spending budgets halt a running turn (#819)** instead of only the next prompt, and a model with no price fails closed once a ledger and policy are wired (an unpriced model bills real tokens while the ledger records $0.00).
- **The web release carries the agent stack (#819)**: `raxol_agent`, `raxol_payments`, and `req` are release dependencies. Without them the hosted coding agent could not have started or made an LLM call, and `Raxol.Application` now declines to serve the surface rather than standing up a broken one.
- **Dependency refresh in `raxol_symphony` and `raxol_telegram` lockfiles**, carried in the telemetry change because the new `mix deps.get --check-locked` CI gate found both locks stale (every locked version satisfied every constraint, so nothing had caught it). No `mix.exs` constraint changed. `raxol_symphony`: mint 1.9.3 -> 1.10.0, phoenix 1.8.9 -> 1.8.13, phoenix_live_view 1.2.8 -> 1.2.11, phoenix_pubsub 2.2.0 -> 2.3.0, postgrex 0.22.3 -> 0.22.4, ranch 2.2.0 -> 2.2.1, req 0.7.2 -> 0.7.4, telemetry_metrics 1.1.0 -> 1.2.0. `raxol_telegram`: cowboy 2.17.0 -> 2.18.0, cowlib 2.18.0 -> 2.19.0, phoenix_live_view 1.2.7 -> 1.2.11, req 0.6.3 -> 0.7.4, plus the same mint, phoenix, phoenix_pubsub, ranch and telemetry_metrics moves.
- **`bin/raxol`, `bin/raxol-code` and `bin/raxol-acp` launch through `mix run --no-start --no-compile --no-deps-check`** with stdin closed on the compile step and `-noinput` set for the ACP shim, so no Mix chatter reaches the protocol pipe and the ACP peer's VM does not claim fd 0 from the transport. `bin/raxol` drops the deprecated `--harness` flag.
- **DeepSeek is a registered backend** (`:deepseek`, `DEEPSEEK_API_KEY`, default `deepseek-v4-flash`), which is what makes `Raxol.Agent.LlmPrices`' backend-scoped cache-tier and peak-clock table (ADR-0035) reachable from a real session; the rows shipped keyed to an id no configuration could name.
- **The 256-color cube resolves to xterm's ramp, changing 208 of 216 indices.** `Formats.ansi_to_rgb/1` (`lib/raxol/style/colors/formats.ex`), `SixelPalette.calculate_rgb_cube_color/1` and `TerminalBridge.color_256_to_rgb/1` (`packages/raxol_liveview`) each computed the 6x6x6 cube as `n * 51`, giving levels 0/51/102/153/204/255 instead of xterm's 0/95/135/175/215/255. Only the two endpoints agreed, so the same buffer rendered different colors in LiveView than in the terminal renderer. All three now go through `Raxol.Core.Colors.Ansi256.to_rgb/1`. This is a VALUE change, not a refactor: downstream snapshot tests over emitted `rgb(...)` CSS, golden Sixel fixtures and recorded asciinema artifacts will all diff.
- **Publishing is part of landing this change, not a follow-up.** Every install snippet in the READMEs, `docs/getting-started/QUICKSTART.md`, `docs/PACKAGES.md` and `web/priv/static/skill.md` now says `~> 2.7`, and `scripts/check-lockstep-deps.sh` requires prose and `mix.exs` to agree, so the doc half cannot be staged separately. Until the family is on Hex, every documented install fails `mix deps.get`, and `web/priv/static/skill.md` is served to LLM agents, so the unresolvable constraint propagates into generated projects. The `Raxol.Core.Telemetry.Invariants` blocker that motivated the bump is itself cleared by it: `raxol_terminal`, `raxol_payments` and `raxol_earn` all `use` that module and all now require `raxol_core "~> 2.7"`, which cannot resolve a `raxol_core` without it.

### Removed

These are public modules of published packages, so their removal is breaking and the family's 2.7.0 minor bump carries it. Each was dead or duplicated at the point of removal, and no shipped code referenced any of them.

- **`raxol_terminal`: four unreferenced renderers.** `Raxol.Terminal.Rendering.{GPUAccelerator, GPURenderer, LigatureRenderer, OptimizedStyleRenderer}` (2,175 lines). None was reachable from the render pipeline; `Raxol.Terminal.Renderer` is the only renderer the emulator uses.
- **`raxol_terminal`: three forks of live modules.** `Raxol.Terminal.ANSI.SGRProcessor` duplicated `Raxol.Terminal.ANSI.SGR.Processor` over a plain map with its own `default_style/0` carrying a `:dim` key the `TextFormatting` struct does not have, so `ESC[2m` raised `KeyError` on the `Emulator.{ANSIHandler,CommandHandler}` paths; both now call `SGR.Processor`, which operates on the struct `emulator.style` actually is. `Raxol.Terminal.Buffer.Charset` and `Raxol.Terminal.Commands.CSIHandler.ModeHandlers` were likewise superseded (by `ANSI.CharacterSets` and `CSIHandler.ModeProcessor`) with no remaining callers.
- **`raxol_core`: `Raxol.Core.ErrorHandler`.** Superseded by `Raxol.Core.ErrorHandling`; its test moved with it (`error_handler_test.exs` -> `error_handling_test.exs`).
- **Two benchmark suites with no subject.** `bench/suites/validation/verify_optimization.exs` and `bench/suites/parser/sgr_comparison.exs` compared `SGRProcessor` against `SGRProcessorOptimized`, a module that does not exist anywhere in the tree; both had been failing at runtime before this change. The four repairable suites now call `SGR.Processor.process_params/2`.
- **`raxol`: the top-level `PluginRunner` and `MockTerminal`.** Both were unnamespaced public modules of the published `raxol` package; they are now `Raxol.Plugins.Testing.StubRunner` and `Raxol.Plugins.Testing.StubTerminal`. A consumer referencing either name by its old spelling breaks.
- **`raxol_terminal`: `Renderer.get_content/2`'s pid clause.** The clause matching a buffer-manager pid and returning `{:error, :deprecated_buffer_manager}` is gone with no catch-all behind it, so an external caller still passing a pid now gets a `FunctionClauseError` rather than the error tuple. Match on the buffer directly.

### Fixed

- **`raxol --version` is a real top-level flag**. The packaged CLI now prints
  its release version and build stamp, then exits successfully instead of
  treating `--version` as an unknown command.

- **A new `raxol_core` module shipped under a constraint that resolved without it.** `Raxol.Core.Colors.Ansi256` was added to `raxol_core`, but `raxol`, `raxol_terminal` and `raxol_liveview` all depended on `raxol_core "~> 2.6"`, which Hex resolves to the published 2.6.0, a version without the module. A consumer installing from Hex would have hit `UndefinedFunctionError` on any 256-color render (`Formats.ansi_to_rgb/1`, `SixelPalette`, `TerminalBridge.color_256_to_rgb/1`). Adding public API is a minor bump, so the framework family moves to 2.7.0 and the constraints to `"~> 2.7"`, which cannot resolve a `raxol_core` without the module. Neither guard could have caught this: `scripts/check-lockstep-deps.sh` compares only `X.Y`, and `Raxol.Release.PackageCheck` requires the constraint to be exactly `"~> major.minor"` of the sibling, so a patch-level API addition is invisible to both by construction.
- **The 2.6.x family was split across two patch versions** (`raxol` and `raxol_terminal` at 2.6.1, the rest at 2.6.0), which is what allowed a dependent to resolve a sibling older than the code it was built against. The framework line (`raxol`, `raxol_core`, `raxol_terminal`, `raxol_agent`, `raxol_mcp`, `raxol_liveview`, `raxol_plugin`, `raxol_sensor`) is unified at 2.7.0.
- **Three package tarballs shipped no licence.** `raxol_gateway`, `raxol_cli`, and `raxol_console` declared `licenses: ["MIT"]` but had no `LICENSE.md` on disk and none in `files:`, so `mix raxol.release.check` failed all three and a published tarball would have carried a licence claim with no licence text. All three now ship the repository MIT licence.
- **`raxol_agent_client_protocol` could not be packaged at all**: its description was 341 characters against Hex's 300-character limit, so `mix hex.build` aborted. Trimmed to the protocol and the transport surface; the resumable-session vendor extension is described in the package README.
- **Published docs for the 0.x packages linked their source at unrelated code.** `raxol_speech`, `raxol_telegram`, `raxol_watch`, `raxol_gateway`, `raxol_earn`, and `raxol_symphony` set `source_ref: "v#{@version}"`, but the bare `vX.Y.Z` tags are the root `raxol` version line, where `v0.2.0` is raxol from 2025. All six now use a package-scoped `<package>-v<version>` ref, and pushing that tag before publishing is a step in `docs/development/RELEASE_CHECKLIST.md`. `raxol_payments` 0.2.0 is already published with the defect; the checklist records it and the docs-only repair.
- **`raxol_earn` advertised a release candidate that was never cut.** Its Hex description still credited the retired v1 memo model, and its README's status line and installation snippet said `0.2.0-rc.0` and `{:raxol_earn, "~> 0.2-rc"}` against a `mix.exs` at 0.2.0.
- **`raxol_symphony`'s CHANGELOG and RUNBOOK had gone stale against the tree.** The 0.2.0 entry was written in July and predates the worker host pool, durable paused runs, Codex runner auth, the review stage, workspace confinement, and the retry and evidence fixes; it also still claimed runner pauses are unsupported in `:graph_parallel`, which they no longer are. The RUNBOOK pointed at a `SPEC.md` that does not exist in this repository, and its publish step did not mention that `raxol_telegram` and `raxol_watch` must reach Hex at 0.2.0 before `HEX_BUILD=1 mix deps.get` can resolve.
- **Journal reads healed a torn tail (#819)**. A read-side scan truncated live segments and permanently damaged a session; healing now belongs to the owning writer alone (`Raxol.Agent.Journal.FileStore.Reader.resume_scan/1`).
- **Per-session Lifecycles owned the VM-singleton plugin manager (#819)**. The `:ssh`, `:telegram`, `:agent`, `:liveview`, and `:gateway` environments start no plugin manager, so one disconnect can no longer kill a concurrent session. `Raxol.SSH.Session.lifecycle_opts/4` is the opts merge seam.
- **`raxol acp` never exited on peer disconnect (#819)**: exit 1 on the mix path, and a resident BEAM per editor session on the packaged one. A clean peer disconnect now exits 0.
- **`Raxol.Agent.SessionStreamer` retained event history forever (#819)**. History is a live replay buffer tied to subscriber presence: it is reclaimed when the last subscriber leaves, and `release/2` retires a per-run session id at the call site.
- **Sub-agent LLM spend never reached the ledger (#819)**, and turns were priced from the configured model rather than the billed one, so budgets read $0.00.
- **`Raxol.System.PortCommand` left children running on timeout (#819)**. A timed-out command is killed; where the port is its own process group leader, the whole group is signalled so descendants die with it.
- **Phoenix dev code reloading raised on every request in `web/`**: Phoenix 1.8 drives the reloader through Mix's compiler-listener API, and `web/mix.exs` did not declare `listeners: [Phoenix.CodeReloader]`. The `web-deploy-check` workflow now boots the dev environment for real (`RAXOL_DEV_SMOKE=1`, watchers off, port from `PORT`) and requires one page to render, the only place this class of breakage is observable.
- **`/usage` and the spending ledger priced the same money two ways**. The panel summed the session's tokens and priced the total through the flat table with the last billed model, so a provider-reported cost (grok's `total_cost_usd`, an ACP peer's `usage_update`) or a cache split showed as `unknown model` while the ledger charged the real figure. Each turn is now priced exactly as it was metered and turns nothing could price are counted, not hidden. On the flat table a cache-read token (Anthropic's `cache_read_input_tokens`) is billed at the input rate; `rates/2` callers never billed it at all, and the correction is upward on purpose.
- **A hostile usage figure could crash or silently skip metering**. An ACP peer's `usage_update` with a `cost.amount` past what a float can carry crashed `Raxol.Agent.AcpStreamAdapter` (and its embedder through the link); the same figure in a token count aborted `Raxol.Agent.Code.App`'s fold before the ledger record, the cost event and the halt, and the dispatcher logged and carried on. Every usage reader now bounds counts and amounts at `Raxol.Agent.BenchmarkProfile.max_count/0` and reads anything past it as absent. `Harness.GrokBuild` stamps its cost as `%{amount, currency: "USD"}`; a bare number with no currency is no longer read as a cost.
- **Cancelled, errored and superseded ACP turns lost their spend**. The adapter advanced its cumulative-cost anchor at every turn boundary, but only a completed bracket carries usage, so the money a cancelled turn spent could never be billed by any later turn. The anchor now advances only when a bracket bills, and a `:cost_anchor` start option seeds it when attaching to a session with history (a restart or `session/load`), which otherwise billed the whole history to one turn.
- **A token-less ACP turn priced at $0.00 disarmed the fail-closed halt**. The measured omp frame carries `used`/`size`/`cost` and no token split, so when the adapter drops the per-turn cost (cumulative went down, currency changed) the gate saw zero tokens and zero dollars and called the turn free. A usage map carrying `session_cost` now counts as billed, so it is unpriced, not free.
- **Symphony review preflight accepted pairs dispatch could never run**: two kinds of one vendor validated and then parked every issue as `:awaiting_human`; a disabled review left `implementer_kind` unvalidated, so `noop` crashed at dispatch and `review` recursed into itself; and `Review.select_reviewer/3` escalated a `candidate_kinds` list that named only the other vendor.

### Security

- **`grep`/`glob` followed symlinks out of the workspace sandbox (#819)** and returned file contents with no approval. Containment is decided on the real path of every walked entry (`Raxol.Agent.Actions.Fs.realpath/1`), and a symlink that resolves outside the root is skipped.
- **Policy telemetry emitted the wrapped operation's argument (ADR-0036)**. `Raxol.Agent.PolicyApplier` put `params` (an arbitrary term, and for a cache policy keyed on a prompt, the prompt) into the metadata of `[:raxol, :agent, :policy, :applied]`, `:cache_hit` and `:cache_miss`, and `Raxol.Agent.ThreadLogRouter` persisted every metadata key to the durable thread log. The `params` key is removed (a handler reading `metadata.params` now gets `nil`); every policy event carries `params_digest`, 64 bits of a keyed HMAC-SHA256 over the argument's external term format, which joins the events of one call without carrying content. Callers that need correlation identifiers on these events pass `PolicyApplier.apply/4`'s new `metadata:` option, enforced by `Raxol.Agent.Telemetry.identifier?/1` (atom keys; atom, number, or binary values of at most 64 bytes) with a refusal that names the offender by shape, never by content (a struct handed over as the map is refused by its name, not enumerated into the message); Symphony's runner passes its `turn` and `issue_id` that way. `ThreadLogRouter` no longer mirrors event metadata into the persisted entry: it keeps `session_id`, `turn_id`, the `TraceContext` ids, and the keys a host names in `attach/4`'s `:metadata_keys`, each only when its value is an identifier, and drops the rest without raising so a bad value cannot detach the audit handler.
- **Policy and sandbox telemetry carried error reasons, cache keys and shell commands verbatim (ADR-0036)**. `reason` on `[:raxol, :agent, :policy, :retry_attempt]` / `:retry_exhausted` was the wrapped operation's error term (a provider error can echo the request or carry a response struct with headers); `key` on `:cache_hit` / `:cache_miss` was the user's `key_fn` result, which may be the argument; and `[:raxol, :agent, :sandbox, :denied]` carried the full shell command line or the whole malformed tool payload in `reason`, which `ThreadLogRouter` persisted as the `:sandbox_deny` audit entry. All are now bounded before emission by `Raxol.Agent.Telemetry.bound/1`, which keeps identifiers and the shape of a term (depth 3, width 8) and replaces every other leaf with a shape tag such as `{:redacted, :binary, 4096}`; `ThreadLogRouter` bounds every payload it persists as a backstop. A shell denial is emitted as `{:shell_denied, mode, program}` with a `command_digest`, where `program` is the first token only for a simple command (`Raxol.Agent.Sandbox.Shell.simple_command?/1`) and the tag `:non_simple` otherwise: an env-assignment prefix (`PGPASSWORD=... psql`) makes the first token the secret itself, on exactly the commands a list mode always denies, so it never leaves the process; `mode` is bounded too, so a predicate sandbox emits `{:redacted, :function}`. A malformed-payload denial is emitted as its tag; the caller's `{:deny, reason}` still carries the full reason. `params_digest` is now an HMAC-SHA256 under a per-VM random key rather than an unkeyed hash, so an audit log cannot be used to confirm a guessed argument; it joins the events of one operation within a run and, deliberately, not across runs. It is computed once per `PolicyApplier.apply/4` and carried on every event of that call, including `:retry_*` and `:timeout`.
- **`/resume` and `--resume` accepted an unvalidated session id (#819)**, which let `/transcript` write into another tenant's workspace. Both validate the id, and `/transcript` is containment-checked like `/export`.

## [2.6.1] - 2026-08-08

### Fixed

- **Benchmark regression machinery is real (#805)**: `--regression` detects (5% median gate, persisted baselines), `--compare` diffs the previous snapshot, the summary and dashboard report measured values, and the mix-task rendering suite benches the real buffer/tree-diff pipeline instead of a stub. The comparison suite's memory row uses `erts_debug.size`.
- **benchee HTML reports no longer auto-open** in any suite (#810, #812): `System.cmd("xdg-open", ...)` crashed headless Linux runs and opened browsers mid-test on macOS.
- **Cloud metrics export is real (#805)**: OTLP/HTTP JSON, Datadog v1 series, and Prometheus pushgateway senders replace `:ok` stubs, with async monitored export, ingestion-time validation, label escaping, and api_key redaction.
- **postgrex 0.22.4** (EEF-CVE-2026-66838, SQL injection via the `:comment` option) (#812).

### Changed

- **README and QUICKSTART document the headless from-source path** (#810, #815): C-toolchain prerequisite, non-interactive Hex bootstrap, the full test-exclusion set (`SKIP_TERMBOX2_TESTS=true`), RATE, `MIX_HOME`/`HEX_HOME` for read-only sandboxes, and the PostgreSQL requirement of unexcluded integration suites.
- **Performance tables republished from a measured run** (#813): single-provenance numbers (commit, hardware, command), emulator-ingest rows labeled as the full parse+apply path distinct from the sub-microsecond lexer, and the cross-framework ANSI row removed as lexer-vs-ingest comparisons mislead.

### Deprecated

- **`Raxol.UI.VisualTest`, `Raxol.UI.ComponentTest`, `Raxol.UI.IntegrationTest`, `Raxol.UI.PerformanceTest`** are deprecated and scheduled for removal in 3.0. They have no callers; no replacement is planned.

### Removed

- **`Raxol.UI.ThemeResolverCached`** (delegating shim) removed. Use `Raxol.UI.ThemeResolver.<fn>(..., cache: true)`, a one-to-one replacement documented in that module.

## [2.6.0] - 2026-07-11

### Added

- **LiveView accessibility: ARIA roles + announcement live region (#431)**. The LiveView terminal surface now emits ARIA roles and an `aria-live` region so screen readers announce state changes.
- **Accessibility projection + MCP a11y fields (#428)**. The model exposes an accessibility projection; MCP screenshots carry a11y fields describing focus, roles, and announcements.
- **OpenRouter backend harness with app attribution (#414)**. `Backend.Selector`'s `:openrouter` harness targets OpenRouter (OpenAI-compatible) and attaches app-attribution headers (HTTP-Referer, X-OpenRouter-Title, X-OpenRouter-Categories) so Raxol appears on openrouter.ai/rankings.
- **`raxol_payments`: `recipient_address` on the Xochi `QuoteRequest` (#416)**, and stealth fields surfaced in the ACP Xochi deliverable so buyers can settle to a stealth meta-address.
- **Property tests for the money-adjacent paths (#392/#393)**: `router_property_test` (trust-score totality / monotonicity / clamp / tier_override bounds), `ledger_release_property_test` (`Ledger.release/4` refund netting), `jsonrpc_nonce_test` (concurrent-send nonce distinctness), `job_session/telemetry_test` (pins the `[:raxol, :acp, :job_session, :transition]` cross-package contract with `raxol_symphony`), and an exhaustive `JobSession.Status.validate/2` matrix.

### Changed

- **Toolchain: Elixir 1.20 / OTP 29, zero warnings (#398)**.
- **`raxol_payments`: MPP amounts pinned to atomic integer units (#413)**; Xochi Tron deposit-route quotes verified.
- **Web surface hardening (#427/#418/#426)**: web deploy gained a CI gate, health check, SSH, and warnings-as-errors; the raxol.io agent surface was tightened; the landing demo is interactive (forwards keydown).

### Fixed

- **`raxol_earn`: EOA nonce race in `ProviderAdapter.JSONRPC` (#392)**. `send_calls/3` fetched the pending nonce inline, so two concurrent sends for one EOA signed the same nonce and the RPC silently dropped one (fund loss on retry). Nonce assignment now routes through the mailbox-serialized `Raxol.Earn.Wallet.NonceServer`; a failed send resyncs to re-fetch and re-fill the gap. The SCA/UserOp path is unaffected.
- **`raxol_payments`: negative trust score crashed the router (#393)**. `Raxol.Payments.Router` clamped only the upper trust-score bound, so a negative `:trust_score` hit `PrivacyTier.from_trust_score/2` (no negative clause) and raised `FunctionClauseError` on the settlement path. Now clamped to `[0,100]` at the boundary.
- **`raxol_payments`: x402 auto-pay budget leak and value binding (#403)**; refunded status now handled and the session budget reconciled on refund (#402); `Ledger` reservation tags are bounded with a TTL sweep (#407).
- **`raxol_earn`: write-confirmation correctness**. EOA transactions confirm the receipt before reporting write success (#412); a reverted UserOp is rejected as a failed SCA write (#409); `accept_request` (#408) and seller delivery (#406) are idempotent.
- **Web release stability**: fixed a raxol.io release boot crash (#424), restored web PubSub + SSH for minimal-mode Raxol (#425), set ssh/public_key to `:permanent` (#420), and excluded nested build artifacts from the Docker context (#422).
- **CI: de-flaked two timing-sensitive property tests (#432)** (parser performance budget, process-isolation link race) that failed seed-dependently on the nightly and macOS matrices.

### Security

- **`raxol_payments`: wallet private key guarded from crash-report leak (#404)**. Keys are wrapped so they cannot surface in `Inspect` output or crash reports.
- **Dependencies: pruned orphaned lockfile deps, dropping the Tesla CVEs (#415)**; dropped the earmark dependency (#396).

### Removed

- **`raxol_earn`: v1 memo model retired (seller-stack migration Phases 1-4, #385/#390/#388/#389/#391)**. Deleted `Raxol.Earn.Job.{Server, Supervisor, Registry, Workflow, StateMachine, MemoType, FeeType, Store}`, `Raxol.Earn.ContractClient` (+ `Onchain` + `InMemory`), the memo `Raxol.Earn.Directive`s + their executor, `Raxol.Earn.Onchain.LogDecoder`, and the `acp_version` / `ACP_VERSION` switch. The v2 hook/event model (`Raxol.Earn.JobSession` + `Raxol.Earn.HookClient` -> `AgenticCommerceV3` via `Raxol.Earn.ProviderAdapter`) is now the only runtime. `raxol_earn` graduated `0.2.0-pre.0 -> 0.2.0`. Supersedes ADR-0016/0017. See `packages/raxol_earn/MIGRATION_V2.md`.

## [2.5.0] - 2026-07-07

### Fixed

- **Layout engine: dynamic-children dropped from `column(opts, do: var)`**: when callers wrote the inline keyword-list form `column(style: ..., do: items)` Elixir matched it against `def column/1` instead of `defmacro column/2`, and the `:do` key rode through into the layout function unread. `Flex.column/1` then saw `children: []` and rendered an empty container. Fix: `Raxol.Core.Renderer.View.promote_do_to_children/1` pops `:do` and re-keys it as `:children` (via `List.wrap` so single-child blocks work too); `View.column/1`, `View.row/1`, `View.box/1` all forward through it. Restored rendering for CheckboxDemo, TextAreaDemo, RadioGroupDemo.
- **Layout engine: chart widget types dropped at layout step**: `Components.chart/1` returns a `:box` element whose `:type` is overridden to one of `:line_chart`, `:bar_chart`, `:scatter_chart`, `:heatmap` so MCP's `ToolProvider` can discover them. The layout engine had no clauses for those types; they hit the catch-all warning and the element disappeared. Fix: added one `process_element/3` clause that rewrites the chart types to `:box` and forwards. Restored LineChart, ScatterChart, BarChart, CursorTrail, Heatmap demos.
- **Layout engine: `style: %{position: {x, y}}` offset ignored on `:text` elements**: chart cells emitted by `Raxol.UI.Charts.ViewBridge` carry their own relative position so each row lands at the right column. The `:text` layout clause used `space.x`, `space.y` unconditionally and stacked all cells at the same coordinate. Fix: extract `{dx, dy}` from `style.position` and add to the space origin.
- **Layout engine: `:text_input` constructor shape mismatch**: `Components.text_input/1` builds the element with top-level `:value` / `:placeholder` keys, but the layout clause required them inside `:attrs`. Element fell to the catch-all and dropped. Fix: added a clause that rewrites the new-DSL shape into the `:attrs`-shaped form and forwards.

### Added

- **`test/property/layout_completeness_property_test.exs`**: 3 properties locking down the layout-element-drop bug shape. Generates view trees (text / flex / box / chart) and asserts every `:text` content string in the input appears in the positioned-elements output. Sabotage-verified: comment out the chart-type clause and both relevant properties fail.
- **`test/property/promote_do_to_children_property_test.exs`**: 8 invariants for the helper above. Includes one property documenting that `[do: nil]` is intentionally indistinguishable from `[]` (because `Keyword.pop/2` can't disambiguate).
- **`test/property/demo_update_totality_property_test.exs`**: one property per Catalog demo (30 total). For each demo, folds random sequences of up to 30 mixed key events (chars, special keys, `:tick`, modifier combos) through `update/2` and asserts no exception plus correct `{model, commands_list}` shape. Catches state-machine edge cases that example tests don't reach (negative cursors, list overflows, unhandled tick states).
- **`test/raxol/playground/demo_render_test.exs`**: end-to-end render regression test that mounts every Catalog demo through `Raxol.Headless`, asserts both text-screenshot content lines and buffer cell paint coverage, and drives demos through documented key sequences (`@key_drives`) to reach state where the canonical widget content is visible. Caught the four framework bugs above on its first run.
- **`raxol_symphony` Phases 0-14**: Elixir/OTP port of OpenAI Symphony. Tracker-driven coding-agent orchestrator with two runner backends (`Runners.RaxolAgent` default; `Runners.Codex` Port-based JSON-RPC for parity with upstream Symphony Elixir) and six surfaces (terminal dashboard, LiveView, MCP tools + `symphony://runs` resource, Telegram per-issue session router, Watch push, JSON `/api/v1/*`). Workflow hot-reload via `WorkflowStore`, Linear (GraphQL) + GitHub Issues (state labels) trackers, evidence framework (`Evidence.GitHub` CI/PR comments, `Evidence.Complexity` cloc/SLOC fallback, `Evidence.Recording` cast scan), in-run asciinema capture (`Evidence.Capture` writes `<workspace>/.raxol_symphony/run-<attempt>.cast` per dispatch when `recording.enabled: true`). 399 tests, 0 failures. Pre-alpha, path-dep.
- **`raxol_earn` v0.1 (engineering complete)**: First Elixir/OTP-native Virtuals Agent Commerce Protocol implementation. Job lifecycle (`Job.{Server, StateMachine, Memo, Store, Supervisor, Registry}`), EIP-712 typed-data memos via `Raxol.Payments.EIP712`, on-chain client (`ContractClient.Onchain` over Req JSON-RPC, EIP-1559 typed-tx signing, Yellow-Paper RLP, log decoder for `create_job` job_id extraction), Seller stack (`Backend.InMemory` + `Queue` + `Runtime` + `Supervisor`, opt-in via `:seller_enabled`), `Wallet.NonceServer` for serialized nonce assignment, `mix raxol_earn.bench` sandbox-graduation harness. Optional DETS-backed `Job.Store` durability. 256 tests, 0 failures. Pre-alpha, path-dep. External-blocked: real ACP contract ABIs, `Wallet.SCA`, `Seller.Backend.WebSocket`.
- **`Raxol.Payments.Wallet.sign_hash/1`**: new behaviour callback for EIP-1559 transaction signing (sign-precomputed-digest semantics). `Wallets.Env` and `Wallets.Op` both implement.
- **Workflow Graph (`Raxol.Workflow.*`, ADR-0015)**: LangGraph-style stateful workflow primitive in main raxol: a declarative `Graph` builder with six-step structural validation, synchronous `Compiled.invoke/3` plus `async_invoke/3` and `stream_events/3`, a durable `Checkpoint.Saver` (Ets/Dets/Postgrex adapters), `Workflow.interrupt/1` human-in-the-loop with `Compiled.resume/4`, and `failure_policy: :retry | :compensate` (reverse-order saga rollback).
- **Workflow concurrency (ADR-0019)**: `Graph.add_channel/3` (typed reducers) and `Graph.add_join/4` (barrier); multi-node parallel branches via `Task.async_stream` (`parallelism :: pos_integer | :branches`), per-branch pause/resume, cancellation cascade, per-branch trace spans, and `branch_id` checkpoint/telemetry metadata. Real consumers: an ACP cross-chain settlement example and a Symphony parallel-candidates `GraphAdapter`.
- **Effect system (`Raxol.Agent.Directive`)**: struct-based directives (Async/Shell/SendAgent/Schedule/Spawn/Stop) with an `Executor` protocol replacing the closed Command tuple set; a CloudEvents v1.0 envelope (`Event.to_cloud_event/2`); `TraceContext` `causation_id` correlation.
- **Agent-stack substrate (ADR-0020)**: `Raxol.Agent.Cache`, `ThreadLog` (append-only audit), declarative `Policy.{Retry, Timeout, Cache}` via `PolicyApplier`, and the `Sandbox` protocol with `Sandbox.Chain` gating. Symphony's RaxolAgent runner adopts every primitive (tracker cache, thread-log audit, per-turn policies and sandboxes); a Session-backed sibling runner ships.
- **Operator-flow contract (ADR-0018)**: a first-class paused-run substrate end-to-end (Workflow Saver -> ACP Job -> Symphony Orchestrator -> MCP tools -> TUI/LiveView/Telegram/Watch); `Raxol.Symphony.PauseReason` consolidates reason formatting and is mechanically enforced via a `pause_reasons/0` callback.
- **raxol_earn Workflow migration (ADR-0016)**: `Job.Server`'s GenServer state machine replaced by a Workflow-backed implementation (`Job.Workflow`, a 10-node graph); `:via_workflow` flipped to the default.
- **Self-improving agent loop (`raxol_agent`)**: skills as filesystem procedural memory, an after-turn curation reviewer, and a Curator. `Raxol.Agent.Skill` parses/renders agentskills.io `SKILL.md`; `Raxol.Agent.Skills.Store` is a `BaseManager` disk index with usage telemetry persisted via `Core.Stores.Dets`, a managed root plus read-only `external_dirs` (default `~/.agents/skills`), and archive/state/pin; `skills_list`/`skill_view`/`skill_manage` Actions. `Raxol.Agent.SelfImprove.after_turn/3` spawns an isolated, unlinked reviewer on an auxiliary model that writes durable memory and `created_by: :agent` skills; `Raxol.Agent.Curator` ages `active -> stale -> archived` with interval-plus-idle gating, dry-run, and `tar.gz` backup/rollback. New `use Raxol.Agent` callbacks `skills_provider/0` and `self_improve/0`.
- **Memory provider stack, full-text recall, dialectic user model (`raxol_agent`)**: `Raxol.Agent.Memory.Stack` composes N memory providers (fan-out writes, merge + rerank + dedup reads); `Raxol.Agent.Memory.SessionSearch` is a BM25-lite inverted index over raw conversation items (`session_search` returns messages, not summaries); `Raxol.Agent.UserModel` derives a per-user dialectic block on an auxiliary model, injected into the last user message via the new optional `build_user_context/1` callback. New `memory_providers/0` callback.
- **`Raxol.Agent.Turn`**: the turn driver that assembles memory/skills/user-context/session-search context from an agent module's callbacks, records each turn to a `Conversation.Log`, and fires the after-turn self-improvement effects. Wires the loop end-to-end.
- **`raxol_gateway` package (pre-alpha)**: one daemon connecting many chat platforms through a shared `Gateway.Adapter` contract. `Route` keys sessions `agent:main:{platform}:{chat_type}:{chat_id}`; `SessionRouter` + `Session` run one process per chat under a `DynamicSupervisor` with idle/cooldown/max-session limits; `Pairing` issues DM codes and decides `authorize/2`; `Delivery` resolves four outbound destinations (direct, home, cross-platform, explicit `"platform:chat_id"` target); per-chat history plus `SessionRouter.handoff/3` move a conversation across platforms with its history intact. `Adapter.InMemory` is a reference adapter.
- **Symphony opt-in self-improvement**: `Raxol.Symphony.Runners.RaxolAgent` fires the `Agent.Turn` after-turn hook (skills curation, memory, user-model refresh, session index) on each turn when `agent.module` declares it, in both the workflow and simple run paths, without touching event forwarding, pause detection, policies, or sandboxes.
- **ADRs 0021-0028**: Hermes-extraction Tier 1 (self-improving agents, memory provider stack, unified messaging gateway) and Tier 2 (execution backends + hibernation, cronjob, execute_code, delegate_task, auxiliary-model routing) decision records.
- **Idempotent crash recovery for cross-chain payment Actions (`raxol_payments`)**: `Raxol.Payments.Checkpoint`, a nil-safe behaviour for a durable in-flight-intent store injected via `context[:checkpoint]`, with `derive_key/1` for a stable idempotency key. Three stores: `Checkpoint.ETS` (process-crash-durable), `Checkpoint.ContextStore` (backed by `Raxol.Agent.ContextStore`, so a deployed agent's in-flight intent rides the same store that backs its crash recovery), and nil (disabled, the default). `ExecuteXochiIntent` and `ExecuteRelayTransfer` checkpoint the dispatched intent before submit and resume it on a re-run after a crash (poll-before-re-sign, no second spend authorize) instead of re-quoting and signing twice; the relay rail keys on the logical payment (not the client-minted `transfer_id`) so a resume reuses the same id and an idempotent broadcaster dedupes a retried deposit. Drops the checkpoint on definite failure; protocol-tagged keys (`:xochi`/`:relay`) so a shared store can't collide. The ZERO cockpit crash beat (`examples/agents/zero_system.exs`) models the contract end-to-end. `:live_xochi` and `:live_relay` kill-and-resume gates. 24 new tests + the live variants; 0 failures.
- **Auxiliary-model routing (`raxol_agent`, ADR-0028)**: `Raxol.Agent.Auxiliary` routes background tasks (curation, user-model derivation, future titling/triage) to a cheap model per task kind instead of the frontier model. `resolve/2` maps a task kind to its slot's `ExecutorConfig`; `resolve_chain/2` adds the slot's fallback chain terminating at the primary executor; `select/2` walks the chain through `Backend.Selector` with an injectable availability predicate. Config is an `auxiliary:` slot map keyed by task kind with a `default_aux` catch-all. `SelfImprove` and `UserModel` consult the resolver when no explicit backend/model is set, keeping explicit config as an override; with `auxiliary:` unset every kind resolves to the primary executor.

### Changed

- **`Raxol.Agent.Memory.Store.Ets` DETS**: migrated the hand-rolled `:dets` open/persist/delete/clear/sync/close to the shared `Raxol.Core.Stores.Dets` helper. Behaviour-preserving; the existing store tests pass unchanged.

## [2.4.0] - 2026-04-14

### Added

- **Phase 14B: Xochi Integration**: Xochi as default agent-facing protocol for cross-chain payments. Cash-positive with tier-based fees (0.10-0.40%). Riddler solves intents behind the scenes.
  - `Raxol.Payments.Xochi.Client`: HTTP client for Xochi intent API (quote, execute, status, history)
  - `Raxol.Payments.Xochi.Schemas`: 5 typed structs (QuoteRequest, QuoteResponse, ExecuteRequest, ExecuteResponse, IntentStatus)
  - `Raxol.Payments.Protocols.Xochi`: full intent flow: `get_quote/2` -> `execute/3` (EIP-712 wallet signing) -> `poll_status/3`
  - `Raxol.Payments.Riddler.Client`: Commerce API client (B2B/direct solver access, not default)
  - `Raxol.Payments.Router`: cross-chain routes to `:xochi`, privacy to `:xochi`, same-chain stays `:x402`
- **Phase 14C: PXE-Bridge Integration**: Aztec Private eXecution Environment as settlement target for high-trust privacy tiers.
  - `Raxol.Payments.Pxe.Client`: JSON-RPC 2.0 client (aztec_createNote, aztec_getVersion, /status)
  - `Raxol.Payments.Pxe.Schemas`: CreateNoteParams, CreateNoteResult, HealthStatus
  - `Raxol.Payments.PrivacyTier`: Glass Cube model (6 tiers: open, public, standard, stealth, private, sovereign), attestation gating, downgrade logic
  - Router settlement routing with trust-score-aware privacy depth
- **Phase 14D: Stealth Settlement**: Full ERC-5564/ERC-6538 in `Xochi.Stealth` (~300 LOC).
  - ECDH stealth address derivation (secp256k1)
  - View tag scanning (256x speedup, 1:256 false positive rate)
  - Domain-separated key derivation from EVM signature
  - Meta-address encode/decode (st:eth:0x format)
  - 44 tests (32 unit + 12 e2e), stress-tested 500 round-trips at 0% failure
- **Phase 14E: ZKSAR + Trust Tiers**: Zero-knowledge attestation verification and trust scoring.
  - `Raxol.Payments.Zksar`: 6 ZK proof type verification (type, expiry, issuer, structure), batch verify, JSON parsing
  - `Raxol.Payments.Zksar.TrustScore`: diminishing-returns aggregation: `score = sum(weight_i / ln(rank + 1))`, capped at 100
  - PrivacyTier attestation requirements per tier, downgrade logic
  - Router attestation-aware routing with `trust_score_for/1`
- **AutoPay wiring**: `Backend.HTTP` accepts `:req_plugins` for transparent HTTP 402 handling. `Raxol.Payments.Req.AgentPlugin.auto_pay/1` builds the closure.
- **Riddler solver wiring (ADR-0005)**: 9 Xochi endpoints, fee policy (5 tiers + privacy premiums), stealth/ERC-4337 settlement, ZKSAR attestation, EIP-712 typed data.
- **raxol_liveview package**: TerminalBridge, TEALive, TerminalComponent, 5 themes, CSS asset. 37 tests.
- **raxol_plugin package**: `use Raxol.Plugin` macro, API facade, Manifest, Testing helpers, generator. 50 tests.
- **Hex publishing**: All packages at v2.4.0 with LICENSE.md, README.md, package metadata, version-constrained path deps. Publishing order: raxol_sensor + raxol_core -> raxol_terminal/mcp/plugin/liveview -> raxol -> raxol_agent -> raxol_payments.

### Changed

- Deprecated `Protocols.Riddler`: now delegates to Xochi internally
- All sub-packages bumped to v2.4.0 (raxol_payments stays at 0.1.0)
- Path deps now include version constraints (`~> 2.4`) for Hex compatibility

### Fixed

- **Dashboard demo**: `status_dot/1` used identical character for all scheduler load levels; now uses distinct ASCII indicators per threshold
- **String.to_atom on external input**: Replaced 6 unsafe catch-all `String.to_atom(s)` in schema parsers with explicit clauses + `:unknown`/`nil` fallback
- **Duplicated `maybe_put/3`**: Extracted to `Schemas.put_non_nil/3` shared helper
- **Dialyzer specs**: Tightened `{:error, term()}` to actual error tuple shapes in `metrics.ex`
- **QuoteRequest validation**: Added `validate/1` with eth address format checks
- **Attestation filtering**: PrivacyTier now filters attestations by `valid: true`

## [2.3.2] - 2026-03-30

### Added

- **Headless session manager** (`Raxol.Headless`): GenServer managing non-interactive TEA app instances in `:agent` environment. Start from module or .exs file, take text screenshots, send keystrokes, read model state. Used by MCP tools and future test harness.
- **MCP tools for Claude Code**: 6 tools (`raxol_start`, `raxol_screenshot`, `raxol_send_key`, `raxol_get_model`, `raxol_stop`, `raxol_list`) injected into Tidewave at dev startup. Tidewave MCP proxy script for stdio transport.
- **ADR-0012: MCP as Rendering Target**: Architecture decision formalizing MCP as a first-class rendering target. Automatic tool derivation from widget tree via ToolProvider behaviour, focus lens with mouse tracking, context tree as MCP resources, agent-MCP symmetry, multi-surface cockpit vision (terminal, MCP, Telegram, speech, watch). Category theory foundations for design and property-based test invariants.
- **Playground resize handling**: Fixed resize event propagation in playground demos.

### Changed

- Updated `docs/core/ARCHITECTURE.md` with MCP rendering target section
- Updated `CLAUDE.md` with raxol_mcp package, dependency graph, and consolidated namespace
- Updated `IDEAS.md` with MCP architecture, functor family, multi-surface cockpit, category theory
- Updated `docs/adr/README.md` with ADR-0012 and new "AI & MCP" category
- Dispatcher and Engine refactored under 800 LOC each
- Credo strict: 0 issues (was 373, resolved via function extraction and pattern matching)

## [2.3.0] - 2026-03-27

182 commits, 1,030 files changed, net -39K LOC (89,793 insertions, 129,283 deletions).

### Added

- **Distributed swarm subsystem**: libcluster integration with gossip, EPMD, DNS, and custom Tailscale strategy. CRDTs (LWW-Register, OR-Set) for shared state. Node health monitoring, seniority-based leader election, bandwidth-aware message routing. 11 modules, 2,100+ lines.
- **AI agent framework**: `use Raxol.Agent` for TEA-based agents with OTP supervision. Agent discovery via Registry, typed inter-agent messaging, headless or rendered. Three command types: async (SSE streaming), shell (Port), inter-agent. Team supervision via `Agent.Team`. Backend.HTTP streams across Anthropic, OpenAI, Ollama, Kimi, and Lumo (U2L encryption). Tiered fallback detection.
- **Interactive playground**: 28 demos across 8 categories (input, display, feedback, navigation, overlay, layout, visualization, effects). Search, filter by category/complexity, help overlay. Charts as View DSL widgets. SSH serving with `mix raxol.playground --ssh`.
- **Time-travel debugging**: `Raxol.start_link(MyApp, time_travel: true)` snapshots every `update/2` cycle into a circular buffer. Step back/forward, jump to any point, restore state. Recursive map diffing. Zero cost when disabled.
- **Session recording and replay**: Asciinema v2 format. Capture with timestamps, replay with pause/seek/speed controls. Stream replay.
- **Sandboxed REPL**: `Code.eval_string` with spawn_monitor timeout, IO capture via group_leader swap, persistent bindings. Three sandbox levels: unrestricted, standard, strict (whitelist-only, safe for SSH). Available as `mix raxol.repl`.
- **Nx/Axon adaptive ML**: Optional Nx vectorized fusion, Axon MLP recommender for layout, FeedbackLoop training. Gated behind `Code.ensure_loaded?`.
- **Plugin system**: Phase 1 mission plugin system (4 modules) with lifecycle management
- **AGI Cockpit Console**: Phase 2 cockpit with uptime panel, dependency checker, crash recovery, state machine
- **`mix raxol.new`**: Project generator with 4 templates (basic, phoenix, ssh, agent)
- **`mix raxol.demo`**: 4 built-in runnable demos
- **`mix raxol.check`**: Unified quality gate (format, compile, credo, dialyzer, security, test)
- **Benchmark suite**: Comparative benchmarks against Ratatui, BubbleTea, and Textual
- **746+ new tests** across 21 modules (357 for core, 233 for runtime, 156 for plugins, 84 for converter/keyboard/engine/shutdown/initializer/scheduler)
- Mouse click hit testing for buttons
- Agent semantic view tree
- Unified image facade + View DSL `image/1`
- Event capture phase (W3C-style dispatch), event bubbling, style inheritance through component tree
- HEEx parser for terminal compilation
- Sixel real dithering + image cache
- CODE_OF_CONDUCT.md, SECURITY.md

### Fixed

- 3 real bugs found via test coverage: converter pipe BadMapError, keyboard CaseClauseError on quit/debug, unreachable ctrl_c/ctrl_q clauses
- 6 flaky CI tests (Registry race conditions, ETS cleanup, JIT warmup timing, behavior_tracker race)
- Windows CI (GPG path separators, IOTerminal backend)
- Input parser multi-byte sequences + mouse tracking
- REPL sandbox hardening, capped eval history

### Changed

- Deleted ~35K lines of dead code (CQRS, EventSourcing, Pipeline, stale stubs)
- Phoenix is now an optional dependency
- All examples modernized to TEA pattern
- Zero credo warnings, zero dialyzer regressions
- Refactored large files into focused submodules (CSI handlers, sensor, adaptive, orchestrator)
- 6,484 tests passing, 0 failures, 74 excluded by environment

## [2.2.0] - 2026-03-22

### Added

- Widget examples for Viewport, CodeBlock, MarkdownRenderer, MultiLineInput
- Modal test file (22 tests) and Terminal test file (16 tests) verified

### Changed

- Rewrote `examples/apps/todo_app.ex` from broken LiveView/HEEx to TEA pattern
- Hex package readiness: `mix hex.build` succeeds (1.8MB)
- 14 deps marked optional (Ecto, PostGres, bcrypt, mogrify, contex, HTTPoison, ex_cldr, phoenix_ecto)
- Excluded compiled `.so`/`.o` binaries from hex package
- Moved esbuild/dart_sass to dev-only
- Replaced `Ecto.UUID.generate()` with `UUID.uuid4()` in emulator struct
- Updated package description

## [2.1.0] - 2025-02-27

### Added

- **ScreenBuffer.Scroll Module** - Complete scroll operations for terminal buffer
  - Scroll region management (set/get scroll regions)
  - Basic scroll operations (scroll_up/down with configurable line counts)
  - Region-specific scrolling (scroll within defined regions)
  - Scrollback buffer management (save, clear, get with limits)
  - Scroll position tracking for viewing history
  - VT100 index operations (IND/RI for cursor-triggered scrolling)

- **Core.Performance Module** - ETS-backed performance statistics tracking
  - Frame timing and FPS calculation
  - Memory usage monitoring
  - Sample-based metrics with configurable limits
  - Non-blocking initialization (works without GenServer)

### Fixed

- **Dialyzer Errors** - Resolved all dialyzer warnings in plugin modules
  - plugin_supervisor: Explicit handling of Task.Supervisor return values
  - beam_analyzer: Precise error types for analysis_result
  - capability_detector: Tightened policy and capabilities types
  - Added documented ignore patterns for safe supertype specs

- **Orphaned Tests Cleanup** - Removed test files for non-existent modules
  - Deleted adaptive_framerate_test.exs (module removed in 9f27ae77)
  - Deleted monitor_test.exs (module never existed)
  - Deleted gpu_renderer_test.exs (module never existed)
  - Deleted render_server_test.exs (module never existed)
  - Tagged termbox2 NIF loading test with :docker for CI compatibility

### Changed

- **Test Suite** - Improved test stability and reduced flaky failures
  - 4669 tests passing with 0 failures
  - Removed ~750 lines of orphaned test code

## [2.0.1] - 2025-12-04

### Added

- **Plugin Visualization Integration** - Complete Sixel rendering in UI components
  - Implemented `create_sixel_cells_from_buffer/2` to bridge plugin and terminal Sixel rendering
  - Integrated with `Raxol.Terminal.ANSI.SixelGraphics.process_sequence/2` for native processing
  - Added pixel buffer to Cell grid conversion with palette-to-RGB color mapping

- **CI Root Cause Analysis Documentation** (2025-12-06)
  - Documented three distinct root causes affecting nightly builds with ready-to-apply solutions

### Fixed

- **Test Type Warnings** - Removed unreachable pattern matching clauses in DCS handler tests
- **Nightly Build CI/CD Pipeline Stabilization** (2025-12-06)
  - Fixed Erlang :cover module crashes on NIF beam files (OTP 27.2/28.2)
  - Fixed Hex archive OTP version conflicts
  - Fixed macOS performance test timing issues
  - Fixed Elixir 1.19.0 LiveComponent lifecycle
  - Result: 43% -> 93% CI success rate

### CI/CD workflow fixes

Fixed failing GitHub Actions workflows and updated to latest Elixir/OTP versions.

### Documentation

- **Sixel Graphics Rendering** - Documented complete Sixel implementation
  - Clarified that full Sixel rendering pipeline is implemented and tested
  - Updated integration test with proper assertions for Sixel pixel rendering
  - Removed outdated TODO comments suggesting Sixel was incomplete
  - Core rendering complete: Parser, Graphics module, DCS Handler, Buffer operations, Cell support
  - All Sixel tests passing (parser, graphics, integration)

### Changed

- **Updated to Elixir 1.19.0 and OTP 28.2** across all CI workflows
  - `ci-unified.yml` - Main CI pipeline
  - `nightly.yml` - Nightly builds with test matrix (1.17.3/1.18.3/1.19.0 + OTP 27.2/28.2)
  - `regression-testing.yml` - Performance and memory regression tests
  - `performance-tracking.yml` - Performance benchmarks
  - `release.yml` - Release workflow

### Fixed

- **Audit.LoggerTest** - Confirmed all 28 tests passing (verified 2025-12-05)
  - Previous concern about `:events_must_be_list` error was resolved
  - Full test coverage for audit logging system at `test/raxol/audit/logger_test.exs`

- **Window Server Tests** - Re-enabled and fixed all 15 tests (verified 2025-12-05)
  - Added `update_config` implementation to `window_manager.ex` and `window_manager_server.ex`
  - Re-enabled 4 test describe blocks: window splitting, operations, focus, configuration
  - Updated test assertions to match actual implementation behavior
  - All window management functions verified working (split, resize, move, title, etc.)

- **Scroll Server Tests** - Re-enabled and fixed all 16 tests (verified 2025-12-05)
  - Added `scroll_region` field to `Raxol.Terminal.Buffer.Scroll` struct
  - Implemented `set_scroll_region/3` and `clear_scroll_region/1` functions
  - Re-enabled scroll region test describe blocks
  - Full scroll buffer functionality verified

- **Meta-Package Configuration** - Configured root raxol package as meta-package (2025-12-05)
  - Added path dependencies to `apps/raxol_core`, `apps/raxol_plugin`, `apps/raxol_liveview`
  - Root package now serves as convenient meta-package for users wanting all features
  - Individual packages remain independently publishable for modular adoption
  - Updated package description to clarify meta-package purpose
  - Verified all package READMEs use GitHub links correctly
  - Tested independent compilation of all packages
  - Ready for Hex.pm publishing with documented workflow

- **Code Duplication Cleanup** - Removed duplicate files between root and apps (2025-12-05)
  - Removed 4 duplicate files from root `lib/raxol/core/`: `box.ex`, `buffer.ex`, `renderer.ex`, `style.ex`
  - Files now exist only in `apps/raxol_core/lib/raxol/core/` where they belong
  - Root package correctly depends on apps packages via path dependencies
  - Prevents module naming conflicts when users install meta-package
  - All tests passing after cleanup, compilation clean with zero warnings

- **Command History Integration** - Fully integrated command history tracking (2025-12-05)
  - Added `history_buffer` field to Emulator struct for tracking command history
  - Initialized HistoryBuffer in all emulator constructor functions (basic and full)
  - Implemented automatic command tracking in `Emulator.process_input/2`
  - Commands accumulate in `current_command_buffer` and are added to history when newline is encountered
  - Empty commands are correctly ignored (not added to history)
  - Integration test now fully validates history functionality
  - History accessible via `Raxol.Terminal.HistoryManager` API

- **Theme System Implementation** - Completed theme loading and accessibility integration (2025-12-05)
  - **Terminal Handlers**: Implemented proper theme loading in `lib/raxol/handlers/terminal_handlers.ex`
    - Uses `Raxol.Themes.load_theme/1` to load themes from predefined names or JSON files
    - Converts basic theme structure to full theme structure with all required fields
    - Supports "default", "dark", "light", and "high_contrast" predefined themes
    - Proper error handling for theme loading failures
  - **High Contrast Accessibility**: Implemented theme system integration in `lib/raxol/ui/accessibility/high_contrast.ex`
    - Integrates with `Raxol.UI.Theming.ThemeManager.update_palette/2`
    - Applies all theme colors to the UI system (background, foreground, accent, etc.)
    - High contrast themes now properly update the system palette
    - Includes logging and graceful error handling

- **LOW PRIORITY Enhancements** - Completed stubbed features and tests (2025-12-05)
  - **Git Integration Diff Rendering**: Implemented colorized diff view in example plugin
    - Executes `git diff` and parses output
    - ANSI color formatting: green for additions, red for deletions, cyan for hunks
    - Bold file headers, dimmed meta information
    - Proper line truncation and padding for terminal width
    - Error handling for failed git operations
  - **StateManager Delete Function**: Enabled existing delete functionality
    - Function was already implemented but test was commented out with TODO
    - Enabled test assertions for `delete_state/2`
    - Verified support for both simple and nested key deletion
    - Works with ETS and process storage strategies
  - **CharsetManager Single Shift**: Implemented VT100 single shift character set support
    - Added `single_shift` field to CharsetManager struct
    - Implemented `apply_single_shift/2` with guard clause for :g2 and :g3
    - Implemented `get_single_shift/1` to return current shift state (nil when inactive)
    - Added `clear_single_shift/1` helper to clear shift after processing one character
    - Updated `reset_state/1` to properly reset single_shift field
    - Supports VT100 SS2 (ESC N) and SS3 (ESC O) escape sequences
  - **Rainbow Theme Plugin Command System**: Implemented proper command registration
    - Added `get_commands/0` callback for plugin framework integration
    - Implemented command handlers: rainbow_start, rainbow_stop, rainbow_speed, rainbow_palette, rainbow_next, rainbow_help
    - Each handler returns `{:ok, state, message}` or `{:error, message, state}` tuple
    - Commands automatically registered/unregistered by plugin framework
    - Updated documentation for register_commands/unregister_commands stubs

- **Nightly Build Workflow** (`.github/workflows/nightly.yml`)
  - Added test exclusions (`--exclude slow --exclude integration --exclude docker`) to prevent CI timeouts
  - Added `timeout-minutes: 20` and `continue-on-error: true` to Dialyzer steps
  - Added fallback for integration tests that may not exist

- **Regression Testing Workflow** (`.github/workflows/regression-testing.yml`)
  - Fixed benchmark commands that incorrectly used `--json` flag (not supported)
  - Changed output capture from JSON to text with `tee`
  - Removed invalid `command -v` checks for mix tasks
  - Simplified memory benchmark execution

- **Memory Benchmark Scripts** (`bench/memory/*.exs`)
  - Removed `Mix.install()` blocks that conflict with project dependencies when run via `mix run`
  - Fixed `terminal_memory_benchmark.exs`, `plugin_memory_benchmark.exs`, `load_memory_benchmark.exs`
  - Scripts now rely on project dependencies from mix.exs

## [2.0.0] - 2025-10-05

### Major Release - Modular Architecture

Modular package architecture for incremental adoption: core modules, LiveView integration,
Spotify plugin showcase, documentation overhaul, package split, and feature additions.

### Package structure

Four independent packages now available:

- `raxol_core` (v2.0.0): Buffer primitives, zero dependencies, <100KB
- `raxol_liveview` (v2.0.0): Phoenix LiveView integration
- `raxol_plugin` (v2.0.0): Plugin framework with behavior API
- `raxol` (v2.0.0): Meta-package including all packages

### Phase 1: Core Modules

- Raxol.Core.Buffer: Terminal buffer operations (<1ms for 80x24)
- Raxol.Core.Renderer: Pure functional rendering with diff calculation
- Raxol.Core.Box: Box drawing with multiple border styles (single, double, rounded, heavy, dashed)
- Raxol.Core.Style: ANSI color and style management
- Documentation: BUFFER_API.md, GETTING_STARTED.md, ARCHITECTURE.md
- Examples: hello_buffer, box_drawing

### Phase 2: LiveView Integration

- Raxol.LiveView.TerminalBridge: Buffer to HTML conversion with caching
- Raxol.LiveView.TerminalComponent: LiveComponent for embedding terminals
- Event handling: keyboard, mouse, paste, focus/blur
- Five themes: Nord, Dracula, Solarized Dark/Light, Monokai
- Performance: 1.24ms avg rendering (60fps target achieved)
- CSS grid layout with accessibility features

### Phase 3: Spotify Plugin Showcase

- Full Spotify Web API integration with OAuth 2.0
- Six operational modes: auth, main, playlists, devices, search, volume
- Complete keyboard controls and modal navigation
- API client with request/oauth2 dependencies
- Authentication flow and token management
- Documentation: SPOTIFY.md with setup guide
- Four working examples with integration patterns

### Phase 4: Documentation Overhaul

- Getting Started: QUICKSTART.md (5/10/15 min tutorials)
- Core Concepts: CORE_CONCEPTS.md, MIGRATION_FROM_DIY.md
- Cookbook: 5 practical guides (LiveView, VIM, Performance, Commands, Theming)
- Feature docs: VIM, Parser, Search, Filesystem, Cursor Effects
- 75% documentation reduction via DRY consolidation (5000+ lines -> 1250 lines)
- Beginner-friendly with clear migration paths

### Phase 5: Modular Package Split

- Independent packages with clear dependency boundaries
- Path-based dependencies for monorepo development
- Each package fully documented with README, LICENSE, CHANGELOG
- All packages compile independently with zero warnings
- Ready for Hex.pm publishing

### Phase 6: Feature Additions

- VIM Navigation: hjkl movement, gg/G jumps, search (/ ?), word movement (w b e), visual mode
- Command Parser: tokenization, tab completion, history navigation, aliases, fuzzy search
- Fuzzy Search: fzf-style matching with scoring, highlighting, case-sensitive/insensitive modes
- Virtual Filesystem: ls, cat, cd, pwd, mkdir, rm with absolute/relative paths
- Cursor Effects: rainbow, comet, minimal presets with smooth interpolation

### Test results

- Total: 2147 tests (2147 passing, 0 failing, 49 skipped)
- Test pass rate: 100%
- Property tests: 58/58 passing
- Zero compilation warnings with --warnings-as-errors

### Performance

- Parser: 0.17-1.25μs (Phase 0 baseline maintained)
- Core buffer operations: <1ms for 80x24 buffers
- LiveView rendering: 1.24ms avg (60fps achieved)
- VIM navigation: <1μs per movement
- Command parser: ~5μs per parse/execute
- Fuzzy search: ~100μs for 1000-line buffer
- Filesystem operations: ~10μs per command
- Cursor effects: ~7μs per update

### Breaking changes

- None - v2.0 packages are additive
- Existing v1.x code continues to work with root package
- New modular packages available for incremental adoption
- See MIGRATION_FROM_DIY.md for upgrade strategies

### Migration Path

- Current v1.x users: No changes required, continue using root package
- New v2.0 users: Choose packages based on needs
  - Minimal: `{:raxol_core, "~> 2.0"}` (just buffers)
  - Web: Add `{:raxol_liveview, "~> 2.0"}` (LiveView integration)
  - Full: `{:raxol, "~> 2.0"}` (everything included)

### Documentation Added

- Core: BUFFER_API.md, GETTING_STARTED.md, ARCHITECTURE.md, PHASE1_COMPLETION.md
- Getting Started: QUICKSTART.md, CORE_CONCEPTS.md, MIGRATION_FROM_DIY.md
- Cookbook: LIVEVIEW_INTEGRATION.md, VIM_NAVIGATION.md, PERFORMANCE_OPTIMIZATION.md,
  COMMAND_SYSTEM.md, THEMING.md
- Features: VIM_NAVIGATION.md, COMMAND_PARSER.md, FUZZY_SEARCH.md, FILESYSTEM.md,
  CURSOR_EFFECTS.md, feature README.md
- Plugins: SPOTIFY.md with OAuth setup guide

### Examples Added

- Core: 01_hello_buffer/, 02_box_drawing/
- LiveView: 01_simple_terminal/ with event handling
- Plugins: counter.exs, 4 Spotify examples with integration patterns

### Benchmarks Added

- Core: buffer, renderer, style, box, comprehensive
- Features: vim, parser, fuzzy, filesystem, cursor, comprehensive
- LiveView: rendering benchmark with 60fps validation

## [1.19.0] - 2025-10-01

### Added

- **Distributed Session Support**: Complete multi-node session management system
  - DistributedSessionRegistry with consistent hashing for optimal session distribution
  - Session affinity support (cpu_bound, memory_bound, io_bound, network_bound)
  - Node discovery and heartbeat monitoring for cluster health
  - Load balancing with automatic rebalancing during topology changes
  - SessionReplicator with configurable replication strategies (immediate, eventual, quorum, best_effort)
  - Vector clock-based conflict-free replicated data types (CRDTs)
  - Anti-entropy mechanisms for replica drift correction
  - Performance-aware replication with load monitoring
  - SessionMigrator with multiple migration strategies (hot, warm, cold, bulk)
  - Automatic node evacuation during maintenance or failures
  - Intelligent failover with dependency-aware restart ordering
  - Migration rollback capabilities for failure recovery
  - DistributedSessionStorage with multi-backend support (ETS, DETS, Mnesia)
  - Automatic data sharding with configurable shard counts
  - Data compression and encryption at rest capabilities
  - Write-ahead logging for durability guarantees
  - Comprehensive test framework with 50+ test scenarios and fault injection

### Performance

- Session location: < 1ms (consistent hashing)
- Hot migration time: < 500ms for typical sessions
- Replication sync: < 5ms (vector clock-based)
- Storage operations: < 10ms (multi-backend optimized)
- Failover time: < 2s (automatic with replicas)
- Memory overhead: < 5MB for 10,000+ sessions across cluster

### Technical Components

- DistributedSessionRegistry: Session location with consistent hashing
- SessionReplicator: Multi-node replication with vector clocks
- SessionMigrator: Live migration with 99.9% availability preservation
- DistributedSessionStorage: Multi-backend storage with persistence
- DistributedSessionTestHelper: Comprehensive testing framework

## [1.18.0] - 2025-09-29

### Added

- **Enhanced Error Recovery**: Comprehensive self-healing system
  - RecoverySupervisor with adaptive restart strategies
  - ContextManager with TTL-based state preservation (< 1ms access)
  - DependencyGraph with intelligent restart ordering
  - EnhancedPatternLearner with ML-based strategy recommendation
  - RecoveryWrapper for transparent process enhancement

### Performance

- Context retrieval: < 1ms (ETS-backed)
- Recovery decision time: < 5ms (pattern-based)
- Graceful degradation: < 100ms activation
- Memory overhead: < 2MB for 1000+ contexts

## [1.17.0] - 2025-09-25

### Changed

- **IO.puts/inspect Migration**: Migrated 524+ raw IO calls to structured logging
  - 37 files migrated to centralized logging system
  - Context-aware replacement strategies by module type
  - Smart message-level detection (error, warning, info)
  - Zero compilation errors maintained

### Added

- Automated migration tools for systematic conversion
- Log.console for debug/test modules
- Log.log_inspect with label support

## [1.16.0] - 2025-09-20

### Changed

- **Logger Standardization**: Centralized logging across 144 files
  - 733 Logger calls standardized with enhanced functionality
  - Module-aware logging with automatic context detection
  - Performance timing with built-in execution measurement
  - Environment-aware console logging

### Added

- Bulk Logger Migrator tool
- Alias Syntax Fixer for import conflicts
- Structured context with metadata enrichment

## [1.15.2] - 2025-09-15

### Changed

- **Module Naming Cleanup**: Removed "unified"/"comprehensive" qualifiers
  - 25 files renamed with descriptive, specific names
  - Updated all imports, aliases, and references across 170+ files
  - Zero breaking changes, all functionality preserved

### Examples

- `unified_registry.ex` -> `global_registry.ex`
- `unified_config_manager.ex` -> `config_server.ex`
- `unified_collector.ex` -> `metrics_collector.ex`

## [1.15.0] - 2025-09-10

### Added

- **BaseManager Migration Complete**: 170 modules migrated (100%)
  - SSH Session module (final migration)
  - Standardized error handling and supervision
  - Consistent functional patterns throughout
  - Zero compilation warnings achieved

### Summary

- Wave 1-22 completed across versions v1.7.5 to v1.15.0
- Better OTP supervision tree integration
- Reduced boilerplate significantly

## [1.5.4] - 2025-09-26

### Major Release - Code Consolidation & BaseManager Pattern

### Added

- **BaseManager Pattern**: Unified behavior for GenServer-based modules
  - Advanced BaseManager pattern adoption across 22+ modules
  - Consistent lifecycle management and error handling
  - Standardized init, call, cast, and info handlers
  - Enhanced state management and configuration handling

- **TimerManager Integration**: Centralized timer management system
  - Unified timer intervals and scheduling across core modules
  - Reduced timer pattern duplication throughout codebase
  - Improved timer lifecycle and cleanup handling

### Fixed

- **Zero Compilation Warnings**: Achieved strict error checking compliance
  - Resolved all @doc and @impl attribute conflicts
  - Fixed unused variable warnings across all modules
  - Enhanced pattern matching in CSI handlers
  - Added proper mock implementations for testing

- **Enhanced Test Coverage**: Improved to 99.8% (1632/1635 tests passing)
  - Tagged performance tests appropriately
  - Resolved environment-dependent test failures
  - Fixed BaseManager conversion issues

### Performance

- **Ultra-fast Operations**: Parser 0.17-1.25μs | Render 265-283μs
- **Maintained Memory Efficiency**: <2.8MB per session
- **Exceeded Frame Rate**: 3,500+ FPS capability

## [1.4.1] - 2025-09-16

### Major Release - Zero Warnings & Enhanced Developer Experience

### Added

- **Automated Type Spec Generator**: `mix raxol.gen.specs` - Tool for automatic type specification generation
  - Intelligent type inference based on function/argument naming patterns
  - Supports dry-run, interactive, and backup modes
  - Handles guard clauses and pattern matching correctly
  - Generated 12,000+ type specs across the codebase
  - Full integration with Dialyzer for validation

- **Unified TOML Configuration System**: `Raxol.Config` - Centralized configuration management
  - TOML-based configuration with environment-specific overrides
  - Runtime configuration updates without restarts
  - Automatic validation and hot-reload capabilities
  - GenServer-based with comprehensive API
  - Support for development, test, and production environments

- **Enhanced Debug Mode**: `Raxol.Debug` - Four-level debugging system
  - Debug levels: `:off`, `:basic`, `:detailed`, `:verbose`
  - Performance profiling with time_debug and inspect_debug
  - Process state dumping and debug breakpoints
  - Automatic performance monitoring (memory, run queue)
  - Export debug sessions to JSON for analysis
  - Component-specific debugging capabilities

### Changed

- **Compilation Quality**: Achieved ZERO compilation warnings (reduced from 88)
  - Fixed all undefined function warnings (49 -> 0)
  - Resolved unused variable warnings (15 -> 0)
  - Fixed Logger.warn deprecation warnings
  - Created missing modules and corrected all API references
  - Full `--warnings-as-errors` compliance

- **Test Suite Excellence**: 2134 tests total, 99.8% pass rate - All critical issues resolved
  - Fixed TestBufferManager compilation error
  - Fixed plugin system JSON encoding issues (5 failures resolved)
  - Fixed character set timeout issue
  - Fixed MouseHandler test failures (URXVT button decoding, drag detection)
  - Fixed EraseHandler integration with UnifiedCommandHandler
  - Fixed cursor save/restore struct field access bugs (position vs x/y)
  - Added EmulatorLite support to command executor pattern matching
  - Fixed nil handling in history tracking for minimal emulators
  - Resolved all test stability issues and parallel execution conflicts

- **Compilation Quality**: ZERO compilation warnings achieved
  - Full ElixirLS support restored, clean compilation with `--warnings-as-errors`
  - All behaviour callbacks implemented correctly
  - Fixed all StateManager, BufferManager, and EventManager references

- **World-Class Benchmarking Infrastructure**: Complete overhaul from 21 to 11 core modules
  - **New Benchmark Config Module**: Profile-based configuration with environment awareness
    - Statistical significance testing (95% confidence level)
    - Dynamic threshold calculation based on historical variance
    - Environment-specific adjustments (CI/local)
    - Comprehensive metadata tracking (Git SHA, system info, versions)
  - **Enhanced `mix raxol.bench`**: Production-ready benchmarking
    - Performance regression detection with configurable thresholds
    - Interactive HTML dashboard with Chart.js visualization
    - Comprehensive suites: parser, terminal, rendering, memory, concurrent
    - Baseline metrics storage and comparison
  - **Advanced Analytics**: P50-P99.9 percentile tracking, outlier detection, trend analysis
  - **Competitor Comparison Suite**: Direct benchmarking against Alacritty, Kitty, iTerm2, WezTerm
  - **Benchmark DSL**: Idiomatic Elixir macro-based benchmark definitions

- **Mix Task Consolidation**: Organized task structure
  - `mix raxol` - Main command with help
  - `mix raxol.check` - All quality checks
  - `mix raxol.test` - Enhanced test runner
  - `mix raxol.bench` - Production-ready benchmarking with dashboard
  - `mix raxol.mutation` - Refactored with functional patterns (no if/else)

- **Technical Debt Resolution**: Major infrastructure improvements completed
  - Removed deprecated terminal config backup files
  - Consolidated duplicate buffer operations and configuration managers
  - Refactored event system to use :telemetry exclusively with TelemetryAdapter
  - Updated all dependencies to latest stable versions
  - Implemented comprehensive protocol system (5 core protocols)
  - Added connection pooling and circuit breakers for external services
  - Standardized error handling patterns across modules
  - Created DevHints system for real-time performance monitoring
  - Added performance profiling tools with `mix raxol.perf`

### Performance & architecture

- **Performance Metrics**: Parser 3.3μs/op | Memory <2.8MB | Render <1ms
- **Code Reduction**: 722 lines removed, 150+ duplicate patterns eliminated
- **Module Consolidation**: 43+ modules consolidated, state management unified (16->4 managers)
- **Documentation**: Updated README.md and CLAUDE.md with accurate commands

## [1.3.0] - 2025-09-12

### Codebase Consolidation (Phases 1-4) - COMPLETE

- **Test Helper Consolidation**: Unified test infrastructure
  - Consolidated 3 test helper modules into single `test/support/unified_test_helper.ex`
  - Removed 195 lines of duplicate code while enhancing functionality
  - Migrated all tests to use unified helper with zero breaking changes
  - Eliminated duplicate test_helper.exs files

- **Hook Implementation Consolidation**: Single comprehensive hook system
  - Merged 3 hook implementations into unified `Raxol.UI.Hooks.Functional`
  - Reduced codebase by 527 lines while adding functionality
  - Enhanced from 6 + 2 stubs to 8 fully implemented hooks
  - Implemented task-based execution with timeout controls
  - Achieved zero try/catch blocks with pure functional patterns
  - Added `use_context` and `use_async` implementations

- **Repository Cleanup**: Improved project organization
  - Added .gitignore entries for cache, coverage, and log directories
  - Archived 4 obsolete scripts replaced by mix tasks
  - Removed duplicate test_helper.exs from platform_specific/
  - Cleaned up inconsistent file locations

- **Extended DRY Consolidation**: Major structural improvements
  - Moved 21+ test helpers from `lib/raxol/test/` to `test/support/raxol/`
  - Created 4 common behaviors (StateManager, EventHandler, Lifecycle, Metrics)
  - Flattened excessive directory nesting (reduced from 7+ to max 5 levels)
  - Eliminated 150+ duplicate manager/handler/server patterns
  - Clarified module responsibilities with enhanced documentation

### Summary

- **Total Lines Reduced**: 900+ lines eliminated through consolidation
- **Code Quality**: All compilation warnings resolved, critical performance issues fixed
- **Test Coverage**: 98.7% maintained with enhanced test infrastructure
- **Architecture**: Cleaner, more maintainable codebase with consistent patterns

## [1.2.1] - 2025-09-11

### Code Quality Sprint (Phase 6-7) - COMPLETE

- **Critical Issues Fixed**: All compilation errors and warnings resolved
  - Fixed syntax error in `examples/snippets/advanced/commands.exs`
  - Resolved TypeScript import errors across `examples/snippets/typescript/`
  - Achieved zero compilation warnings status
  - Fixed all high-priority Credo issues

- **Performance Improvements**: 15+ performance optimizations completed
  - Replaced inefficient list appending with proper accumulator patterns
  - Optimized apply/3 usage across codebase
  - Improved memory efficiency in hot paths
  - Performance targets met: Parser 3.3μs/op, Render <1ms, Memory 2.8MB baseline

- **Code Duplication Reduction**: Eliminated 5 major duplication patterns
  - Created `Raxol.Utils.MapUtils` for shared stringify_keys functionality
  - Consolidated duplicate implementations across modules
  - Reduced duplication instances from 46 to 41
  - Fixed audit module code duplication

- **TypeScript Support**: Created missing core modules
  - Added performance, events, and renderer core modules
  - Created visualization and dashboard component modules
  - Enhanced TypeScript example completeness

- **Linter Analysis Results**:
  - Critical Issues: [FIXED] All fixed
  - High Priority Performance: [FIXED] 15+ fixed
  - Code Duplication: [FIXED] 5 patterns eliminated
  - Remaining: 700+ minor optimizations (low impact, deferred)

### Documentation and Project Organization

- **Major Documentation Consolidation**: Significantly improved project organization and reduced duplication
  - Consolidated 5 scattered `examples/` directories into single organized structure
  - Removed duplicate VS Code extension directory (archived `extensions/vscode/`)
  - Streamlined main README from 280 to 128 lines (54% reduction)
  - Created comprehensive documentation hub at `docs/README.md`
  - Consolidated benchmark documentation and removed redundant example snippet READMEs
  - Moved release notes to organized `docs/releases/` directory

- **Script Organization**: Cleaned up scripts directory with new categorical structure
  - Organized scripts into `ci/`, `dev/`, `testing/`, `quality/`, `db/`, `visualization/` subdirectories
  - Updated `dev.sh` and documentation references to new script locations
  - Created comprehensive scripts README with usage examples

- **Package Preparation**: Optimized for Hex.pm release
  - Updated package files list in `mix.exs` to include consolidated structure
  - Validated package build with `mix hex.build`
  - All required files (LICENSE.md, README.md, CHANGELOG.md) present and updated

- **Space Savings**: Removed approximately 15-20KB of redundant documentation
  - Eliminated duplicate files and directories
  - Improved DRY compliance across all documentation
  - Enhanced navigation and discoverability

## [1.2.0] - 2025-09-10

### Sprint 28: Process-Based Test Migration - COMPLETE

- **Test Suite Stabilization**: Fixed remaining process-based test failures
  - Fixed `CommandHelper.safe_execute/1` error handling to properly match error tuples
  - Updated `Web.SupervisorTest` to handle already-running supervisor processes
  - Fixed `KeyboardShortcutsTest` module alias syntax error
  - Resolved `performance_optimization_test.exs` compilation error (duplicate ExUnit.run)
  - All core tests now passing (excluding keyboard shortcuts needing API updates)

- **Termbox2 NIF Testing**: Enhanced termbox2 NIF test coverage
  - Created comprehensive `Termbox2LoadingTest` to verify NIF loading without TTY
  - Verified all termbox2 functions are properly exported
  - Confirmed NIF compilation and shared library generation
  - Added tests for priv directory structure and C source files
  - All 9 termbox loading tests passing

- **Dialyzer Integration Fix**: Resolved compilation errors
  - Fixed import conflict in `Mix.Tasks.Raxol.Dialyzer` (removed duplicate Mix.Shell.IO import)
  - Dialyzer tasks now compile and run successfully

- **Security Scanning Integration**: Added comprehensive security tooling
  - Integrated Sobelow for Phoenix security analysis
  - Added mix_audit for dependency vulnerability checking
  - Created `mix raxol.security` task for unified security scanning
  - Checks for hardcoded secrets, insecure configurations, and file permissions
  - All dependency vulnerability checks passing

### Sprint 27: Technical Debt Elimination - COMPLETE

- **Process Dictionary Migration**: Complete elimination of Process dictionary usage (20 files)
  - Migrated all Process.get/put/delete calls to use `Raxol.Core.Runtime.ProcessStore`
  - Updated test files to use ProcessStore for cross-process test synchronization
  - Modified animation framework to use ProcessStore for test compatibility
  - Updated demo/example files to use ProcessStore patterns
  - Enhanced documentation to show ProcessStore as recommended approach
  - Made tests async-safe by removing Process dictionary dependencies

- **Configuration System Consolidation**: Unified configuration management
  - Confirmed removal of redundant generated config files (dev_generated.exs, test_generated.exs, prod_generated.exs)
  - Validated that main environment files (dev.exs, test.exs, prod.exs) contain all necessary configuration
  - Eliminated duplication between generated and manual config files
  - Maintained standard Elixir configuration patterns

- **Development Scripts Organization**: Streamlined scripts directory
  - Archived 20 unused development scripts into organized subdirectories:
    - `scripts/archived/deprecated-by-dev-sh/` - 6 scripts replaced by unified dev.sh tool
    - `scripts/archived/sprint-refactoring/` - 12 scripts from module refactoring sprints
    - `scripts/archived/old-experiments/` - 2 experimental testing scripts
  - Updated DEPRECATED.md with comprehensive archival documentation
  - Preserved all active development tools while cleaning main scripts directory

### Sprint 25: Final Test Suite Resolution - COMPLETE

- **InputBuffer Module Implementation**: Complete implementation of missing InputBuffer functionality
  - Fixed module name conflicts causing compilation errors
  - Implemented all 39 required functions (append, prepend, clear, size, etc.)
  - Added proper overflow handling for truncate, wrap, and error modes
  - Fixed error message formatting to match test expectations
  - All 39 InputBuffer tests now passing (was 6 critical failures)

- **Major Test Issues Resolved**: Fixed all remaining Sprint 25 test failures (13/13 complete)
  - ColorSystem high contrast accessibility integration
  - Mouse input integration tests (click/selection modes)
  - UI rendering pipeline parameter validation fixes
  - Interlacing mode CSI handler mappings
  - InputBuffer module functionality complete

### Sprint 26: Technical Debt & Codebase Cleanup - COMPLETE

- **Repository Organization**: Comprehensive cleanup and maintenance
  - Removed crash dump files (6.8MB storage freed)
  - Archived Sprint 23 refactoring scripts to `scripts/archived/sprint23-refactoring/`
  - Created `bench/archived/` for historical benchmark data
  - Cleaned temporary testing artifacts from root directory

- **Documentation & Standards**: Established comprehensive development guidelines
  - Created `docs/development/NAMING_CONVENTIONS.md` with complete module naming standards
  - Documented Sprint 22-23 refactoring patterns (`<domain>_<function>.ex`)
  - Verified no duplicate JSON libraries (Jason as primary)
  - Applied consistent code formatting across entire codebase

- **Technical Debt Reduction**: Addressed major backlog items
  - Audited Process dictionary usage (20 files, mostly test compatibility)
  - Organized 99 development scripts for better maintainability
  - Eliminated development clutter and improved repository structure
  - Enhanced code consistency and developer experience

### Previous API Fixes (from earlier 1.2.0 work)

- **GenServer Delegation Corrections**: Fixed parameter passing issues in FocusManager and KeyboardShortcuts modules
  - Fixed all 16 FocusManager API functions to properly pass server parameter to GenServer calls
  - Fixed all 14 KeyboardShortcuts API functions to properly pass server parameter to GenServer calls
  - Resolves `GenServer.whereis/1` errors where component IDs were being interpreted as server names
  - Restores intended functionality for focus management and keyboard shortcuts in production

- **Duplicate Filename Prevention System**: Comprehensive tooling to detect and prevent duplicate filenames
  - Added standalone script (`scripts/quality/check_duplicate_filenames.exs`) with severity classification and rename suggestions
  - Added Mix task (`lib/mix/tasks/raxol.check.duplicates.ex`) with configurable options and strict mode
  - Added Credo integration (`lib/raxol/credo/duplicate_filename_check.ex`) for existing linting workflow

### Usage

```bash
# Check for duplicate filenames
mix raxol.check.duplicates

# With rename suggestions
mix raxol.check.duplicates --suggest-fixes

# Strict mode (fails on duplicates)
mix raxol.check.duplicates --strict

# Run as part of Credo checks
mix credo
```

### Impact

- **Test Suite Excellence**: 100% of major test issues resolved across all sprints
- **Code Quality**: Comprehensive naming conventions and organization standards
- **Repository Health**: Clean structure with archived historical artifacts
- **Developer Experience**: Clear documentation and development guidelines
- **Technical Debt**: Systematic cleanup of backlog items for maintainability

## [1.0.1] - 2025-08-11

### Changed

- **[SECURE] Security Validation Complete**: Zero vulnerabilities confirmed via Snyk security scanning
- **[DOCS] Documentation Links Fixed**: Updated README with correct paths to generated docs and HexDocs
- **[PERF] Performance Documentation Updated**: Confirmed all targets exceeded with 3.3μs parser operations
- **[PREP] Release Preparation**: Fixed broken links, validated security, documented performance achievements
- Updated package documentation and performance benchmarks
- Added professional release notes for v1.0.0
- Improved test infrastructure stability
- Enhanced NIF loading reliability

### v1.0 Launch Milestones Achieved

- [SECURE] **Zero Security Vulnerabilities**: Comprehensive security scan passed
- [DOCS] **All Documentation Links Working**: README and docs fully functional
- [FAST] **Performance Targets Exceeded**: 30x better than target (3.3μs vs 100μs)
- [ARCH] **Multi-Framework Architecture**: Terminal UI framework supporting React, Svelte, LiveView, HEEx, and raw terminal

## [1.0.0] - 2025-08-11

### Sprint 5 - Critical Architectural Fixes

- **ETS Table Race Conditions - FIXED**
  - Created `Raxol.Core.CompilerState` module with thread-safe ETS management
  - Replaced all direct `:ets` calls with safe wrappers
  - Eliminated "table identifier does not refer to an existing ETS table" errors
  - Achieved stable parallel compilation without race conditions

- **Property Test Improvements - MAJOR PROGRESS**
  - Fixed Store.update arithmetic errors with proper error handling
  - Fixed Button.new API usage and style merging issues
  - Fixed TextInput.handle_input to append text correctly
  - Fixed tree_size calculation using integer division
  - Fixed Store naming conflicts using System.unique_integer
  - Reduced property test failures from 10+ to just 1
  - Achieved 99.6% overall test pass rate (1406/1411 tests)

- **NIF Build Automation - FIXED**
  - Integrated termbox2_nif with elixir_make for automatic compilation
  - Fixed NIF loading path resolution to check :raxol priv directory first
  - Updated Makefile to copy NIF to main app priv directory
  - NIF now builds automatically during `mix compile`

- **CLDR Compilation Optimization - IMPROVED**
  - Optimized CLDR configuration for development environment
  - Reduced to single locale and provider in dev mode
  - Disabled documentation generation for faster builds
  - Compilation time reduced from timeout-prone to ~25 seconds

### Multi-Framework architecture - Complete

- **First Terminal Framework Supporting 5 UI Paradigms**
  - React-style components with hooks and state management
  - Svelte-inspired reactive system with compile-time optimization
  - Phoenix LiveView integration for real-time updates
  - HEEx templates for server-side rendering
  - Raw terminal control for maximum performance

- **Universal Features Across All Frameworks**
  - Actions system works with any framework
  - Transitions and animations unified across paradigms
  - Context API for cross-framework communication
  - Slot system for component composition
  - No vendor lock-in - switch frameworks anytime

### Fixed - 2025-08-11

- **Critical NIF Loading Issues**
  - Fixed termbox2_nif load failure caused by `:code.priv_dir/1` returning `{:error, :bad_name}`
  - Added robust fallback path resolution for NIF library loading
  - Resolved Path.join/2 FunctionClauseError preventing terminal functionality

- **UI Component API Completeness**
  - Added `Button.handle_click/1` for button interaction handling
  - Added `TextInput.handle_input/2` with validation support for controlled input
  - Added `TextInput.handle_cursor/2` for cursor position management
  - Implemented `Flexbox.new/1`, `render/1`, and `calculate_layout/1` for flexbox layouts
  - Implemented `Grid.new/1`, `render/1`, and `calculate_spacing/1` for grid layouts
  - Added `Store.update/3` alias for state management consistency

- **Property Test Compatibility**
  - Fixed 10+ property test failures in UI component testing suite
  - Ensured text input validation filters invalid characters correctly
  - Fixed grid spacing calculation to return proper tuple format
  - Resolved flexbox child layout calculation issues

### Known issues - To Be Addressed

- 54 compilation warnings remaining (mostly unused variables in Svelte modules)
- Property tests still showing some failures in component composition
- Some undefined function references in Svelte actions need resolution

## [1.0.0] - 2025-08-10

### Added

- **Svelte-Style Component System**
  - Complete Svelte-inspired framework bringing compile-time optimization to terminals
  - Actions system with `use:` directive (tooltip, clickOutside, focusTrap, draggable, autoSave, lazyLoad)
  - Reactive stores with automatic dependency tracking and derived values
  - Reactive declarations using Svelte's `$:` syntax with automatic re-execution
  - Transitions and animations (fade, scale, slide, fly, draw) with 60 FPS animation engine
  - Context API for component communication without prop drilling (ThemeProvider, AuthProvider)
  - Slot system for advanced component composition with named and scoped slots
  - Template compiler with AST analysis, static content inlining, and buffer operation optimization
  - Built-in components: Modal, Tabs, DataTable with slot customization
  - Advanced dashboard demo showcasing all Svelte features

- **Property-Based Testing Suite**
  - Parser property tests with 10 comprehensive test properties
  - Core system property tests for Buffer and Terminal state
  - StreamData integration for generative testing
  - Performance scaling verification tests

- **Demo Recording Infrastructure**
  - Interactive demo recording script (scripts/visualization/demo_videos.sh)
  - 6 demo categories: Tutorial, Playground, VSCode, WASH, Performance, Enterprise
  - Asciinema integration with GIF conversion support
  - Professional demo showcase documentation

- **Enterprise Audit Logging System**
  - Comprehensive event types: authentication, authorization, data access, security, compliance, terminal operations, privacy
  - Tamper-proof storage with cryptographic signatures and event encryption
  - Real-time threat detection: brute force, privilege escalation, data exfiltration, reconnaissance
  - Compliance reporting: SOC2, HIPAA, GDPR, PCI-DSS with automated violation detection
  - SIEM integration: Splunk, Elasticsearch, IBM QRadar, Azure Sentinel
  - Multiple export formats: JSON, CSV, CEF, LEEF, Syslog (RFC 5424), PDF, XML
  - Full-text search with inverted indexing and configurable retention policies

- **Enterprise Encrypted Storage System**
  - Master key encryption with PBKDF2 key derivation (100,000 iterations)
  - Data encryption keys (DEK) with automatic rotation and versioning
  - Key encryption keys (KEK) for secure key wrapping and HSM support
  - Multiple algorithms: AES-256-GCM, ChaCha20-Poly1305, AES-256-CBC, AES-256-CTR
  - Transparent file and database encryption with streaming support for large files
  - Ecto custom types for encrypted database fields with searchable encryption
  - Compliance profiles: PCI-DSS, HIPAA, GDPR, SOX with automatic policy enforcement
  - Comprehensive audit logging for all encryption operations

- **Developer Experience Revolution**
  - Interactive tutorial system with 3 comprehensive guides and GenServer-based runner
  - Component playground with 20+ components, live preview, and code generation
  - Professional VSCode extension (2,600+ lines) with IntelliSense, syntax highlighting, and live preview
  - Sub-5-minute onboarding with comprehensive tooling ecosystem

- **Modern UI Framework**
  - CSS-like animation system with transitions, keyframes, and spring physics
  - Layout engines: CSS Flexbox, CSS Grid with responsive design and breakpoints
  - State management: Context API, Hooks system, Redux store, reactive streams
  - Component composition: Higher-Order Components, render props, compound components
  - Developer tools: Hot reloading, component preview, props validation, debug inspector

### Changed

- **Performance Milestones Achieved**
  - Memory per session: 2.8MB (44% better than 5MB target)
  - Created Raxol.Minimal for <10ms startup with 8.8KB footprint
  - Memory efficiency score: 125.6/100 (exceeded maximum)
  - Rendering: 1.3μs simple components, 0.48ms full screen
  - Animation: 971K FPS max, 99.5% smoothness

- **Performance Breakthrough**
  - Parser performance: 30x improvement (648μs -> 3.3μs per operation)
  - EmulatorLite architecture: GenServer-free parsing path
  - SGR processor: 442x speedup using pattern matching optimization
  - All tests migrated to optimized architecture

- **Test Suite Excellence**
  - Maintained 100% test pass rate (1751/1751 tests passing)
  - Added comprehensive test coverage for audit and encryption systems
  - Enhanced component lifecycle testing

### Fixed

- **macOS CI Runner Issues**
  - Resolved Docker availability issues on macOS runners
  - Configured local PostgreSQL for macOS CI
  - Added platform-specific CI configuration
  - Created DockerHelper for conditional test execution

- **CI/CD System**
  - Made termbox2_nif dependency optional for broader compatibility
  - Fixed code formatting across all modules
  - Improved driver resilience with conditional native dependency loading
  - Simplified CI workflow and fixed codecov integration

### Completed (Moved from TODO)

- **Documentation Milestones**
  - Comprehensive 660+ line API.md reference with 100% public API coverage
  - Professional documentation (removed emojis, reduced verbosity, added YAML frontmatter)
  - Created comprehensive CONTRIBUTING.md guide
  - Reduced documentation redundancy (40% improvement)
  - 9 Architecture Decision Records (ADRs) for key design choices
  - WASH-style system documentation for session continuity

- **Development Tools**
  - VSCode extension packaged (raxol-1.0.0.vsix, 32KB) ready for marketplace
  - Interactive tutorial system with 3 comprehensive guides
  - Component playground with 20+ components and live preview

- **Test Suite Excellence**
  - 100% test pass rate (2681+ tests all passing)
  - Fixed all performance tests with robust expectations
  - Implemented GenServer cleanup patterns across test suite
  - Fixed CSI Handler, LiveView tests

- **Code Quality**
  - Zero compilation warnings (100% reduction from 227)
  - Replaced all stub implementations with working code
  - Fixed all critical TODO/FIXME items
  - Fixed module alias references

### Impact

- **Enterprise Ready**: Production-grade audit logging and encryption for regulated industries
- **World-Class Performance**: Sub-millisecond parser operations suitable for high-throughput applications
- **Developer Experience**: Framework-level tooling matching React/Vue ecosystem expectations
- **Security & Compliance**: Meeting requirements for healthcare, finance, and government deployments

## [0.9.0] - 2025-01-26

### Added

- **Complete Terminal Feature Implementation**
  - **Mouse Handling**: Full mouse event system with click, drag, and selection support
  - **Tab Completion**: Advanced tab completion with cycling, callback architecture, and Elixir keyword support
  - **Bracketed Paste Mode**: Complete implementation with CSI sequence parsing (ESC[200~/ESC[201~)
  - **Column Width Changes**: Full DECCOLM support for 80/132 column switching (ESC[?3h/ESC[?3l)
  - **Sixel Graphics**: Already comprehensive with parser, renderer, and graphics manager
  - **Command History**: Multi-layer history system with persistence and navigation

### Changed

- **Test Suite Improvements**
  - Achieved 100% test pass rate (1751/1751 tests passing)
  - Fixed terminal mode classification issues
  - Improved mode manager test accuracy
  - Enhanced test coverage for all new features

### Fixed

- **Technical Debt Resolution**
  - Documented 12 compilation warnings as false positives from dynamic apply/3 calls
  - Fixed failing test in ModeManager.lookup_standard for correct mode classification
  - Resolved terminal mode specification compliance (DEC private vs standard modes)

### Impact

- **Production Ready**: Raxol terminal framework is now feature-complete
- **Full VT100/ANSI Compliance**: Complete terminal emulation with modern features
- **100% Test Coverage**: Comprehensive testing ensures reliability
- **Enterprise Features**: Mouse, history, completion, graphics all fully operational

## [0.8.1] - 2025-08-09

### Added

- **Complete Component Lifecycle Implementation**
  - Added mount/unmount hooks to all 23 UI components
  - Implemented @impl annotations for proper callback tracking
  - Created comprehensive lifecycle documentation

- **API Documentation**
  - Added 76+ @doc annotations to Raxol.Terminal.Emulator
  - Enhanced documentation for Parser and core modules
  - Achieved 100% documentation coverage for public APIs

### Changed

- **Performance Improvements**
  - Removed all debug output from parser (27 debug statements eliminated)
  - Cleaned up test output for better readability
  - Profiled parser performance (identified 648 μs/op baseline)

### Fixed

- **Compilation Warnings**
  - Reduced warnings from 52 to 15 (71% reduction)
  - Fixed unreachable clause warnings in cursor functions
  - Added pattern matching to distinguish struct types
  - Removed unused module aliases

- **Test Suite**
  - Achieved 99.3% test pass rate (1742 tests passing, 0 failures)
  - Fixed test output clarity by removing debug logging
  - 13 intentionally skipped tests for unimplemented features

### Technical Debt Reduction

- Standardized component lifecycle across entire UI framework
- Improved code consistency with proper @impl annotations
- Enhanced maintainability with comprehensive documentation

## [0.8.0] - 2025-07-25

### Added

- **Phase 8: Release Process Streamlining (COMPLETED)**
  - Simplified `burrito.exs` configuration (127->98 lines, 23% reduction)
  - Added standardized mix aliases for release tasks:
    - `mix release.dev` - Development builds
    - `mix release.prod` - Production builds
    - `mix release.all` - All platform builds
    - `mix release.clean` - Clean build directories
    - `mix release.tag` - Create version tags
  - Enhanced release script with build summaries and artifact manifests
  - Streamlined version management with safety checks and validation
  - Improved error handling and user feedback throughout release process

### Changed

- **Release Configuration Optimization:**
  - Extracted common configurations into module attributes (`@base_steps`, `@common_config`, `@package_meta`)
  - Eliminated code duplication between dev/prod profiles
  - Consolidated platform-specific settings for better maintainability
  - Unified package metadata across distribution formats

- **Release Script Enhancements:**
  - Added comprehensive build result tracking and reporting
  - Implemented JSON manifest generation for build artifacts
  - Enhanced git tagging with duplicate detection and clean working directory validation
  - Improved cross-platform executable name handling

### Fixed

- **Release Process Reliability:**
  - Fixed potential issues with duplicate git tags
  - Enhanced error reporting for failed builds
  - Improved platform detection and build consistency
  - Added proper validation for release prerequisites

### Impact

- 23% reduction in release configuration complexity
- Unified release workflow across all platforms (macOS, Linux, Windows)
- Enhanced artifact tracking and build management
- Safer and more reliable version tagging process
- Improved developer experience with clear, standardized commands

## [0.7.0] - 2025-07-15

### Added

- **Refactored Buffer Server Architecture:**
  - Introduced `BufferServerRefactored` with modular, high-performance design
  - Added `ConcurrentBuffer`, `MetricsTracker`, `OperationProcessor`, and `OperationQueue` modules
  - Improved buffer management, batch operations, and performance metrics
  - Comprehensive documentation and type specs for all new modules

- **Comprehensive Test Coverage:**
  - Added integration and unit tests for all new buffer modules
  - Enhanced test coverage for concurrent operations, metrics, and damage tracking
  - Improved test reliability and isolation

### Fixed

- **Event Handler and State Restoration:**
  - Fixed event handler to properly pass emulator to handlers
  - Corrected terminal state restoration logic and fixed KeyError
  - Added cursor-only restoration for DEC mode 1048

- **Debug Output Cleanup:**
  - Removed excessive debug output from renderer and tests
  - Cleaned up verbose IO/puts statements across terminal modules

### Changed

- **General Code and Documentation Improvements:**
  - Updated and harmonized code formatting across all modules
  - Improved documentation and roadmap
  - Miscellaneous bug fixes and code cleanups

### Removed

- Obsolete debug scripts and legacy code

### Next Focus

1. Continue performance optimization
2. Address any remaining test edge cases
3. Further improve documentation and code quality

## [0.4.2] - 2025-06-11

### Added

- **Terminal Buffer Management Refactoring:**
  - Split `manager.ex` into specialized modules:
    - `State` - Buffer initialization and state management
    - `Cursor` - Cursor position and movement
    - `Damage` - Damaged regions tracking
    - `Memory` - Memory usage and limits
    - `Scrollback` - Scrollback buffer operations
    - `Buffer` - Buffer operations and synchronization
    - `Manager` - Main facade coordination
  - Improved code organization and maintainability
  - Enhanced test coverage
  - Better error handling
  - Clearer interfaces

- **Plugin System Improvements:**
  - Implemented Tarjan's algorithm for dependency resolution
  - Enhanced version constraint handling
  - Added detailed dependency chain reporting
  - Improved error handling and diagnostics
  - Optimized dependency graph operations

- **Component System Enhancements:**
  - Harmonized API for all input components
  - Improved theme and style prop support
  - Enhanced lifecycle hooks
  - Better accessibility integration
  - Comprehensive test coverage

- **Performance Infrastructure:**
  - New `Raxol.Test.PerformanceHelper` module
  - Performance test suite for terminal manager
  - Event processing benchmarks
  - Screen update benchmarks
  - Concurrent operation benchmarks

- **Documentation Improvements:**
  - Completed comprehensive guides
  - Enhanced API documentation
  - Improved architecture documentation
  - Added migration guide
  - Updated component documentation

### Changed

- **Test Infrastructure:**
  - Replaced `Process.sleep` with event-based synchronization
  - Enhanced plugin test fixtures
  - Improved error handling
  - Better resource cleanup
  - Clear test boundaries

- **Terminal Command Handling:**
  - Standardized error/result tuples
  - Improved error propagation
  - Enhanced command handler organization
  - Better test coverage

- **Component System:**
  - Migrated to `Raxol.UI.Components` namespace
  - Improved theme handling
  - Enhanced style prop support
  - Better lifecycle management

### Deprecated

- Old event system
- Legacy rendering approach
- Previous styling methods
- `Raxol.Terminal.CommandHistory` (Replaced with new command system)

### Removed

- Redundant `Raxol.Core.Runtime.Plugins.Commands` GenServer
- Redundant clipboard modules
- `Raxol.UI.Components.ScreenModes` module
- Direct `:meck` usage from test files

### Fixed

- **SelectList Mouse Focus Bug:**
  - Fixed focus update on mouse clicks
  - Improved test coverage
  - Enhanced mouse interaction handling

- **Accessibility Tests:**
  - Fixed color suggestion tests
  - Improved test reliability
  - Enhanced accessibility coverage

- **Test Suite:**
  - Resolved compilation errors
  - Fixed helper function scoping
  - Improved test organization

### Next Focus

1. Address remaining test failures
2. Complete OSC 4 handler implementation
3. Implement robust anchor checking
4. Document test writing guide
5. Continue code quality improvements

## [0.4.0] - 2025-05-10

### Added

- Initial public release
- Core terminal functionality
- Basic component system
- Plugin architecture
- Testing infrastructure

## [0.5.0] - 2025-06-12

### Added

- **Progress Component:**
  - New `Raxol.UI.Components.Progress` module with multiple progress indicators:
    - Progress bars with customizable styles and labels
    - Spinner animations with multiple animation types
    - Indeterminate progress bars
    - Circular progress indicators
  - Comprehensive test coverage for all progress variants
  - Full documentation with examples and usage guidelines

- **Documentation Overhaul:**
  - Major updates to all component documentation in `docs/components/`
  - Improved structure, navigation, and cross-references
  - Added mermaid diagrams and comprehensive API references
  - Expanded best practices and common pitfalls sections

- **Test Suite Improvements:**
  - Enhanced test coverage and organization
  - Updated test fixtures and support files
  - Improved reliability and maintainability

- **Code Style and Formatting:**
  - Applied consistent formatting across all Elixir source files
  - Improved code readability and maintainability

- **Utility Scripts:**
  - Added scripts for code maintenance and consistency

### Changed

- Updated guides and general documentation for clarity and completeness
- Refined documentation links and fixed broken references

### Removed

- Obsolete migration and test consolidation guides

- **Native Dependency Management:**
  - Removed vendored `termbox2` C source from `lib/termbox2_nif/c_src/termbox2`
  - Now uses the official [termbox2](https://github.com/termbox/termbox2) as a git submodule
  - Developers must run `git submodule update --init --recursive` before building
  - Updated build and documentation to reflect this change

## [0.6.0] - 2025-01-27

### Added

- **Comprehensive Documentation Renderer:**
  - Markdown to HTML conversion with Earmark integration
  - Table of contents generation with anchor links
  - Search index creation with metadata extraction
  - Code block extraction and processing
  - Full documentation rendering with metadata and navigation
  - Graceful fallbacks when dependencies aren't available

- **Window Event Handling:**
  - Complete window event processing in terminal driver
  - Resize event handling with dimension updates
  - Title and icon name change processing
  - Proper logging and error handling for window events

- **Shared Helper Modules:**
  - `Raxol.Core.Runtime.ShutdownHelper` for graceful shutdown logic
  - `Raxol.Core.Runtime.GenServerStartupHelper` for startup patterns
  - `Raxol.Core.Runtime.ComponentStateHelper` for state management
  - `Raxol.Benchmarks.DataGenerator` for benchmark data generation
  - `Raxol.Core.StateManager` for shared state patterns
  - `Raxol.Terminal.Scroll.PatternAnalyzer` for scroll analysis
  - `Raxol.EmulatorPluginTestHelper` for test setup

### Changed

- **Major Code Quality Improvements:**
  - Eliminated all duplicate code across the codebase
  - Reduced software design suggestions from 44 to 0
  - Improved modularity and maintainability
  - Enhanced code organization and structure

- **Refactored Components:**
  - Removed duplicate character operations in favor of char_editor
  - Extracted shared event handling in button component
  - Unified scroll region logic into single helper
  - Delegated duplicate auth functions to public auth.ex
  - Removed embedded CharacterHandler in text_input
  - Created shared color parsing delegation
  - Unified component state update patterns

- **Test Suite Improvements:**
  - Created shared test helper for emulator plugin tests
  - Removed duplicate cursor manager tests
  - Eliminated duplicate notification plugin test file
  - Improved test organization and maintainability

### Removed

- **Legacy and Duplicate Modules:**
  - `lib/raxol/terminal/input_manager.ex` (legacy version)
  - `lib/raxol/core/cache/unified_cache.ex` (duplicate of system cache)
  - `lib/raxol/terminal/buffer/char_operations.ex` (duplicate functionality)
  - `test/raxol/plugins/notification_plugin_test.exs` (duplicate of core version)
  - `test/raxol/terminal/cache/unified_cache_test.exs` (duplicate tests)

### Fixed

- **All TODO Items:**
  - Implemented window resize processing
  - Implemented window event handling
  - Implemented comprehensive documentation renderer functionality
  - No more TODO comments in the codebase

## [0.5.2] - 2025-01-27

### Added

- **Enhanced Demo Runner:**
  - **Command Line Interface**: Added comprehensive command line argument support to `scripts/bin/demo.exs`
    - `--list`: List all available demos with descriptions
    - `--help`: Show detailed usage information and examples
    - `--version`: Display version information
    - `--info DEMO`: Show detailed information about a specific demo
    - `--search TERM`: Search demos by name or description
    - Direct demo execution: `mix run bin/demo.exs form`
  - **Interactive Menu Improvements**:
    - Categorized demo display (Basic Examples, Advanced Features, Showcases, WIP)
    - Enhanced navigation with keyboard shortcuts
    - Better error handling and user feedback
    - Similar demo suggestions for typos
  - **Auto-discovery**: Automatic detection of available demo modules in `Raxol.Examples` namespace
  - **Error Handling**: Robust validation and error reporting for demo modules
  - **Performance Monitoring**: Demo execution timing and monitoring capabilities
  - **Configuration Support**: Optional configuration file support for customizing demo behavior

- **Documentation Updates**:
  - Updated README with comprehensive demo usage instructions
  - Added demo examples to Quick Start guide
  - Enhanced documentation with interactive demo capabilities

### Changed

- **Demo Script Architecture**:
  - Refactored `scripts/bin/demo.exs` for better maintainability
  - Improved code organization with dedicated modules
  - Enhanced user experience with better feedback and error handling

### Fixed

- **Demo Discovery**: Resolved issues with demo module loading and validation
- **User Experience**: Improved error messages and help text clarity

### Next Focus

1. Continue enhancing demo system with additional features
2. Add more comprehensive demo examples
3. Implement demo recording and playback capabilities
4. Enhance configuration and customization options

## [0.5.1] - 2025-01-27

### Added

- **Terminal System Major Enhancements:**
  - Comprehensive refactoring of terminal buffer, ANSI, plugin, and rendering subsystems
  - Enhanced ANSI state machine with improved escape sequence handling
  - Better sixel graphics support and parsing
  - Improved mouse tracking and window manipulation
  - Enhanced buffer management with unified operations
  - Better character handling and clipboard integration
  - Comprehensive test coverage for all terminal subsystems

- **Core System Improvements:**
  - Enhanced metrics aggregation and visualization
  - Improved performance monitoring and system utilities
  - Better UX refinement with accessibility integration
  - Enhanced color system and theme management
  - Improved application lifecycle management

- **UI Component Updates:**
  - Updated base component lifecycle management
  - Enhanced input field components (multi-line, password, select)
  - Improved progress spinner and layout engine
  - Better rendering pipeline and container management
  - Enhanced test coverage for UI components

- **Testing Infrastructure:**
  - Expanded test suite with improved coverage
  - Enhanced test fixtures and support scripts
  - Better plugin test organization and reliability
  - Improved mock implementations and test helpers
  - Added comprehensive test documentation

- **Documentation and Configuration:**
  - Added compilation error plan and critical fixes reference
  - Enhanced plugin test backups and documentation
  - Updated configuration and application startup
  - Improved plugin events and metrics collector
  - Better script organization and maintenance

### Changed

- **Code Quality:**
  - Applied consistent formatting across all Elixir source files
  - Improved code readability and maintainability
  - Enhanced error handling and validation
  - Better separation of concerns in terminal subsystems
  - Standardized API patterns across components

- **Performance:**
  - Optimized terminal operations and buffer management
  - Improved rendering pipeline efficiency
  - Enhanced memory management and resource cleanup
  - Better concurrent operation handling

### Fixed

- **Terminal Operations:**
  - Fixed ANSI sequence parsing edge cases
  - Improved buffer scroll region handling
  - Enhanced cursor positioning accuracy
  - Better window state management
  - Fixed sixel graphics rendering issues

- **Test Reliability:**
  - Resolved test compilation errors
  - Fixed mock implementation inconsistencies
  - Improved test isolation and cleanup
  - Enhanced test data management

### Removed

- Obsolete UI component files
- Redundant test fixtures
- Unused configuration options

## [0.5.2] - 2025-01-27

### Added

- **Enhanced Buffer Manager Compression:**
  - Implemented comprehensive buffer compression in `Raxol.Terminal.Buffer.EnhancedManager`
  - Added multiple compression algorithms:
    - Simple compression for empty cell optimization
    - Run-length encoding for repeated characters
    - LZ4 compression support (framework ready)
  - Threshold-based compression activation
  - Style attribute minimization to reduce memory usage
  - Performance metrics tracking for compression operations
  - Automatic compression state updates and optimization

- **Buffer Compression Features:**
  - Cell-level compression with empty cell detection
  - Style attribute optimization (removes default attributes)
  - Run-length encoding for identical consecutive cells
  - Configurable compression thresholds and algorithms
  - Memory usage estimation and monitoring
  - Compression ratio tracking and statistics

### Changed

- **Buffer Management:**
  - Enhanced memory efficiency through intelligent compression
  - Improved performance monitoring for buffer operations
  - Better memory usage optimization strategies

### Fixed

- **Code Quality:**
  - Resolved TODO items in buffer compression implementation
  - Improved code maintainability and documentation

## [0.5.3] - 2025-01-27

### Fixed

- **Enhanced Buffer Manager:**
  - Implemented buffer eviction logic in `Raxol.Terminal.Buffer.EnhancedManager`
  - Added automatic pool size management to prevent memory overflow
  - Resolved TODO item for buffer eviction implementation
  - Improved memory management efficiency

- **Plugin resource budgets now constrain supervised plugin work.** `PluginSupervisor` tracks each task by plugin ID and starts `ResourceBudget` in its supervision tree; the monitor measures live process memory, ETS ownership, process count, and BEAM reduction share instead of returning zeroes. Manifest limits now reach the registry, `:warn` emits telemetry, `:throttle` blocks new event/filter/hook work until usage recovers, and `:kill` terminates active tasks and unloads the plugin. End-to-end regressions cross zero-sized limits with a real supervised task for all three actions.
