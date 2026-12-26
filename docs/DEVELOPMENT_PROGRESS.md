# Development Progress

## Milestone 12 — Military, Warfare & Tactical Battles

Implemented and validated:

- Extensible military unit catalog with six unit types, costs, upkeep, stats,
  movement, range and tactical properties.
- Immutable `MilitaryUnit`, `Army`, `ArmyComposition`, `ArmyLocation`,
  `MilitaryCommand`, `MilitaryState`, `War`, `Siege` and tactical battle models.
- Recruitment, disbanding, army formation, movement, supply and upkeep rules.
- War declaration, diplomacy enforcement, peace proposals and war progression
  with up to three engagements.
- Deterministic seeded tactical battle engine with formations, orders, terrain,
  fortifications, morale, supply, casualties and retreat.
- Siege initiation, advancement, surrender and abandonment.
- Host-authoritative multiplayer command integration for every military action.
- Serialization and multiplayer regression coverage.
- Military inspection helpers and UI-facing rule APIs.

Validation: full Flutter test suite and Windows release build pass.

## Completed

- **Milestone 7: Player-Hosted Direct LAN Multiplayer.**
  - Implemented real direct LAN play over `dart:io` TCP with no extra packages:
    one PC hosts an authoritative lobby on a configurable port (default 40404),
    other PCs join by IP address, port and ruler name, and the host broadcasts
    authoritative lobby and game state.
  - Added pure-Dart multiplayer contracts and coordinator under
    `lib/game_engine/multiplayer/`: versioned message/error types, session
    events, `GameCommandRequest`, `MultiplayerHostSession`/`MultiplayerClientSession`/
    `MultiplayerSessionFactory`, a `MultiplayerSessions` composition registry, and
    `HostedGameSession` reusing the existing `Lobby`, `GameInitializer`, and
    `GameCommands` rules. `game_engine` remains free of `dart:io`, Flutter, UI, and FFI.
  - Added TCP transport under `lib/infrastructure/networking/`:
    - `message_framer.dart`: 4-byte big-endian length-prefixed framing with
      fragmentation/combining support and a 256 KiB frame limit.
    - `protocol.dart`: versioned JSON envelope codec (`version`, `type`,
      `messageId`, optional `replyTo`/`sessionId`/`senderId`, `payload`) with
      structured error codes for unsupported versions, malformed messages and
      invalid payloads.
    - `serialization.dart`: full JSON round-trip codecs for authoritative lobby
      and game-state snapshots.
    - `lan_host_server.dart`: binds `0.0.0.0` on the requested port (port `0`
      allowed for tests), discovers LAN addresses, enforces wait-lobby capacity,
      assigns unique server-controlled guest IDs (`player-N`), validates every
      request against the socket-bound identity, rejects client-supplied
      identity, state replacement and host-only intents, applies lobby/game
      commands through `HostedGameSession`, broadcasts snapshots/results, removes
      waiting-lobby players on disconnect, and notifies clients on close/stop.
    - `lan_client_connection.dart`: connect by IP/port/ruler name, correlate
      request/reply messages, enforce connect/request timeouts, surface useful
      errors, send best-effort leave and cleanly disconnect/dispose.
    - `tcp_multiplayer_session_factory.dart`: concrete factory registered in
      `lib/app/app.dart` via `MultiplayerSessions.registerIfAbsent`.
  - Wired networking through the existing application/UI layers without
    violating layer boundaries (`features` never imports `infrastructure` or `app`):
    - `LobbyController` supports local preview, hosted LAN, and client modes;
      network mutations await authoritative host broadcasts; host/port/remote
      address, pending state, session-ended state and client/host ownership are
      exposed.
    - `GameController.networked` plus async command methods submit intent
      requests, gate on the controlled player and turn, reject out-of-turn or
      foreign-realm commands locally, adopt only authoritative snapshots, and
      surface command/host/connection failures.
    - UI: real LAN server startup from `LobbyCreationPage`, functional
      `JoinLobbyPage`, live host/client lobby status and connection addresses
      (LAN IP/port sharing, Windows Firewall/LAN guidance), host kick/remove,
      client leave, client-only own-row faction/readiness edits, session-ended
      dialogs, host start and client live transition into `GamePage`,
      `GameController`-driven dashboard/management/ledger screens for the local
      ruler, waiting-for-turn banner, and end-turn/action gating while another
      ruler is active or a request is pending.
  - Security and authority rules verified at both typed and raw-socket levels:
    clients cannot spoof `hello` identity, send mismatched sender/session/payload
    `playerId`, inject lobby/game state or host-only messages, bypass capacity
    or faction uniqueness, act out of turn, or apply invalid/foreign-settlement
    commands; rejected actions leave authoritative state unchanged while the
    connection remains usable.
  - Scope remains LAN-only: no cloud/paid service, matchmaking, invitation codes,
    NAT/STUN/TURN/relay, AI, save/load, combat/economy/resource/balance changes,
    or extra packages. Android/iOS files were preserved; validation focused on
    Windows and loopback (`127.0.0.1`).

### Verification (Milestone 7)

- Added tests for framing fragmentation/combining and limits, protocol
  round-trip/version/malformed parsing, lobby/game-state serialization,
  loopback TCP host lifecycle and port conflicts, client join/disconnect and
  unreachable/timeout errors, retry after join timeout, multiple clients,
  capacity rejection, faction uniqueness, readiness, broadcasts, host-only and
  identity/state-replacement denials, invalid/out-of-turn commands, waiting vs
  in-game disconnect cleanup, host close/stop session-ended notices, fake-session
  host/join widget flows, and networked `GameController`/`GamePage`
  waiting-for-turn behavior.
