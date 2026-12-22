# Coding Style

## Immutability

Create new objects instead of mutating existing ones. This prevents hidden side effects, eases debugging, and enables safe concurrency.

## File Organization

Prefer many small files over a few large ones:

- High cohesion, low coupling
- 200-400 lines typical, 800 max
- Extract utilities from large modules
- Organize by feature/domain, not by type

## Error Handling

Handle errors explicitly:

- Implement with early return to keep code clean
- Handle errors explicitly at every level
- Provide user-friendly error messages in UI-facing code
- Log detailed error context on the server side
- Never silently swallow errors

## Code Simplification

- If an update extract a function but is ONLY reference by one function then we view this as invalid function which should be flatten inside in the reference function unless really have a good reason for extracting out for that.

## Input Validation

Validate at system boundaries:

- Implement with early return to keep code clean
- Validate all user input before processing
- Use schema-based validation where available
- Fail fast with clear error messages
- Never trust external data (API responses, user input, file content)

## Size and values

- Functions stay under 50 lines.
- Nesting stays at 4 levels or fewer.
- Constants or config hold values that would otherwise be hardcoded.
