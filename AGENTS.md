# Agent guidelines

- Change as little code as possible.
- Keep code comments as short as possible.
- Give variables and functions the most informative names possible.
- Try not to use real names in new tests.
- Extract a small helper for any expression repeated more than twice.
- Normalize a value once (e.g. blank string to `nil`) instead of re-checking it downstream.
- Prefer one pass (`filter_map`, `find`) over building, compacting and filtering arrays in several steps.
- Name intermediate values instead of nesting long expressions in method arguments.
- Use library helpers (e.g. `response.success?`) over hand-written equivalents.
- In specs, use helpers for setup repeated across tests.
