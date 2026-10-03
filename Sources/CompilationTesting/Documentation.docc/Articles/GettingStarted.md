# Getting started

Import CompilationTesting and pass a string of Swift source to ``assertCompilation``:

```swift
import CompilationTesting
import Testing

@Test func conversion() async {
  await assertCompilation {
    """
    let x = 1
    let y = x + "!"
    """
  } diagnostics: {
    """
    let x = 1
    let y = x + "!"
              ˄
              ╰─ error: binary operator '+' cannot be applied to operands of type 'Int' and 'String'
              ╰─ note: overloads for '+' exist with these partially matching parameter lists: (Int, Int), (String, String)
    """
  }
}
```

When the test first runs, the diagnostics are rendered inline into the test source at the
assertion's call site. Once the snapshot is present, the assertion verifies that the compiler
continues to produce exactly the same diagnostics.

If the source should compile cleanly, omit the `diagnostics` closure:

```swift
@Test func validSource() async {
  await assertCompilation {
    """
    let x = 1
    let y = x + 1
    """
  }
}
```

The source is compiled with the `swiftc` used by the test process. ``assertCompilation`` is
asynchronous because compilation runs in a subprocess.
