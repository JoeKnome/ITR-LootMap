---
paths:
  - "src/**/*.lua"
  - "tests/**/*.lua"
---

# Lua standards

## Document every function

Every Lua function, **including `local` helpers**, gets LuaLS (EmmyLua) annotations directly above it:

1. A short description of purpose and any non-obvious behavior, constraints or side effects (I/O, hooks, game thread).
2. `--- @param name type` for **every** parameter. Use `any` only when UE4SS userdata really has no better type; `type|nil` when nil is allowed.
3. `--- @return type` for every return value (one line per value).

Module-level public API (`function M.foo`) and module tables are documented the same way. Don't skip "obvious" locals. Keep comments accurate when behavior changes, in the same edit.

```lua
--- Parse a color written as three whole numbers 0-255 ("255, 114, 33").
--- Commas, spaces and surrounding parentheses are all accepted.
--- @param value string
--- @return { R: integer, G: integer, B: integer }|nil color, or nil when unreadable
function ConfigStore.parseColor(value)
```

## Also

- Bump `src/scripts/version.lua` on every shippable edit.
- Console output goes through `Log.debug` (or `Log.always` for the load line, config warnings and hard errors only).
- Never `require` type dumps or `ue4ss-shared` stubs.
- Put logic that doesn't touch UE4SS in a pure module and cover it in `tests/test_pure.lua` (run by `scripts/Test-Config.ps1`); UE4SS-facing modules get a case in `tests/test_map.lua`.
