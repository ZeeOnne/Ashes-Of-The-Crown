# presentation

Shared presentation building blocks used across features: the atmospheric
backdrop, ornamental dividers, and other reusable visual primitives.

Screen-specific widgets live with their feature under
`lib/features/<feature>/presentation/`. The theme and typography live in
`lib/core/theme/`.

## Rules

- May depend on `core` and `shared`.
- Must not import `features` or `infrastructure`.
