# shared

Layer-agnostic, pure Dart building blocks reused across features, adapters, and
the game engine (for example: result/error types, identifiers, or deterministic
random helpers).

## Rules

- Pure Dart only: no Flutter or `dart:ui` imports.
- Must not import `core`, `presentation`, `features`, `infrastructure`, or
  `game_engine`, so every layer can depend on `shared` without cycles.

## Status

Currently empty; utilities are added only when a real need appears.
