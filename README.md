# Diagnostics Snapshots

[![CI](https://github.com/pointfreeco/swift-diagnostics-snapshots/workflows/CI/badge.svg)](https://github.com/pointfreeco/swift-diagnostics-snapshots/actions?query=workflow%3ACI)
[![Slack](https://img.shields.io/badge/slack-chat-informational.svg?label=Slack&logo=slack)](https://www.pointfree.co/slack-invite)

Snapshot test the Swift compiler's diagnostics: assert that code compiles cleanly, or that it
produces exactly the errors, warnings, and notes you expect.

> [!NOTE]
> This library is experimental.

## Motivation

Some of the most important guarantees a library makes are the ones enforced by the compiler: an
API that is unavailable in certain contexts, a deprecation that steers users toward a
replacement, a `Sendable` conformance that must _not_ be inferred, code that must stop compiling
in the Swift 6 language mode. These guarantees are easy to break silently because nothing
exercises them—your test suite only ever contains code that compiles.

This library lets you write those guarantees down as tests. Pass Swift source code to
`assertCompilation`, and the library compiles it and snapshots any diagnostics directly into
your test file:

```swift
import DiagnosticsSnapshots

@Test func conversion() {
  assertCompilation {
    """
    let x = 1
    let y = x + "!"
    """
  }
}
```

When this test first runs, the compiler's diagnostics are automatically rendered inline into the
test source, at the call site:

```swift
@Test func conversion() {
  assertCompilation {
    """
    let x = 1
    let y = x + "!"
    """
  } diagnostics: {
    """
    let y = x + "!"
              ˄
              ╰─ error: binary operator '+' cannot be applied to operands of type 'Int' and 'String'
              ╰─ note: overloads for '+' exist with these partially matching parameter lists: (Int, Int), (String, String)
    """
  }
}
```

If the code compiles cleanly, no `diagnostics` closure is written, and the assertion simply
passes.

## Compiler flags

Flags can be passed to the compiler to test language modes, upcoming features, strict
concurrency, and more, with a vocabulary mirroring SwiftPM's `SwiftSetting`:

```swift
@Test func mutableStatic() {
  assertCompilation(flags: [.languageMode(.v6)]) {
    """
    class Counter {}
    enum Sharing { static var counter = Counter() }
    """
  } diagnostics: {
    """
    enum Sharing { static var counter = Counter() }
                              ˄
                              ╰─ error: static property 'counter' is not concurrency-safe because it is nonisolated global shared mutable state [#MutableGlobalVariable]
                              ╰─ note: convert 'counter' to a 'let' constant to make 'Sendable' shared state immutable
                              ╰─ note: add '@MainActor' to make static property 'counter' part of global actor 'MainActor'
                              ╰─ note: disable concurrency-safety checks if accesses are protected by an external synchronization mechanism
    """
  }
}
```

Untyped flags can be passed alongside typed ones as string literals:

```swift
assertCompilation(flags: [.languageMode(.v6), "-warnings-as-errors"]) {
  // …
}
```

## Testing your own library's diagnostics

The modules of the package under test are automatically importable, so you can snapshot the
diagnostics your own library produces—deprecations, unavailability, macro diagnostics, and so
on:

```swift
@Test func deprecation() {
  assertCompilation {
    """
    import MyLibrary
    useDeprecatedSymbol()
    """
  } diagnostics: {
    """
    useDeprecatedSymbol()
    ˄
    ╰─ warning: 'useDeprecatedSymbol()' is deprecated: Use 'useNewSymbol' instead. [#DeprecatedDeclaration]
    """
  }
}
```

## Pinning toolchains

By default the code is compiled with the toolchain's default compiler (`xcrun swiftc` on Apple
platforms, `swiftc` from the path elsewhere), but any compiler can be described, including
[swiftly](https://www.swift.org/swiftly)-managed toolchains, so a diagnostic can be tested
against the exact compiler versions that produce it:

```swift
@Test func mutexEscape() {
  assertCompilation(
    compiler: .swiftly("main-snapshot-2026-06-24"),
    flags: [.languageMode(.v6)]
  ) {
    """
    import Synchronization
    final class NS { var value = 0 }
    let shared = Mutex(NS())
    nonisolated func escape() -> NS {
      shared.withLock { $0 }
    }
    """
  } diagnostics: {
    """
      shared.withLock { $0 }
                        ˄
                        ╰─ warning: 'inout sending' parameter '$0' cannot be returned; this will be an error in a future Swift language mode [#RegionIsolation]
                        ╰─ note: returning 'inout sending' parameter '$0' risks concurrent access as caller assumes '$0' and result can be sent to different isolation domains
    """
  }
}
```

Binary Swift modules can only be read by the exact compiler version that produced them, so a
test that pins a compiler _and_ imports a module of the package under test must rebuild that
module with the pinned toolchain, via `building:`:

```swift
assertCompilation(
  compiler: .swiftly("main-snapshot-2026-06-24"),
  building: ["MyLibrary"]
) {
  """
  import MyLibrary
  useDeprecatedSymbol()
  """
}
```

Builds are incremental and cached per toolchain in `.build/diagnostics-snapshots`.

## Scoping configuration

A compiler and flags can be applied to an entire suite using the `.compilation` trait:

```swift
@Suite(.compilation(flags: [.languageMode(.v6)]))
struct FeatureTests {
  // ...
}
```

Or to any scope—including XCTest's `invokeTest`—using `withCompilationTesting`:

```swift
class FeatureTests: XCTestCase {
  override func invokeTest() {
    withCompilationTesting(compiler: .swiftly("6.2.0"), flags: [.languageMode(.v6)]) {
      super.invokeTest()
    }
  }
}
```

A compiler passed in a narrower scope overrides the ambient compiler, while flags accumulate:
ambient flags come first, and flags passed to `assertCompilation` itself come last. Because the
compiler treats the last occurrence of most options as authoritative, more specific flags win.

## Installation

You can add DiagnosticsSnapshots to an SPM package by adding it as a dependency:

```swift
.package(url: "https://github.com/pointfreeco/swift-diagnostics-snapshots", from: "0.1.0"),
```

And adding the product to any test target that needs it:

```swift
.product(name: "DiagnosticsSnapshots", package: "swift-diagnostics-snapshots"),
```

## License

This library is released under the MIT license. See [LICENSE](LICENSE) for details.
