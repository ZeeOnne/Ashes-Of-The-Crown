# Internet Multiplayer Architecture Specification — Milestone 8C

Source of truth: `docs/INTERNET_MULTIPLAYER_READINESS_AUDIT.md`. No code changes in this milestone.

## 1. Overview

- Host's Windows PC is authoritative; host is also a player.
- AWS provides signaling, private invitation discovery, session coordination.
- DynamoDB manages session records, expiration, atomic grant claims.
- Direct TCP attempted when possible; TCP-compatible relay fallback required.
- Relay forwards encrypted bytes only; never executes game rules.
- Max 8 players.
- LAN and local hot-seat preserved.

## 2. Architecture diagram

```
[Clients (Windows)]  <--HTTPS/WSS signaling-->  [AWS API Gateway + Lambda]
       |                                                    |
       |--- STUN endpoint discovery --->  [STUN on EC2]     |
       |                                                    |
       |--- direct TCP attempt (STUN endpoints) ----------> [Host (Windows, authoritative)]
       |--- fallback: TCP relay tunnel -------------------> [Relay (EC2/ECS)] --TCP--> [Host]
```

Game simulation remains on host. AWS never runs rules.

## 3. Host connection lifecycle

1. Host registers private session with AWS:
   - POST/WS `register_session`: host identity fingerprint (Ed25519 pub), reflexive+local endpoints, session id, code hash (SHA-256), expiry.
   - DynamoDB conditional put: `attribute_not_exists(codeHash)`.
2. Establishes outbound relay connection:
   - Host opens persistent outbound TCP/TLS to relay, authenticates with session id + host proof (signed challenge).
   - Relay records mapping session id -> host connection.
3. Publishes availability:
   - Rendezvous record marked `active`; code hash resolvable by clients.
4. Network changes:
   - Host re-registers endpoints on interface change; idempotent upsert keyed by session id + host identity.
   - STUN re-discovery.
5. Heartbeat:
   - Host sends heartbeat every 15s to rendezvous; relay heartbeat every 10s.
   - Missed 3 heartbeats -> session marked stale; clients notified.
6. Close/expire:
   - Explicit `close_session` deletes record, closes relay channel, notifies clients.
   - TTL expiry (default 4h) auto-deletes; relay cleans up on session expiry.
   - Host process termination -> rendezvous TTL expires; relay connection drops; clients get session-ended.

## 4. Friend connection lifecycle

1. Enter invitation code (plaintext, client-side).
2. Discover host session:
   - Client hashes code, queries rendezvous `resolve(codeHash)` -> endpoints, fingerprint, relay offer, grant instructions.
   - Rate limited per IP/code.
3. Request permission to join:
   - Client sends join request via signaling; host approves/denies (existing lobby flow).
   - On approval host issues single-use join grant (32-byte secret, 30s expiry) via rendezvous/relay control channel.
4. Verify host identity:
   - Client compares received Ed25519 fingerprint to out-of-band/TOFU value; warns on mismatch.
5. Establish transport:
   - Try direct TCP to each STUN endpoint (bounded 5s).
   - On failure connect to relay channel (granted), tunnel framed TCP.
6. Complete ASC-v1 handshake:
   - X25519, Ed25519 signature, ChaCha20-Poly1305, single-use grant claim (atomic), transcript hash.
7. Join authoritative lobby:
   - Existing protocol messages over secured channel.

## 5. TCP relay design

- Host-to-relay: outbound TCP/TLS from host; auth via signed session proof; persistent.
- Client-to-relay: outbound TCP/TLS from client; auth via join grant + session id.
- Multiplexing: relay keys connections by (session id, connection id); frames tagged with 4-byte connection id prefix over a shared byte stream OR separate TCP connections per client. Preferred: one TCP connection per party, relay bridges streams by session; connection id in framing.
- Limits: max 8 clients per session; max frame 64 KiB; max message 256 KiB aggregate; per-session bandwidth cap.
- Timeouts: connect 10s; idle 60s; heartbeat 10s (miss 3 -> drop).
- Cleanup: on disconnect remove mapping; notify peer; session expiry purges all.
- Forwarding: relay copies encrypted bytes only; no plaintext inspection; no game logic.
- Unauthorized access: grant validation at relay? Relay validates session existence and grant claim via rendezvous/DynamoDB before bridging; host remains final authority via ASC-v1.

## 6. AWS service design

- API Gateway (REST) + Lambda: signaling, registration, discovery, code validation, grant issuance. Stateless, low cost. Alternative: API Gateway WebSocket for push; trade-off connection minutes cost.
- DynamoDB on-demand: sessions keyed by codeHash; conditional writes for atomic grant claims; TTL for expiry. Alternative: Aurora Serverless (higher cost/complexity).
- Relay hosting: EC2 t3.micro or ECS Fargate running TCP relay process; billed by uptime + data transfer. Alternative: managed TURN (higher cost, less control).
- STUN: self-hosted on EC2 t3.micro or third-party free STUN. Alternative: managed STUN.
- Secrets/config: AWS Secrets Manager / SSM Parameter Store for relay keys, host signing seeds (host keeps private key locally; only public fingerprint in cloud). API keys in SSM.
- Cognito optional for anonymous identity/abuse limiting; alternative: API keys + rate limits.

