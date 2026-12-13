# Testing compiler output beyond diagnostics (proof of concept)

Status: proof of concept on the `compiler-output-poc` branch. The goal is to show the approach works,
not to settle the API.

## Hypothesis

`assertCompilation` already does two things that aren't specific to diagnostics: it compiles Swift
code with the package's modules importable, and it snapshots a string inline. If we split the
diagnostics-specific part, "what to read from the compiler and how to render it", from the rest, the same
machinery can cover anything the compiler produces:

- **Representations**: raw and canonical SIL, LLVM IR, assembly.
- **Binaries**: object files and linked executables, meaning sections and their sizes, defined and undefined
  symbols, function sizes, and the instructions a function uses.

These outputs only matter if they describe the package's real code. Snippets are useful for exploring,
but a library's guarantees are about its public API, its internal hot paths, and the executables built
from it. So the library must also compile the package's own modules and products exactly as SwiftPM
builds them.

Code generation depends on the compiler, the architecture, and the OS and its deployment version, far
more than diagnostics do. So the library also needs ways to say what code is compiled for and with,
to restrict assertions to the hosts where they're meaningful, and to keep expectations that differ along
those axes readable.

## What the proof of concept adds

### Outputs: a strategy type, like SnapshotTesting's `Snapshotting`

```swift
public struct CompilerOutput<Value: Sendable> {
  var artifact: CompilerArtifact.Kind  // .rawSIL, .sil, .ir, .assembly, .object, .executable
  var read: (CompilerArtifact) async throws -> Value
  func map<T>(_:) -> CompilerOutput<T>
  func onHost(_: HostPlatform...) -> Self
}
```

Built-in outputs:

| Output | Value | Reads |
|---|---|---|
| `.sil(function:raw:)` | `String` | one function's SIL (or all), use-comments stripped, demangled |
| `.ir(function:)` | `String` | one function's LLVM IR (or all), demangled |
| `.assembly(function:in:)` | `String` | a function's machine code from the object or executable; addresses replaced by relocation targets and labels, demangled |
| `.instructions(in:in:)` | `InstructionCounts` | a mnemonic histogram of the same disassembly |
| `.sections(_:in:)` | `String` | section names and sizes |
| `.symbols(.defined / .undefined, in:)` | `String` | exported symbols (global or weak, not hidden), or the symbols a binary needs |
| `.functions(module:in:)` | `String` | every function in a binary, optionally only one module's |
| `.largestFunctions(_:module:in:)` | `String` | the largest functions with their sizes |
| `.size(ofFunction:in:)`, `.size(ofSection:in:)`, `.size(ofModule:in:)` | `Int` | bytes of machine code |

Functions are chosen by simplified demangled name (`sum(_:)`, `Checksum.update(_:)`), or by module
plus name (`MyLibrary.fold(_:into:)`) in an executable that links several modules. An unknown or
ambiguous name fails and lists the candidates. In a large binary, it lists those with a similar name.

`CompilerArtifact` is public (the emitted file, its toolchain and target, plus `demangle` and `objdump`
helpers), so a project can write its own output without changes to the library.

### What gets compiled

1. **Snippets**, as before: `assertCompilation(output, …) { code } output: { snapshot }`.
2. **Snippets against the package as it ships**: `packageBuild: .release` compiles the snippet against the
   package's modules built in release, not the test build. Code that calls public API then sees the same
   cross-module inlining and specialization a client gets:

   ```swift
   await assertCompilation(.assembly(function: "client()"), flags: [.optimize(.speed)], packageBuild: .release) {
     """
     import CodegenFixtures

     public func client() -> Int { twice(21) + thrice(1) }
     """
   } output: {
     """
       mov     w0, #0x2d ; =45
       ret
     """
   }
   ```

3. **A module of the package**: `of: .module("MyLibrary")`. This covers public and internal functions'
   SIL, IR, and assembly, plus the module's exported symbols:

   ```swift
   await assertCompilation(
     .assembly(function: "fold(_:into:)").onHost(.macOS(.arm64)),
     of: .module("CodegenFixtures")
   ) {
     """
       ldr     x8, [x0, #0x10]
       cbz     x8, <L1>
       …
     """
   }
   ```

