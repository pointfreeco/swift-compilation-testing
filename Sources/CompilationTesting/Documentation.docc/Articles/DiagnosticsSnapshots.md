# Diagnostic snapshots

When diagnostics are expected, the snapshot contains the complete source file that was compiled.
Each diagnostic is inserted beneath the source line and column reported by the compiler:

```swift
let x = 1
let y = x + "!"
          ˄
          ╰─ error: binary operator '+' cannot be applied to operands of type 'Int' and 'String'
```

Keeping the complete source in the snapshot makes diagnostics that refer to declarations, macro
attributes, or surrounding context easier to understand.

The renderer preserves compiler severity and message text, including useful notes and fix-it
suggestions. Notes that only
say `in expansion of macro` are omitted because they point into synthesized macro output rather
than the source being tested. If `swiftc` cannot be started or exits without a parseable
diagnostic, the assertion records the compiler failure and its output instead.

## What compilation tests prove

An assertion with a `diagnostics` snapshot proves that the source produces those diagnostics. It
does not execute the source or inspect runtime behavior. This makes compilation tests a good fit
for negative guarantees such as unavailable APIs and invalid macro expansions.