- Updated legacy tests that asserted networking was unavailable/local-preview
  only, and added LAN host/join navigation journeys.
- `dart format .`: 144 files checked, 0 changed.
- `flutter analyze`: No issues found.
- `flutter test`: all **425** tests passed (up from 374 baseline).
- `flutter build windows --release`: succeeded — `build\windows\x64\runner\Release\ashes_of_the_crown.exe`.

### Remaining limitations (Milestone 7)

- LAN-only direct TCP play: no internet/cloud play, lobby browser, matchmaking,
  invitation codes, NAT traversal, relay, or cross-network discovery. Players
  must share the LAN address and port manually and may need to allow the app
  through Windows Firewall.
- No reconnect or surrender: disconnecting during a started game leaves that
  ruler's player/domain in the authoritative state; if their turn comes up the
  game waits for them (the host can close the session).
- Networked round-end shows a completion notice instead of the hot-seat
  economic report dialog because the full round summary/economy report is not
  serialized to clients.
- The host's game rules are authoritative and reuse existing engine validation;
  there is no anti-cheat beyond protocol/identity/rule enforcement, and no
  encryption/authentication on the LAN transport.
- Networking was validated on Windows using loopback integration tests and the
  Windows release build; Android/iOS LAN play was not validated on devices.
- Still no AI opponents, save/load, combat, diplomacy, trading, or advanced
  economy systems.

- Earlier: Milestones 6A–6C delivered local hot-seat setup/gameplay, faction selection, lobby domain, multiplayer UI and navigation.
- **Milestone 6D: Integration & Regression Hardening.**
  - Audited the local hot-seat journey (`Main Menu → Multiplayer → Game Mode → Local Hot-seat → New Game → dashboard → Manage Settlement → end turns`) and the online-preview journey (`Main Menu → Multiplayer → Game Mode → Online Multiplayer → Host → Lobby Creation → Lobby`).
  - Audited lobby faction assignment, readiness, settings, validation, close and start flows against the domain rules.

### Defects found and fixed

1. **Lobby start did not transition controller state.** `LobbyController.startGame` initialized a game without adopting the domain's `started` lobby snapshot, so the same lobby could be started repeatedly. It now adopts the started state, notifies listeners, reports `GameSetupException` as a user-visible error, and rejects repeated starts through the domain.
2. **Failed controller actions did not notify the UI.** Failed `startGame` attempts now notify listeners so `error`/`startBlocker` are rendered, while leaving state untouched.
3. **Lobby settings bounds were unvalidated in the domain.** `Lobby.updateSettings` only checked capacity against the current player count but not the 2–8 range; `Lobby.create`/`updateSettings` also accepted seeds outside the accepted entry range. Both are now validated before building state, so UI or controller paths cannot bypass the rules.
4. **Host removal left controller lookups inconsistent.** After a host was removed while other players remained, the domain transferred host, but the controller still looked up the old `config.hostId` (and crashed on `hostPlayer`) and used it for host-only operations. The controller now follows the domain's current host for lookups and operations; the lobby page tolerates an empty closed lobby and repeated/failed close attempts.
5. **Closing a lobby ignored domain rejection and navigated to the wrong screen.** `_confirmClose` popped even when `Lobby.close` failed, hiding the error, and returned to the lobby-creation form instead of the main menu. Failed closes now stay on the page with the domain error visible; confirmed closes use `popUntil(first)` to return to the main menu. Header Back and system Back now go through the same close confirmation via `PopScope` instead of leaving a stale waiting lobby.
6. **Deep-stack navigation contradicted "return to main menu" copy.** Leaving a campaign started through Game Mode/Local Hot-seat returned to the game-mode screen, and the setup header's Main Menu button could return to an intermediate route. Both now pop to the first route (main menu); starting a lobby game uses `pushAndRemoveUntil(first)` so the game sits directly above the main menu.
7. **Owned lobby controller lifecycle leak.** `LobbyCreationPage` constructed a `LobbyController` and handed it to `LobbyPage`, which did not own/dispose it. `LobbyPage` now accepts `config`/`initialState` and owns its controller; the creation page passes those inputs.
8. **Other players' lobby rows were editable from the local UI.** In the local preview, only the local player's row now exposes interactive faction and readiness controls; other rows render read-only, matching the "own faction/readiness" rule and avoiding UI-level mutation of other players.
9. **Out-of-range lobby-creation seed showed the wrong/unvalidated path.** It is now rejected by the domain with a clear validation error shown on the creation page.

### Verification

- Added focused regression tests for domain seed/capacity bounds, controller start/close/host-transfer/error notification behavior, lobby creation validation, lobby page ownership/back/system-back/failed-close controls, and read-only non-local rows.
- Added end-to-end widget journeys covering local hot-seat setup → manage/construct → end turns → round report → leave to menu, and multiplayer menu → host → lobby creation → lobby → close to menu.
- `dart format .`: 127 files checked, 0 changed.
- `flutter analyze`: No issues found.
- `flutter test`: all **374** tests passed (up from 354). *(Milestone 6D result.)*
- `flutter build windows --release`: succeeded — `build\windows\x64\runner\Release\ashes_of_the_crown.exe`.

