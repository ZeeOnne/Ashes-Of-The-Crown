# infrastructure

Adapters between the game and everything outside it.

This layer will contain concrete implementations for concerns such as:

- save files and local persistence,
- user settings storage,
- **future player-hosted multiplayer**: LAN discovery, hosting and joining
  sessions, transport connections, and lobby handshakes.

## Rules

- Implements ports (interfaces) defined by `game_engine` or `shared`; it is
  wired into the app in `lib/app/app.dart`.
- May depend on `game_engine`, `shared`, and `core`, plus Flutter/Dart platform
  APIs (for example `dart:io` sockets for hosting).
- Must not import `features` or `presentation`, and must never be imported by
  `game_engine`. The engine stays pure and transport-agnostic so the same rules
  run for local play and for hosted sessions.

## Status

No adapters are implemented in this milestone. Networking is explicitly out of
scope until a later milestone.