Why each required: API Gateway = public HTTPS entry; Lambda = stateless logic; DynamoDB = atomic CAS + TTL; EC2/ECS = long-lived TCP relay; Secrets Manager = secret storage.

## 7. Security

- Invitation code entropy: >=128 bits (e.g., 20+ char base32); stored as SHA-256 hash only.
- Expiration: default 4h, configurable; TTL enforced by DynamoDB + application check.
- Atomic grant claims: DynamoDB conditional write `UpdateItem SET state='claimed' WHERE state='active' AND expiresAt > now`; affected count must be 1 else reject. Replaces in-memory AtomicJoinGrantStore for cross-instance.
- Host fingerprint verification: Ed25519 public key fingerprint distributed via signed registration; client TOFU with warning on mismatch.
- ASC-v1 integration: unchanged handshake over tunneled TCP; grant claim before proof verification.
- Rate limits: per IP 5 failed lookups/min; per code 10 attempts/min; exponential backoff; IP reputation.
- Replay/unauthorized: single-use grants; strict in-order seq; channel destruction on tag failure; relay validates session/grant before bridging.
- Secret storage: host private key never leaves host; cloud stores only public fingerprint; relay signing keys in Secrets Manager; no secrets in logs.

## 8. Failure recovery

- Host crash: rendezvous TTL expires; relay drops; clients notified session-ended; no automatic game recovery (host process terminated).
- Host Internet outage: heartbeats fail; session marked stale after 45s; clients may retry reconnect for grace window (5 min) then session closed.
- Friend disconnect: mark player disconnected in lobby/game; allow rejoin with same identity/grant within grace (2 min); otherwise remove.
- Relay outage: clients/host attempt direct TCP retry; if relay down, sessions requiring relay fail gracefully with retry prompt.
- Expired invitations: resolve returns not-found; client prompted for new code.
- Abandoned lobbies: TTL cleanup; no host heartbeat -> auto-close after 10 min.
- Reconnection: client re-resolves code, re-requests approval; host auto-approves known player within grace.

## 9. Cost and deployment

Idle signaling costs: API Gateway requests, Lambda invocations, DynamoDB reads/writes, storage. Active relay costs: EC2/ECS uptime + data transfer out.

Illustrative monthly:
- Low (10 sessions/day, 4 players): signaling only, <$5.
- Medium (100 sessions/day): $20-40.
- High (1000 sessions/day with relay): $100-300 depending on relay bandwidth.

No AWS account creation, paid resources, deployment or public endpoints in this milestone.

## 10. Implementation dependencies

M9: Cloud rendezvous (API Gateway + Lambda + DynamoDB) replacing loopback; preserve contracts.
M10: STUN endpoint discovery + direct TCP attempt.
M11: TCP relay fallback.
M12: Reconnection + abandoned session handling.
M13: Rate limiting/abuse protection + monitoring.

Dependencies: host-authoritative logic unchanged; LAN preserved; no new packages if possible; ASC-v1 reused.

## 11. Acceptance criteria

- Architecture doc + implementation plan created.
- DEVELOPMENT_PROGRESS.md updated.
- No code changes.
- LAN/hot-seat preserved (design constraint).
- Max 8 players enforced in design.
- Relay never executes game rules.
- Host process termination = no automatic recovery.

## 12. Implementation status

The following distinction is preserved throughout this document: verification performed on `127.0.0.1` loopback using separate OS processes is **local verification only**. It is **not** real Internet verification, does not exercise AWS resources, public TLS endpoints, NAT traversal, or a second physical PC, and does not constitute deployment.

### Implemented and locally verified

- Private session signaling over the rendezvous backend.
- Invitation discovery and host approval (single-use join grant issuance).
- TCP relay integration (relay forwards opaque encrypted bytes only; never decrypts game messages or accesses game state).
- Secure-channel communication (ASC-v1: X25519, Ed25519 signature, ChaCha20-Poly1305, atomic grant claim).
- Authoritative gameplay through relay (host remains authoritative; game simulation runs on host).
- LAN and local process-level integration (direct TCP, loopback acceptance flows, host/client lifecycle).

### Not implemented or not verified

- Running-game disconnect continuity (no running-game disconnect update to authoritative host session/game roster).
- Guest reconnection (no grace/reconnect flow; single-use grant is consumed).
- Authoritative state recovery (no snapshot recovery for a reconnecting guest).
- AWS deployment (no AWS resources deployed; no credentials used).
- Public TLS endpoint (no public Internet-facing relay or HTTPS/WSS endpoint).
- NAT traversal (no STUN endpoint discovery or direct TCP attempt over real networks).
- Real external-network testing (requires two physical PCs / external networks; not performed).