4. **An executable product**: `of: .product("my-tool")`. This covers binary outputs read from the linked
   release executable: which library functions survive, the largest functions, a module's share of
   `__text`, and a module-qualified function's assembly.

#### How modules are compiled

The package is built with `swift build --configuration release --verbose` into a scratch directory of
its own, `.build/compilation-testing/<configuration>-<toolchain>-<target>`, so the test build is left
alone and later runs are incremental. Each module's exact `swiftc` command is captured from the build log
and saved, because SwiftPM only prints it when it compiles the module. To read an artifact, the library
replays the command with its outputs replaced: `-emit-sil`, `-emit-ir`, `-S`, or `-c`, a single output
from whole-module optimization, and no debug info for text outputs. The module is therefore compiled with
its real sources, settings, defines, language mode, and dependencies (built in the same configuration),
and each artifact is compiled once per test process. Snippets with `packageBuild:` reuse the search
paths, SDK, target, and plugins from the commands of the modules they import.

### Two ways to assert

- **Snapshots** (`assertCompilation`), inline. Use them for small, deliberate examples and for comparing
  targets or toolchains.
- **Predicates** (`compilerOutput`), returning the value for `#expect`. Use them for gates that must hold as
  the compiler changes: a loop uses vector instructions, a module's code stays under a size budget, a
  symbol is not exported.

### Compiling across architectures, OSes, and compilers

- `CompilationTarget` covers a triple plus an SDK: `.macOS("13.0")`, `.macOS("26.0", architecture: .x86_64)`,
  `.iOS("17.0", simulator: true)`, or a triple literal. Snippets get `-target`/`-sdk`. Modules and
  products are built with `--triple`, so a module can be compared across architectures from one host.
- `Toolchain` is a `swiftc` plus a label: `.default`, `Toolchain.installed("org.swift.…")`,
  `Toolchain.installed(atLeast: "6.5")`, or a path. Each toolchain uses its own `swift-demangle` and
  `llvm-objdump`, and builds the package in its own scratch directory.
- `CompilerVersion` handles parsing and comparison, and `6.5-dev` counts as 6.5.
- `.compilation(target:toolchain:)` and `withCompilationTesting` set both for a suite. The diagnostics
  assertion respects them too.
- **Matrix snapshots**: `targets:` and `toolchains:` compile every combination concurrently. Combinations
  with identical output share a heading, so the snapshot shows only where they differ.

### Limiting assertions to hosts

Machine code from a module depends on the host it was built for, and binary outputs need tools some
hosts' toolchains lack, so assertions need to say where they apply:

- `HostPlatform` describes an OS, an architecture, or both: `.macOS`, `.arm64`, `.macOS(.arm64)`, `.linux(.x86_64)`.
- `@Test(.host(.macOS(.arm64)))` and `@Suite(.host(.macOS))` disable whole tests elsewhere.
- `output.onHost(.macOS(.arm64))` limits a single output. On other hosts, `assertCompilation` skips that
  assertion and leaves its snapshot alone, so one test can hold snapshots recorded on different hosts.
  `compilerOutput` has no value to return there, so it cancels the test with `Test.cancel`.
- `.swiftCompiler(atLeast:below:)` disables a test by compiler version, for expectations that change at a known
  release.

## What the tests demonstrate

The tests are in `Tests/CompilationTestingTests/CompilerOutputTests.swift` and `PackageModuleTests.swift`.
The fixtures are `Tests/CodegenFixtures` (a library) and `Tests/CodegenTool` (an executable using it).

