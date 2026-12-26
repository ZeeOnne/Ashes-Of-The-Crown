# Internet Multiplayer Implementation Plan — Milestone 8C

## Scope and constraints

Documentation only. No code changes. Preserve LAN, hot-seat, host-authority, ASC-v1. No new dependencies. No AWS resources created.

## Phase breakdown

### Phase 0 — Contracts and interfaces (M9 prep)
- Define `RendezvousClient` interface abstracting loopback vs cloud.
- Define session record schema (DynamoDB).
- Define grant claim CAS contract.
- Acceptance: interface compiles in isolation (future).

### Phase 1 — Cloud rendezvous (M9)
- Implement AWS API Gateway + Lambda + DynamoDB.
- Replace loopback rendezvous_service behind interface.
- Preserve existing contracts: register, resolve, heartbeat, close.
- Tests: loopback parity tests against cloud mock.

### Phase 2 — STUN + direct TCP (M10)
- Add STUN client (pure Dart UDP) for reflexive endpoint discovery.
- Host registers endpoints.
- Client attempts direct TCP with bounded timeout.
- Fallback to relay on failure.

### Phase 3 — TCP relay (M11)
- Build relay service (Dart or Rust) on EC2/ECS.
- Host outbound connection + auth.
- Client outbound connection + grant validation.
- Stream bridging, limits, heartbeats, cleanup.

### Phase 4 — Reconnection (M12)
- Host re-registration idempotency.
- Client re-resolve + re-approve within grace.
- Disconnected player tracking in lobby/game.

### Phase 5 — Abuse protection (M13)
- Rate limits, exponential backoff, IP reputation.
- Monitoring/alerting.

## Future Implementation Plan — Multiplayer Session Continuity (Milestone 10)

Milestone 10 is deferred and not implemented. When work resumes, the sensible sequence is:

1. Define disconnected-player lifecycle and turn behavior (grace period, turn handling while a player is disconnected, removal after expiry).
2. Implement host-side disconnected-player preservation (retain host-assigned identity and state for disconnected players within the grace period).
3. Implement secure reconnection authorization (session-scoped, single-use, expiring reconnection credentials; host-authorized; replay protection).
4. Implement authoritative snapshot recovery (reconnecting guest receives current authoritative game/lobby state).
5. Integrate reconnect UI (reconnecting/disconnected status indicators and reconnect initiation).
6. Test repeated disconnect/reconnect scenarios using separate processes.

No fake implementation classes, placeholder APIs, or nonfunctional reconnection buttons should be added.

## Dependencies

- M7 LAN TCP transport (exists).
- M8 ASC-v1 secure channel (exists).
- M8B AtomicJoinGrantStore (exists; to be replaced by DynamoDB CAS).
- No new packages if possible (STUN via dart:io UDP).

## Risks

- Cross-isolate atomicity requires DynamoDB CAS.
- Host clock trust remains.
- Fingerprint distribution trust model (TOFU).
- Relay uptime cost.

## Acceptance criteria

- Docs created/updated.
- No code changes.
- Plan references audit as source of truth.
- Security assumptions documented.