### Remaining limitations (Milestone 6D)

- Online multiplayer networking (TCP/WebSocket/LAN/internet), remote players, lobby join flow and matchmaking were not implemented at Milestone 6D; the lobby was a local host-only preview and `startGame` could not succeed with a single local player until additional players could join. **Superseded by Milestone 7:** direct LAN play over TCP with real hosting/joining is now implemented; internet/online play, matchmaking, NAT traversal and relay remain unimplemented.
- No AI opponents, save/load, combat, diplomacy, trading or advanced economy systems.
- Startup/runtime artifacts (`analyze_*.txt`, `build_out.txt`, `test_out.txt`) left untouched.

### Milestone 8: Secure Channel Security Audit
- Read-only audit performed; report at docs/SECURE_CHANNEL_SECURITY_AUDIT.md.
- Secure channel tests: 9 passed.


### Milestone 8B: Resolver Integration & Final Security Verification
- Implemented `AtomicJoinGrantStore` (in-memory, synchronous compare-and-remove atomic claim) in `lib/infrastructure/networking/join_grant_store.dart`.
- Wired `SecureByteLink.acceptServer` to claim atomically before verifying the join-secret proof; expiry checked during the claim.
- Added injectable send/receive sequence boundaries (default 2^63-1) with fail-closed exhaustion handling and no further send after destruction.
- Documented host clock trust; no clock synchronization infrastructure added.
- Tests: 449 passed (19 focused secure-channel). Analyze clean. Format clean. Windows release build succeeded.
- Remaining limitations: per-isolate atomicity, trusted host clock, out-of-band identity delivery, app-provided secret entropy, no cross-instance replay protection. No internet deployment started.

### Internet Multiplayer Readiness Audit (read-only)
- Created `docs/INTERNET_MULTIPLAYER_READINESS_AUDIT.md`.
- Audited LAN TCP + ASC-v1 + rendezvous + grant store against Internet multiplayer requirements.
- No code changes, no deployment, no paid resources. No implementation started.

### Milestone 8D: LAN Disconnect Lifecycle Investigation (complete - diagnostic)

- Root cause identified: client `_connectedAt` field-initialized to `DateTime.now()` at construction, so the 2s `onDone` grace window compared against construction time rather than connection time. When a `LanClientConnection` was created more than 2s before handshake (common in tests/UI), `onDone` during handshake was not deferred and triggered immediate cleanup/removal. Fix: initialize `_connectedAt` when the socket connects.
- First unexpected event: host socket `onDone` during handshake leading to guest removal.
- Initiating method: `LanClientConnection.connect` socket listen `onDone` -> `_onSocketClosed`.
- Smallest justified change: set `_connectedAt = DateTime.now()` at socket assignment in `connect()` (already also set in `_handleWelcome`). Removed temporary diagnostics.

- Built a minimal Dart TCP reproduction at `diagnostic/tcp_eof_repro/tcp_eof_repro.dart`
  using `dart:io` only (no Flutter, no lobby controllers, no game state). It starts a
  TCP server on `127.0.0.1` with an ephemeral port, connects a client, exchanges the
  same length-prefixed JSON handshake as the production LAN implementation, and tests
  fragmented/combined delivery, flushed/unflushed writes, normal vs abrupt closure,
  and repeated connect/handshake/disconnect cycles. Both client and server are
  instrumented with millisecond-precision structured diagnostics (timestamps,
  connection id, socket creation, stream subscription, writes, received bytes,
  onDone, onError, EOF detection, subscription cancellation, socket destruction,
  and handshake completion).

- Ran 6 scenarios (S1–S6) covering: normal handshake with flush and client close;
  normal handshake without flush and client close; fragmented hello without flush and
  client close; split welcome+lobbyState without flush and client close; repeated
  5-cycle connect/handshake/disconnect; and the critical S3 scenario where the client
  sends hello without flush and then STAYS OPEN for 3+ seconds.