| Test | Shows |
|---|---|
| optimized SIL / raw SIL / LLVM IR | text representations of a snippet, one function at a time |
| assembly names call targets | relocations rendered as `bl use(_:)` / tail `b use(_:)`, no raw addresses |
| deployment target folds availability checks | OS version as an axis: macOS 13 and 14 share a heading; 26 folds the check to a constant |
| architectures side by side | arm64 versus x86_64 instruction histograms of a snippet |
| vectorized loop uses structured loads and stores | an `ld3`/`st4` gate as a predicate |
| `@export(implementation)` emits no symbol | the body is still emitted, but as a weak hidden symbol, so "defined" has to mean exported |
| scalar comparison before/from 6.5, toolchains side by side | version-gated predicates and a toolchain matrix: `SIMD16 .== 0` is 30 instructions on 6.4.4 and one `cmeq.16b` on 6.5 |
| public API a module exports | the module's exported symbols. `thrice` (`@export(implementation)`) and the internal `fold` aren't among them |
| public method's SIL | `Checksum.update(_:)` from the release module, calling the out-of-line internal `fold` |
| internal function's assembly | an internal function's machine code, limited to arm64 macOS with `onHost` |
| public loop vectorizes | a predicate on a module's function, limited with `.host(.arm64)` |
| module built for each architecture | the same internal function built for arm64 and x86_64 (10 instructions versus 59, unrolled) |
| client code inlines public API | a snippet against the release package: `twice(21) + thrice(1)` folds to `mov w0, #45` |
| library functions in an executable, module-qualified function | which of the library's functions are linked into the tool, and one of them disassembled from the executable |
| executable size budget | a module's share of the executable's `__text`, plus the largest functions |
| outputs for other hosts are skipped | an output limited to Windows is neither compiled nor recorded on macOS |

## Goals beyond this proof of concept

- **Loops**: find a function's loops from its control-flow graph (natural loops by dominators, including
  irreducible ones and jump tables). Report each loop's instruction mix and a verdict: 128-bit vector,
  64-bit vector, or scalar, plus lane-by-lane shuffles and calls. Then express "this loop uses
  `ld3.16b`/`st4.16b`" or "no lane inserts" as predicates on one loop, not the whole function.
- **Calls, branches, and memory access**: list a function's call sites (direct, indirect, tail, jump
  tables), its conditional branches, and loads whose address depends on data. Use these for gates like
  "calls no `swift_retain`", "no table-indexed loads" (a constant-time requirement), and "no
  data-dependent branches".
- **Optimization remarks**: what the optimizer vectorized, inlined, or specialized, and why it didn't,
  read from the compiler's optimization records. (`-Rpass=` printed nothing with Swift 6.4.4 in a probe,
  so the diagnostics path can't pick these up for free.)
- **SIL pass history**: which pass introduced or removed an instruction in a function, for regressions
  such as a `release_value` that stops being eliminated.
- **Throughput estimates** for a loop's machine code on a given CPU model, as a lower bound.
- **Declarative codegen gates**: a package's machine-code requirements kept as an ordinary Swift Testing
  suite of predicates, run in CI with everything else.
- **A toolchain registry**, so CI and developers name the toolchains a suite compares in the same way.

Dynamic measurements of running programs (counters, profiles, allocations) are out of scope. They
belong in a benchmark harness, not a compilation test.

## Limitations found

- **First builds cost time.** Asserting on a module or product builds the package in release, for
  each toolchain and target used. Later runs only rebuild what changed: about 3 seconds for this
  package's whole suite when warm.
- **Captured commands depend on the build log's format.** Swift Build's (`builtin-Swift-Compilation -- swiftc …`)
  is what the package build uses and is tested. The parser also accepts bare `swiftc …` lines, as the
  native build system prints them, but that path is untested. A scratch directory from before
  commands were saved needs deleting once, and the error says so.
- **Binary outputs are macOS-first.** They need `llvm-objdump`. Xcode and swift.org macOS toolchains ship
  it; Linux toolchains may not, and GNU `objdump`'s format isn't parsed. The parsers handle Mach-O and
  attempt ELF, and the tests limit themselves to macOS with `.host(.macOS)`.
- **The optimizer may remove internal functions.** Whole-module optimization inlines and deletes internal
  functions it can. Asserting on one needs it to survive (`@inline(never)`, or enough callers). The
  candidates in the error show what did.
- **Snapshot stability.** Full assembly or SIL snapshots change with compiler releases, which is the point
  for a matrix but noisy for gates; use predicates for gates.
- **Cross-OS beyond Apple platforms** needs a Swift SDK for that OS (`CompilationTarget.linux(sdk:)` takes
  one but isn't tested).
- `-dev` compilers compare as their release.

## Open questions

- Should package subjects share the `assertCompilation` name (`of: .module(…)`), or get their own?
- Should per-matrix-cell snapshots be one inline snapshot with headings (as here), or one per cell?
- Should module builds also be possible in the test build's own configuration, to skip the release build
  when only SIL shapes matter?
