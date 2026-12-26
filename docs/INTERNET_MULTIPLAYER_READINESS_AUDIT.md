# Internet Multiplayer Readiness Audit

Read-only audit. No implementation changes.

## Current architecture and limitations

- LAN TCP networking (Milestone 7): host binds `0.0.0.0` on a configurable port (default 40404), clients connect by IP/port; authoritative host runs lobby/game.
- Milestone 8 ASC-v1 secure channel: X25519 handshake, Ed25519 host identity, ChaCha20-Poly1305, single-use grants, transcript hashing.
- Milestone 8B `AtomicJoinGrantStore`: in-memory, single-isolate synchronous compare-and-remove; permanent claim before proof verification.
- Rendezvous service (`lib/infrastructure/networking/rendezvous_service.dart`) is loopback-only (`InternetAddress.loopbackIPv4`, port 40501) with a local relay (port 40502). It coordinates private invitations and approval but provides no Internet reachability.
- No NAT traversal, no public endpoint, no relay deployed, no reconnection, no clock sync, per-isolate grant atomicity.

Limitations preventing Internet TCP:
- Loopback-only rendezvous; host TCP binds LAN interface with no public IP.
- No NAT/firewall traversal; clients behind different NATs cannot open inbound connections to the host.
- Host identity fingerprint distribution is out-of-band (assumed authentic).
- Grant store per-isolate; cross-process/persistent storage needs transactional CAS.
- No reconnection/abandoned-session handling; disconnect removes waiting player but leaves in-game state.

## Recommended architecture diagram

```
Clients (Windows) <-> AWS Rendezvous/Signaling (HTTPS/WSS) <-> Host (Windows, authoritative)
   |                                                                |
   |--- direct TCP attempt (STUN-discovered endpoints / hole punch) --|
   |--- fallback: TCP relay over AWS (optional) ---------------------|
```

AWS hosts only signaling/discovery/invitation; game simulation stays on host.

## AWS service responsibilities

- API Gateway (REST or WebSocket) + Lambda: invitation code validation (hashed), host registration, session discovery, signaling messages, expiration. Stateless; minimal cost.
- DynamoDB (on-demand): sessions keyed by hashed code, TTL for expiration, conditional writes for atomic grant claims.
- AWS IoT Core or API Gateway WebSocket: persistent signaling channel (optional); cheaper alternative: short-poll HTTPS.
- Amazon Cognito (optional): anonymous/unauthenticated identities for abuse limiting; or API keys + rate limits.
- STUN (self-hosted on EC2 t3.micro or third-party free): endpoint discovery for NAT traversal.
- Optional relay: EC2 t3.micro or Fargate running TCP relay; billed by uptime + data transfer. Or use a managed TURN service.

Limitations: WebSocket connections have idle timeouts; DynamoDB TTL is eventual; Lambda cold starts; no guaranteed low latency for signaling.

## TCP/NAT traversal compatibility analysis

- Raw TCP cannot traverse most NATs without hole punching; symmetric NATs defeat it.
- Direct TCP requires host port forwarding or UPnP; not reliable across consumer routers.
- Recommendation: attempt direct TCP using STUN-discovered reflexive endpoints with short timeout; fall back to relay. Keep TCP transport for game data (host-authoritative), avoid protocol rewrite if possible. Relay can be TCP-compatible (byte stream tunnel) preserving framing.

## Direct connection and relay strategy

1. Host registers reflexive + local endpoints with rendezvous.
2. Client resolves code; receives endpoints + relay offer.
3. Client tries direct TCP to each endpoint (bounded timeout).
4. On failure, connect to relay channel (granted by host approval) and tunnel framed TCP.
5. Relay terminates TLS? Keep game traffic inside ASC-v1; relay is untrusted byte pipe.

## Security model

- Invitation codes stored as SHA-256 hashes; plaintext only at client/host.
- Host identity key (Ed25519) fingerprint distributed via rendezvous (signed registration?).
- Clients verify fingerprint out-of-band or via TOFU with warning.
- Grants single-use, atomic claim, 30s expiry, host clock trusted.
- Rate limiting: max failed lookups per connection (5/min) already defined; extend per-IP and per-code.
- Brute force: code entropy (recommend >= 128 bits), hash comparison, exponential backoff, IP reputation.

## Reconnection strategy

- Host reconnect: if host TCP drops but rendezvous session alive, host re-registers with same session id? Need idempotent re-registration with proof.
- Client reconnect: re-resolve code, re-request approval; host may auto-approve known player within grace window.
- Abandoned sessions: TTL on rendezvous session; host heartbeat; if host offline > N minutes, close session and notify.
- In-game disconnect: mark player disconnected; allow rejoin with same identity/grant within grace; otherwise remove after timeout.

## Cost drivers and estimated monthly scenarios

- API Gateway: ~$1 per million requests; WebSocket connection minutes ~$0.0008 per million connection-minutes.
- Lambda: free tier 1M req/month; ~$0.20 per million beyond.
- DynamoDB on-demand: ~$1.25 per million writes, $0.25 per million reads; storage $0.25/GB.
- Data transfer out: ~$0.09/GB (first 10TB).
- Relay EC2 t3.micro: ~$8-10/month if always on; data transfer extra.
- STUN on t3.micro similar.

Scenarios:
- Low (10 sessions/day, avg 4 players): signaling only, <$5/month.
- Medium (100 sessions/day): ~$20-40/month.
- High (1000 sessions/day with relay usage): $100-300/month depending on relay bandwidth.

## Implementation milestones and dependencies

1. M9: Cloud rendezvous (AWS API Gateway + Lambda + DynamoDB) replacing loopback service; preserve contracts.
2. M10: STUN endpoint discovery + direct TCP attempt.
3. M11: TCP relay fallback service.
4. M12: Reconnection + abandoned session handling.
5. M13: Rate limiting/abuse protection + monitoring.
Dependencies: host-authoritative logic unchanged; LAN preserved; no new packages if possible.

## Unresolved risks and decisions requiring approval

- Whether to deploy any AWS resources (cost/approval).
- Choice of relay transport (TCP tunnel vs WebSocket) and hosting.
- Fingerprint distribution/trust model (TOFU vs pre-shared).
- Grant atomicity across isolates (needs DB CAS).
- Host clock trust and time sync.
- Whether to support symmetric NATs (relay mandatory).
- Reconnection grace periods and abandoned-game policy.
- Mobile (Android/iOS) validation still pending.

## Beta 0.1 Scope

Beta 0.1 is a closed Windows beta focused on LAN/local multiplayer and single-player.

- LAN TCP multiplayer works (Milestone 7): one host binds `0.0.0.0` on a configurable port, clients join by IP/port/ruler name, host-authoritative lobby and game state.
- Internet multiplayer is NOT part of Beta 0.1 and is NOT production-ready: the rendezvous service is loopback-only, there is no NAT traversal, no public endpoint, no relay deployed, no reconnection, and no clock sync. No backend services are deployed for Beta 0.1. Internet multiplayer is deferred to Milestones M9-M13.
- Closed beta gate: Windows release build passes, `flutter analyze` reports zero errors, and LAN multiplayer regression tests pass (the pre-existing `serialization_test`/`lan_multiplayer_integration_test` failures and the two RenderFlex UI overflows are documented in `docs/DEVELOPMENT_PROGRESS.md` under Milestone 15).