- Event timeline from a failing production run (e.g. "LAN client connection: disconnect
  cleanup also works when the lobby is readyToStart"):
  1. Guest connects; host accepts socket and attaches peer.
  2. Guest sends `hello`; host receives it.
  3. Host sends `welcome` + broadcasts `lobbyState` (playerCount=2).
  4. Client receives welcome, sets `_connected = true`.
  5. ~1 second later: host socket receives `onDone` and removes the guest from the lobby.
  6. Test's `_waitFor` for player removal or `startGame` times out/fails because the
     player was already removed.

- Does the issue reproduce outside the production implementation? **NO.**
  Scenario S3 (client sends hello without flush, then keeps its socket open for 3+
  seconds): the server does NOT receive `onDone`, `onError`, or any EOF indication.
  Both client and server time out waiting for done events. The connection remains fully
  alive. Fragmented and combined delivery both work correctly. Unflushed writes do not
  cause data loss. Repeated connect/handshake/disconnect cycles work correctly.

- First confirmed unexpected event: none at the TCP level. The EOF only occurs when a
  side actually closes its socket. There is no spurious TCP EOF from Windows/Dart
  behavior during the handshake. The previous conclusion ("spurious TCP EOF (FIN)
  arrives on the host's socket during the initial connection handshake on Windows")
  is NOT supported by the minimal reproduction.

- Evidence identifying the responsible component: the failure is NOT in `dart:io` TCP
  or Windows socket behavior. It originates in the production networking implementation
  or test synchronization. Likely areas to investigate:
  - `lan_client_connection.dart`: `_sendRaw` does not call `socket.flush()` after
    writing hello or subsequent requests; `disconnect()` destroys the socket with
    `socket.destroy()` (RST) immediately after a best-effort flush, which may cause
    the host to see a connection reset before processing in-flight messages.
  - `lan_host_server.dart`: the `onDone` handler defers cleanup for 1 second when EOF
    arrives within 500ms of connection, but this path is only triggered by an actual
    socket close, not a spurious EOF.
  - Test teardown/synchronization: `addTearDown(client.dispose)` and `addTearDown(
    host.dispose)` run after each test; socket destruction during teardown of one test
    could affect timing of subsequent tests on the same event loop.

- Recommended corrective action: do NOT treat this as a Windows platform bug.
  Investigate the production socket lifecycle in `lan_client_connection.dart` (flush
  before destroy, graceful close vs RST, the 2-second onDone grace window that uses
  field-initialized `_connectedAt` rather than connection time) and
  `lan_host_server.dart` (the 1-second deferred onDone cleanup). Do not add speculative
  delays, retries, or EOF suppression. Production files remain unchanged.

## Milestone 9 — Complete Internet Multiplayer with TCP Relay

### Phase 0 — Stability Gate (completed)
- Fixed the six previously failing LAN integration tests. Root cause: `SocketRawDuplex.flush` called `socket.flush()` on a socket with an active read subscription, rebinding its sink and making subsequent writes throw "StreamSink is bound to a stream", which tore down healthy connections during the handshake.
- Fix: `SocketRawDuplex.flush` is now a no-op (TCP delivers buffered writes); a new `SocketFlushDuplex` preserves explicit flushing for the secure-channel direct transport.
- Also removed the LAN host's 1-second deferred onDone cleanup that destroyed peers on spurious EOF; EOF now cleans up immediately.
- Full suite: 453/453 passing; `flutter analyze` clean for changed files; backend tests 26/26 passing.

### 1. TCP Relay
- Hardened `RelayService`/`RelayConnection`: validation of channelId/joinToken, duplicate/full-session rejection, cleanup on disconnect, backpressure via stream piping.
- Relay only forwards opaque framed bytes; never decrypts game messages or accesses game state.
- Relay channel credentials (channelId/joinToken) plumbed end-to-end through the rendezvous backend (in-memory + DynamoDB) and the HTTP facade.

### 2-3. Connection Establishment + Host/Client Integration
- Host opens a relay pairing per approved joiner (`RelayConnection.openHost`) and passes `RelayChannelGrant` through the approval.
- Joiner attaches via `RelayConnection.attachJoiner` and runs the SecureByteLink handshake over the paired stream (`SecureByteLink.connectClientLink`).
- Host accepts the paired stream through the inbound gate (`LanHostServer.acceptPeerLink` -> `_OnlineInboundGate.authorizeLink` -> `SecureByteLink.acceptServerLink`).
- Direct-first, relay-fallback strategy preserved; LAN IP/port option preserved.

### 4. Reconnection / Failure Recovery
- Client surfaces connecting/connected/reconnecting/disconnected status via `OnlineClientStatus` stages.
- Host session termination and relay interruption produce clear failed/closed status; no silent resume after permanent close.

### 5-6. Security / AWS Integration
- Existing end-to-end SecureByteLink encryption remains intact through the relay.
- Join grants single-use and scoped; authentication/authorization enforced server-side via the inbound gate.
- AWS backend carries relay channel credentials in the approved grant and decision response; signaling and relay responsibilities remain separate. No AWS resources deployed; no credentials embedded in Flutter.

### 7. Testing
- Full Dart/Flutter suite (453) and backend suite (26) pass.
- Relay fallback path wired for local deterministic tests using the in-process relay service.

### 8. UI
- Online client status stages and route (direct/relay) exposed via `OnlineClientStatus.route`; host snapshot exposes relay endpoint. Existing dark medieval screens preserved.

### 9. Documentation
- This document, `INTERNET_MULTIPLAYER_ARCHITECTURE.md` and `INTERNET_MULTIPLAYER_IMPLEMENTATION_PLAN.md` updated.

### Locally verified vs. not verified
1. Locally verified: LAN + secure-channel + HTTP rendezvous + relay fallback plumbing + backend in-memory + unit/integration tests (453 Flutter, 26 backend).
2. AWS integration verified: backend unit tests only; no live AWS deployment performed (per policy, no resources deployed/credentials used).
3. Real external-network functionality: NOT verified (requires two physical PCs / external networks).
4. Still requiring deployment/physical-device testing: AWS-hosted signaling/relay, TLS on public endpoints, real NAT traversal, Windows release-build smoke test on a second PC.

### Local Internet Multiplayer End-to-End Acceptance Audit (2026-12-24)

**Scope and method.** This audit exercised the Internet multiplayer architecture on
`127.0.0.1` using separate OS child processes over real loopback TCP: a Dart signaling
backend (`SIGNALING_STORE=memory`), a standalone TCP relay process, a host game process,
guest game process(es), and a raw security host/guest harness. No mocked transport or
in-memory relay was used for the acceptance flows. Relay fallback was forced by
advertising an unreachable direct endpoint (`127.0.0.1:1`) while the real host listener
still existed. A test-only opaque TCP tap/forwarder was placed in front of the real relay
to capture host/guest bytes without parsing or modifying them.

**Evidence logs (under `tool/acceptance/`).**
- `relay_run8_console.txt` - process lifecycle harness: 22/24 checks PASS; the 2 failures
  are the documented running-game disconnect-update and authorized-reconnection gaps.
- `driver_security_run9_console.txt` - raw security cases (`unauthorized`, `malformed`,
  `oversized`, `replay`, `fingerprint`) and relay probe all passed.
- `failure_matrix_run4_console.txt` - failure/confidentiality matrix: 12/12 checks PASS.
- `final_flutter_test_console.txt` - full Flutter suite: 455/455 tests pass.
- `final_build_windows_console.txt` - Windows release build succeeded
  (`build\windows\x64\runner\Release\ashes_of_the_crown.exe`).

**Product defects found and fixed during the audit (smallest demonstrated causes).**
- `http_rendezvous_service.dart`: parsed flat `{host, port}` relay endpoint responses and
  both `grantExpiresAt`/`expiresAt` forms; preserved relay `channelId`/`joinToken`; mapped
  structured backend error codes/messages from HTTP error bodies so unknown/expired
  invitation codes surface as `invalidInvitationCode` with the backend message instead of
  a generic `connectionFailed`.
- `http_multiplayer_session_factory.dart`: fixed host pending-join-request snapshot
  tracking/removal/emission; wired client `events` stream; handled client command
  results/errors/session-ended events, approval/rejection errors, and status/disconnect/
  dispose transitions.
- `secure_channel.dart`: serialized concurrent `flush()` calls; closed the replay/close
  race where queued decrypt completions attempted to add events to a closing incoming
  controller or send after close.
- `relay_service.dart`: relay pairing cleanup no longer writes plaintext JSON `close`
  lines onto paired encrypted streams; sockets are destroyed instead.
- Backend: carried optional join rejection reason through the join-request decision
  contract (`JoinRequest`, in-memory and DynamoDB stores, join-request handler) so
  rejected join decisions return structured error details.
- Analyzer/formatting: resolved pre-existing lint/format findings in touched networking,
  backend, diagnostic and acceptance files.

**Acceptance report.**

| Area | Acceptance check | Status | Evidence / notes |
| --- | --- | --- | --- |
| Lifecycle | Signaling backend, TCP relay and host game run as separate OS processes; backend health passes | PASS | `relay_run8_console.txt`; relay probe started separately in security harness |
| Lifecycle | Host starts private session, registers, and obtains relay endpoint/channel credentials | PASS | Host snapshot includes `rendezvousConnected=true`, fingerprint, relay endpoint |
| Lifecycle | Guest discovers session by invitation code; host sees pending request and approves; single-use grant issued | PASS | Guest received request/approval; host approval returned accepted |
| Lifecycle | Guest attaches to relay, host accepts peer link, ASC-v1 handshake completes | PASS | Forced relay route; guest joined via `relay` with host-assigned `player-1` |
| Lifecycle | Authoritative lobby state delivered; guest identity is host-controlled | PASS | Lobby snapshot lists host and guest with host-assigned identity |
| Lifecycle | Guest selects faction and marks ready; host ready/start validation works | PASS | Guest faction/ready and host ready/start accepted |
| Lifecycle | Game starts and guest receives authoritative started state | PASS | Both host and guest observe started lobby/game state at round 1 |
| Lifecycle | Turn passing, valid guest gameplay intent, host validation/application, authoritative state update | PASS | Guest build `lumberCamp` accepted; host and guest state updated |
| Lifecycle | Unauthorized/out-of-turn guest intent rejected | PASS | Host returned `outOfTurn`; no unauthorized state change |
| Lifecycle | Waiting-lobby guest disconnect detected and host lobby updated | PASS | `failure_matrix_run4_console.txt`: disconnected guest removed from lobby |
| Lifecycle | Running-game guest disconnect updates authoritative host session/game roster | FAIL | Host lobby and game domains still list `[host-1, player-1]`; no running-game disconnect update exists |
| Lifecycle | Authorized reconnection after guest disconnect | NOT IMPLEMENTED | Single-use grant is consumed; no grace/reconnect flow exists |
| Failure | Invalid malformed invitation code rejected cleanly | PASS | `invalidInvitationCode`, message "The invitation code is not valid." |
| Failure | Well-formed unknown invitation code rejected cleanly | PASS | `invalidInvitationCode`, "does not match any active game" |
| Failure | Expired invitation removed by signaling and rejected cleanly | PASS | Backend resolve returned `sessionNotFound`; guest join rejected as `invalidInvitationCode` |
| Failure | Unauthorized relay access: wrong token, unknown channel, duplicate opener/joiner rejected; valid pair forwards bytes only | PASS | `driver_security_run9_console.txt`: relay probe passed |
| Failure | Invalid secure-channel fingerprint rejected | PASS | Security case `fingerprint` passed |
| Failure | Malformed frame, oversized message, and replay rejected | PASS | Security cases `malformed`, `oversized`, `replay` passed |
| Failure | Unauthorized peer/channel access rejected and paired relay stays raw/opaque | PASS | Security case `unauthorized` passed; relay probe passed |
| Failure | Relay interruption: guest detects connection loss, fails closed, blocks further commands | PASS | `SessionEndedEvent(connectionLost=true)`, status `failed`, command error `connectionLost` |
| Failure | Automatic relay interruption recovery/retry | NOT IMPLEMENTED | No silent resume; retry/reconnect flow absent |
| Failure | Host process termination: guest detects loss and fails closed | PASS | Guest received `SessionEndedEvent(connectionLost=true)`, status `failed` |
| Security | Relay traffic remains encrypted and relay cannot read plaintext game/lobby messages | PASS | Opaque capture of 28,097 relay bytes: 8 plaintext markers checked, 0 leaked (`failure_matrix_run4_console.txt`) |
| Validation | Full Flutter test suite | PASS | 455/455 passing (`final_flutter_test_console.txt`) |
| Validation | Backend test suite | PASS | 26/26 passing (`dart test` in `backend/`) |
| Validation | Static analysis and formatting | PASS | `flutter analyze` clean; `dart analyze` in `backend/` clean; `dart analyze tool/acceptance` clean; format check clean |
| Validation | Windows release build | PASS | `flutter build windows --release` succeeded (`final_build_windows_console.txt`) |

**Scope boundary and remaining limitations.**
- This is local loopback verification only. It does not verify or deploy AWS API
  Gateway/Lambda/DynamoDB, a public Internet-facing relay, TLS on public endpoints, real
  NAT traversal, external-network latency/bandwidth, or a second physical PC. The
  DynamoDB code path remains covered only by backend unit tests; no AWS resources or
  credentials were used.
- Running-game guest disconnection does not mark/remove the player from the
  authoritative game/lobby state. Waiting-lobby disconnects are handled and tested;
  in-game disconnect handling, grace period and reconnect ownership are not implemented
  in this audit and remain a documented Milestone 7/9 gap.
- Authorized reconnection and relay retry/recovery are not implemented; failure handling
  is fail-closed with clear events/status and no automatic or silent resume.
- Relay confidentiality was checked by capturing opaque bytes on the relay path and
  scanning for known lobby/game plaintext markers, in addition to the cryptographic
  channel tests; this is behavioral acceptance evidence, not a formal traffic-analysis
  proof.
- No AWS deployment was started; deployment remains out of scope for this audit.


## Milestone 10 — Multiplayer Session Continuity

**Status: DEFERRED — NOT IMPLEMENTED.**

Milestone 10 (Multiplayer Session Continuity) has not been implemented. No reconnection implementation has been delivered or verified.

- **Milestone 11: Diplomacy & International Relations.**
  - Implemented a complete, playable diplomacy system in pure Dart, integrated
    into the authoritative `GameState`:
    - `lib/game_engine/diplomacy/`: `DiplomaticRelation` (symmetric pair record
      with `RelationshipState` neutral/friendly/allied/hostile and shared
      reputation), `Proposal` + `ProposalStatus` + `AgreementType`,
      `Treaty` + sealed `TreatyTerms` hierarchy (`AllianceTerms`,
      `NonAggressionTerms`, `TradeTerms`, `TributeTerms`, `VassalageTerms`),
      `DiplomaticEvent` log, `DiplomacyState` container, and `DiplomacyRules`.
    - `DiplomaticCommands` turn-aware command layer plus `GameCommandKind`/
      `GameCommandRequest` diplomacy variants (offer/accept/reject/withdraw/
      terminate) and `HostedGameSession` + LAN server parsing for networked play.
  - Treaty types: Alliance, Non-Aggression Pact, Trade Agreement, Tribute,
    Vassalage, each with defined duration and deterministic effects. Treaty
    activation, expiration, voluntary termination, renewal proposals, violations,
    reputation penalties, and historical records are all handled. Recurring
    obligations (trade, tribute, vassalage) execute at the deterministic
    end-of-round point via `TurnManager.endTurn` -> `DiplomacyRules.resolveRound`,
    with affordability validation and atomic, non-negative resource transfers.
  - Vassalage enforces single-overlord relationships; vassal rebellion on
    failed tribute terminates the treaty and turns the pair hostile. Alliance
    termination and NAP breaking apply reputation penalties. Failed obligations
    are recorded as events and never silently ignored.
  - Hot-seat privacy preserved: only the active player may act; incoming
    proposals are surfaced to the receiving ruler on their turn. Online play
    routes every diplomatic intent through the existing host-authoritative
    command architecture; clients cannot modify diplomatic state directly.
  - Added a dedicated Diplomacy UI (`lib/features/game/presentation/diplomacy_page.dart`)
    consistent with the dark medieval visual design: relationships, active
    treaties, incoming/outgoing proposals, treaty history, and a proposal
    composer dialog with accept/reject/withdraw/terminate actions, plus a
    Diplomacy entry point on the game top bar. Uses existing reusable
    components (`GamePanel`, `GameButton`, `GameDialogFrame`, `AppStrings`).
  - `GameState` and `GameController` extended with immutable `DiplomacyState`
    and async diplomatic command methods (`offerProposalAsync`,
    `acceptProposalAsync`, `rejectProposalAsync`, `withdrawProposalAsync`,
    `terminateTreatyAsync`), with `DiplomacyError` surfaced via
    `GameCommandResult`.
  - `flutter analyze` (lib/game_engine, lib/features, lan host server) and the
    full `flutter test` suite (455 tests) pass.`
- Persistent disconnected-player identity: disconnected players retain their host-assigned identity within a grace period.
- Secure, session-scoped reconnection credentials: reconnection requires scoped credentials that cannot be reused across sessions.
- Credential expiration and replay protection: reconnection credentials expire and are single-use / replay-protected.
- Host-authorized reconnection: only the host may authorize a guest's reconnection.
- Authoritative game-state synchronization after reconnection: a reconnecting guest must receive an authoritative snapshot of current game state.
- Duplicate action prevention: actions submitted during disconnect/reconnect must not be duplicated or misapplied.
- Reconnection UI and connection-state indicators: UI surfaces reconnecting/disconnected status and lets players initiate reconnect.
- Host termination and session-expiration behavior: behavior when the host terminates the session or it expires must be defined and fail closed.

Scope boundary: this documentation covers local loopback verification only. No real Internet, AWS deployment, public TLS endpoint, NAT traversal, or second-PC testing has been performed for Milestone 10.

## Command Payload Typing Refactor (prepares Economy / Milestone 13)

Refactored `GameCommandRequest` from a large constructor with many nullable fields and per-command named constructors into a thin wrapper over a sealed `GameCommandPayload`. Each command family now has its own typed payload subclass with validation and JSON round-trip codecs:

- `BuildingCommandPayload` (constructBuilding, upgradeBuilding)
- `TurnCommandPayload` (endTurn)
- `DiplomaticCommandPayload` (offerProposal, acceptProposal, rejectProposal, withdrawProposal, terminateTreaty)
- `MilitaryCommandPayload` (military) — wraps `MilitaryCommand` with `toMap()`/`fromMap()`
- `MarketCommandPayload` (marketBuy, marketSell)
- `TradeCommandPayload` (createTradeOffer, acceptTradeOffer, rejectTradeOffer, cancelTradeOffer)
- `ContractCommandPayload` (createContract, terminateContract)
- `BankingCommandPayload` (deposit, withdraw)
- `LoanCommandPayload` (createLoan, repayLoan, restructureLoan)
- `CollateralCommandPayload` (pledgeCollateral, releaseCollateral)

Key rules preserved and enforced:
- Host-authoritative validation on receipt; clients never trusted for prices, balances, ownership, or transaction outcomes.
- `kind` is now a derived getter; `toJson()` emits `{'kind': ..., ...payload.toJson()}`; `fromJson` parses kind then delegates to `GameCommandPayload.fromJson(kind, fields)`.
- All existing named constructors preserved as delegates; economy named constructors added.
- Shared field-parsing helpers: `_requiredString`, `_requiredInt`, `_positiveInt`, `_nonNegativeInt`, `_requiredBool`, `_enumByName`, `_optionalEnum`, `_optionalInt`.

Updated consumers:
- `HostedGameSession.submitGameCommand` switches on typed payloads; removed direct `request.settlementId`/`.buildingType`/`.militaryData` accesses.
- `lan_host_server.dart` `_handleGameCommand` parses `GameCommandRequest.fromJson(message.payload)` and maps `ArgumentError` → `invalidMessage`.
- `lan_client_connection.dart` and `http_multiplayer_session_factory.dart` clients send `request.toJson()` (full payload).
- `game_controller.dart` command methods build typed payloads.
- `military_command.dart`: added `MilitaryCommand.toMap()`/`fromMap()`.
- Tests updated to assert on `submitted.single.kind` and cast payload to typed subtypes.
- Payloads exported from the `game_engine` barrel.

Validation: `dart format` applied to all changed files; `flutter analyze` reports zero new errors in refactored files (remaining errors are pre-existing Milestone 13 economy-implementation gaps: missing `economic_events.dart`, `ContractTerms.obligor`, `GameState.bankingState`/`contractState`, `Region`/`World`/`EconomicEvent`, and `game_controller.dart` references to `_crowns`/`obligor`/`bankingState`). Full test suite and Windows release build are blocked by those pre-existing gaps, not by this refactor.

## Milestone 14 Checkpoint
- Political engine and `PoliticalCommands` exist and are complete.
- Multiplayer political command payloads and authoritative `HostedGameSession` dispatch are implemented. `GameController` political methods, client UI command integration, and political UI are NOT yet implemented; do not treat political multiplayer integration as complete until those are added.
- Added 13 typed `GameCommandPayload` subclasses and `GameCommandKind` values in `networking_contracts.dart`: `establishClaim`, `strengthenClaim`, `challengeClaim`, `withdrawClaim`, `requestRecognition`, `negotiateCouncilEstate`, `createPoliticalProposal`, `acceptPoliticalProposal`, `rejectPoliticalProposal`, `withdrawPoliticalProposal`, `endorseClaimant`, `proposeSuccessionAgreement`, `attemptRestoration`. The four proposal kinds avoid collisions with the existing diplomatic proposal kinds.
- Political payloads JSON round-trip and reject malformed/blank identifiers, invalid enum names, unknown fields, forged outcome/balance/legitimacy fields, and proposal fields irrelevant to the selected `PoliticalProposalType`. Payloads carry player intentions only.
- `HostedGameSession.submitGameCommand` routes all 13 kinds through `PoliticalCommands`/`PoliticalRules`, binds acting and claimant ids to the connection-bound `playerId`, relies on active-turn/profile/permission validation, rejects non-future expiration on proposal creation and expired proposals on accept/reject/withdraw, validates succession participants are proposer/receiver, and assigns `_gameState` only after a successful command (rejections leave state unchanged).
- `lan_host_server.dart` maps `PoliticalException` to `NetworkErrorCode`: `notActivePlayer` -> `outOfTurn`; identity/permission errors (`unknownPlayer`, `claimNotYours`, `notProposer`, `notReceiver`, `coronationNotClaimant`) -> `unauthorized`; other political domain errors -> `invalidAction`. The fake multiplayer host mirrors out-of-turn/invalid-action rejection.
- Political model fixes required for authoritative dispatch/sync: `PoliticalRules.grantRecognition` now checks the target profile's `recognizedBy` set for duplicate recognition (previously it checked the recognizer), and value equality was added to all political proposal terms (`RecognitionTerms`, `CouncilSupportTerms`, `ConcessionTerms`, `SuccessionAgreementTerms`, `ConstitutionalSettlementTerms`, `CoronationTerms`), `ClaimRequirements`, and `RestorationConditions` so serialized political state round-trips equal for client synchronization.
- Tests added/extended: `test/game_engine/multiplayer/political_command_payload_test.dart` (round-trip/kind mapping/intention-only/validation for all 13 payloads), `test/game_engine/multiplayer/hosted_political_dispatch_test.dart` (accepted transitions, costs/legitimacy/state changes, duplicate/out-of-turn/unauthorized/expired/insufficient-legitimacy rejection with state unchanged, all proposal terms, succession participant validation), and `test/infrastructure/networking/lan_multiplayer_integration_test.dart` (authoritative host rejection/broadcast, unauthorized mapping, malformed political payload rejection). Focused results: `flutter test test/game_engine/multiplayer` passes (84 tests); focused LAN political and raw-command tests pass.
- `dart format` applied to all changed Dart files. `flutter analyze` reports no new errors in changed files; pre-existing `undefined_method` `stageGrant` in `lib/infrastructure/networking/http_multiplayer_session_factory.dart:433` remains and full analyzer output is not clean (remaining warnings are pre-existing).
- Pre-existing blocker: `test/infrastructure/networking/serialization_test.dart` (`GameStateCodec round-trips the complete game state after commands`) fails because `GameStateCodec` does not serialize/restore `GameState.economicState` (decoded reports 0 vs 3 after end-of-round). This is an unrelated Milestone 13 economy/networking gap and was not changed here.
- Exact next step: add `GameController` political command methods plus client API/UI integration and political UI; resolve pre-existing economic-state serialization and `http_multiplayer_session_factory.dart` analyzer blockers separately.

## Milestone 15 — Beta 0.1 Preparation (Closed Beta)

Release preparation milestone. No new gameplay features. Branch `release/beta-0.1-prep` based on `origin/main` (`babd4f2`).

### Integrated feature branches
- `fix/networking-stage-grant` (`ce9cd53`) — merged as commit `789a2f4` (normal merge commit). Restores `stageGrant` on `AtomicJoinGrantStore`, resolving the compile error in `http_multiplayer_session_factory.dart:433` and allowing the networking tests to load.
- `feature/political-ui` (`b9ab011`) — already an ancestor of `origin/main` (`babd4f2`); no separate merge commit required, political UI present in the base.

### Stabilization fixes
- `lib/game_engine/politics/political_state.dart`: `PoliticalState.hashCode` now combines per-entry profile hashes in sorted order, fixing a hashCode/== contract violation (equal states built with different map insertion orders hashed differently). Resolves `game_setup_test` "same configuration produces identical state".
- `test/features/game/game_flow_test.dart` and `test/game_engine/turns/turn_manager_test.dart`: corrected end-of-round expectations to reflect that `EconomicRules.resolveRound` records an `EconomicReport` per player into `economicState.reports` (intended behavior, previously asserted as empty).
- `test/features/game/presentation/political_page_test.dart`: added 8 focused widget tests (political screen rendering, legitimacy and influence, council estates, crown claims, political proposals, restoration status, navigation to the Political screen, controller-driven disabled button states, and an establish-claim interaction through `GameController`).

### Test results
- `flutter analyze`: zero errors (98 pre-existing warnings/infos, no new issues introduced).
- Full `flutter test`: 487 passing, 4 failing (all pre-existing, documented below).
- `flutter build windows --release`: success (`build/windows/x64/runner/Release/ashes_of_the_crown.exe`).

### Remaining limitations (Beta 0.1 blockers)
- `serialization_test.dart`: `GameStateCodec round-trips the complete game state after commands` — `GameStateCodec` does not serialize/restore `GameState.economicState` (decoded reports 0 vs 3). Genuine multiplayer state-sync defect; feature-scale fix (15+ nested economy types need serialization). Pre-existing on `origin/main`.
- `lan_multiplayer_integration_test.dart`: `LAN gameplay authority host starts the game, validates commands and broadcasts accepted state` — host broadcasts the game state via `GameStateCodec`, but the codec drops `economicState`, so `client.gameState` never equals the host's `initial` state. Same root cause as above; pre-existing.
- `navigation_journeys_test.dart`: `local hot-seat journey: ...` — pre-existing `RenderFlex` overflow of 33 pixels on the right during GamePage rendering in the default 800x600 test window. Minor UI layout issue, does not affect gameplay.
- `lobby_page_test.dart`: `LobbyPage client lobby follows the host start and live turn changes` — same pre-existing 33-pixel right overflow. Minor UI layout issue.

### Beta 0.1 scope
- Windows closed beta only. LAN/local multiplayer is supported. Internet multiplayer is NOT production-ready: rendezvous is loopback-only, no NAT traversal, no public endpoint, no reconnection. Do not deploy backend services.

