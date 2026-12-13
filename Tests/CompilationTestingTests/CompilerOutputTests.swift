import CompilationTesting
import Testing

// These tests compile for explicit targets with a macOS SDK and read binaries with the
// toolchain's `llvm-objdump`, so they run on macOS hosts. The snapshots don't depend on the
// host's architecture or OS version.
extension BaseSuite {
  @Suite(.host(.macOS), .compilation(flags: [.optimize(.speed)], target: .macOS("26.0")))
  struct CompilerOutputTests {
    @Test func `optimized SIL of one function`() async {
      await assertCompilation(.sil(function: "add(_:_:)")) {
        """
        public func add(_ a: Int, _ b: Int) -> Int { a &+ b }
        """
      } output: {
        """
        sil @add(_:_:) : $@convention(thin) (Int, Int) -> Int {
        [global: ]
        // %0 "a"
        // %1 "b"
        bb0(%0 : $Int, %1 : $Int):
          debug_value %0, let, name "a", argno 1
          debug_value %1, let, name "b", argno 2
          %4 = struct_extract %0, #Int._value
          %5 = struct_extract %1, #Int._value
          %6 = integer_literal $Builtin.Int1, 0
          %7 = builtin "sadd_with_overflow_Int64"(%4, %5, %6) : $(Builtin.Int64, Builtin.Int1)
          %8 = tuple_extract %7, 0
          %9 = struct $Int (%8)
          return %9
        }
        """
      }
    }

    @Test func `raw SIL keeps what mandatory passes remove`() async {
      await assertCompilation(.sil(function: "add(_:_:)", raw: true), flags: [.optimize(.none)]) {
        """
        public func add(_ a: Int, _ b: Int) -> Int { a &+ b }
        """
      } output: {
        """
        sil [ossa] @add(_:_:) : $@convention(thin) (Int, Int) -> Int {
        // %0 "a"
        // %1 "b"
        bb0(%0 : $Int, %1 : $Int):
          debug_value %0, let, name "a", argno 1
          debug_value %1, let, name "b", argno 2
          %4 = alloc_stack $Int
          %5 = metatype $@thin Int.Type
          %6 = metatype $@thick Int.Type
          %7 = alloc_stack $Int
          store %0 to [trivial] %7
          %9 = alloc_stack $Int
          store %1 to [trivial] %9
          // function_ref static FixedWidthInteger.&+ infix(_:_:)
          %11 = function_ref @static FixedWidthInteger.&+ infix(_:_:) : $@convention(method) <τ_0_0 where τ_0_0 : FixedWidthInteger> (@in_guaranteed τ_0_0, @in_guaranteed τ_0_0, @thick τ_0_0.Type) -> @out τ_0_0
          %12 = apply %11<Int>(%4, %7, %9, %6) : $@convention(method) <τ_0_0 where τ_0_0 : FixedWidthInteger> (@in_guaranteed τ_0_0, @in_guaranteed τ_0_0, @thick τ_0_0.Type) -> @out τ_0_0
          dealloc_stack %9
          dealloc_stack %7
          %15 = load [trivial] %4
          dealloc_stack %4
          return %15
        }
        """
      }
    }

    @Test func `LLVM IR of one function`() async {
      await assertCompilation(.ir(function: "add(_:_:)")) {
        """
        public func add(_ a: Int, _ b: Int) -> Int { a &+ b }
        """
      } output: {
        """
        define swiftcc i64 @"add(_:_:)"(i64 %0, i64 %1) #0 {
        entry:
          %2 = add i64 %1, %0
          ret i64 %2
        }
        """
      }
    }

    @Test func `assembly names call targets`() async {
      await assertCompilation(.assembly(function: "greet(_:)")) {
        """
        public final class Box { var value = 0 }
        @inline(never) public func use(_ box: Box) { box.value += 1 }
        public func greet(_ box: Box) { use(box); use(box) }
        """
      } output: {
        """
          stp     x20, x19, [sp, #-0x20]!
          stp     x29, x30, [sp, #0x10]
          add     x29, sp, #0x10
          mov     x19, x0
          bl      use(_:)
          mov     x0, x19
          ldp     x29, x30, [sp, #0x10]
          ldp     x20, x19, [sp], #0x20
          b       use(_:)
        """
      }
    }

    @Test func `deployment target folds availability checks`() async {
      await assertCompilation(
        .assembly(function: "check()"),
        targets: [.macOS("13.0"), .macOS("14.0"), .macOS("26.0")]
      ) {
        """
        public func check() -> Int {
          if #available(macOS 15, *) { return 1 }
          return 0
        }
        """
      } output: {
        """
        ── arm64-apple-macos13.0, arm64-apple-macos14.0 ──
          stp     x29, x30, [sp, #-0x10]!
          mov     x29, sp
          mov     w0, #0xf ; =15
          mov     x1, #0x0 ; =0
          mov     x2, #0x0 ; =0
          bl      _stdlib_isOSVersionAtLeast(_:_:_:)
          and     x0, x0, #0x1
          ldp     x29, x30, [sp], #0x10
          ret
        ── arm64-apple-macos26.0 ──
          mov     w0, #0x1 ; =1
          ret
        """
      }
    }

    @Test func `architectures side by side`() async {
      await assertCompilation(
        .instructions(in: "sum(_:)"),
        targets: [.macOS("26.0"), .macOS("26.0", architecture: .x86_64)]
      ) {
        """
        public func sum(_ xs: [Int]) -> Int {
          var total = 0
          for x in xs { total &+= x }
          return total
        }
        """
      } output: {
        """
        ── arm64-apple-macos26.0 ──
        total: 42
        add.2d   7
        mov      6
        add      5
        movi.2d  4
        b.ne     2
        cmp      2
        ldp      2
        ldr      2
        ret      2
        subs     2
        addp.2d  1
        and      1
        b        1
        b.eq     1
        b.hs     1
        cbz      1
        fmov     1
        sub      1
        ── x86_64-apple-macos26.0 ──
        total: 37
        movq    4
        paddq   4
        xorl    4
        cmpq    3
        addq    2
        jmp     2
        jne     2
        movdqu  2
        popq    2
        pxor    2
        retq    2
        andq    1
        incq    1
        jae     1
        je      1
        nop     1
        pshufd  1
        pushq   1
        testq   1
        """
      }
    }

    @Test func `vectorized loop uses structured loads and stores`() async throws {
      let counts = try await compilerOutput(.instructions(in: "expand(_:into:)")) {
        """
        public func expand(
          _ source: Span<InlineArray<3, UInt8>>,
          into destination: inout MutableSpan<InlineArray<4, UInt8>>
        ) {
          for i in 0..<min(source.count, destination.count) {
            let s = source[i]
            destination[i] = [s[0], s[1], s[2], 0xFF]
          }
        }
        """
      }
      #expect(counts["ld3.16b"] > 0)
      #expect(counts["st4.16b"] > 0)
    }

    @Test func `object file symbols`() async {
      await assertCompilation(.symbols(.defined)) {
        """
        public struct Point { public var x, y: Int }
        public func origin() -> Point { Point(x: 0, y: 0) }
        """
      } output: {
        """
        Point.x.getter
        Point.x.modify
        Point.x.setter
        Point.y.getter
        Point.y.modify
        Point.y.setter
        nominal type descriptor for Point
        origin()
        property descriptor for Point.x
        property descriptor for Point.y
        type metadata accessor for Point
        type metadata for Point
        """
      }
      await assertCompilation(.symbols(.undefined)) {
        """
        public func describe(_ x: Int) -> String { "\\(x)" }
        """
      } output: {
        """
        dispatch thunk of CustomStringConvertible.description.getter
        protocol witness table for Int
        type metadata for Int
        """
      }
    }

    @Test func `export implementation emits no symbol`() async throws {
      let inlinable = try await compilerOutput(.symbols(.defined)) {
        """
        @inlinable public func twice<T: Numeric>(_ x: T) -> T { x + x }
        """
      }
      let exported = try await compilerOutput(.symbols(.defined)) {
        """
        @export(implementation) public func twice<T: Numeric>(_ x: T) -> T { x + x }
        """
      }
      #expect(inlinable.contains("twice<A>(_:)"))
      #expect(!exported.contains("twice<A>(_:)"))
    }

    @Test func `function and section sizes`() async throws {
      let code = """
        public func sum(_ xs: [Int]) -> Int { xs.reduce(0, &+) }
        """
      let speed = try await compilerOutput(.size(ofFunction: "sum(_:)")) { code }
      let size = try await compilerOutput(
        .size(ofFunction: "sum(_:)"),
        flags: [.optimize(.size)]
      ) { code }
      #expect(size < speed)
      let text = try await compilerOutput(.size(ofSection: "__text")) { code }
      #expect(text >= speed)
    }

    @Test func `executable sections`() async {
      await assertCompilation(
        .sections(["__text", "__cstring"], in: .executable),
        mode: .main
      ) {
        """
        print("Hello from a string too long to store inline")
        """
      } output: {
        """
        __text     224
        __cstring  45
        """
      }
    }

    @Test func `unknown function lists candidates`() async {
      await assertCompilation(.sil(function: "missing()")) {
        """
        public func present() {}
        """
      } output: {
        """
        Failed: No function in the SIL matches 'missing()'. Candidates:
          present()
        """
      }
    }
  }

  /// Expectations that differ by compiler version: `SIMD16`'s comparisons with a scalar
  /// compile lane by lane before Swift 6.5, and to one `cmeq` from 6.5 on.
  @Suite(.host(.macOS), .compilation(flags: [.optimize(.speed)], target: .macOS("26.0")))
  struct CompilerVersionTests {
    static let zeros = """
      public func zeros(_ v: SIMD16<UInt8>) -> SIMDMask<SIMD16<Int8>> { v .== 0 }
      """

    @Test(.swiftCompiler(below: "6.5"))
    func `scalar comparison is lane by lane before 6.5`() async throws {
      let counts = try await compilerOutput(.instructions(in: "zeros(_:)")) { Self.zeros }
      #expect(counts.total > 16)
    }

    @Test(.swiftCompiler(atLeast: "6.5"))
    func `scalar comparison is one instruction from 6.5`() async throws {
      let counts = try await compilerOutput(.instructions(in: "zeros(_:)")) { Self.zeros }
      #expect(counts["cmeq.16b"] == 1)
    }

    @Test(
      .swiftCompiler(below: "6.5"),
      .enabled("Needs a Swift 6.5 or newer toolchain installed") {
        await !Toolchain.installed(atLeast: "6.5").isEmpty
      }
    )
    func `toolchains side by side`() async throws {
      let newer = try #require(await Toolchain.installed(atLeast: "6.5").last).named(
        "6.5 or newer")
      let older = Toolchain.default.named("before 6.5")
      await assertCompilation(
        .assembly(function: "zeros(_:)"),
        toolchains: [older, newer]
      ) {
        Self.zeros
      } output: {
        """
        ── before 6.5 ──
          sub     sp, sp, #0x30
          mov     x8, #0x0 ; =0
          movi.2d v1, #0000000000000000
          mov     w9, #0xff ; =255
        L0:
          str     q0, [sp, #0x20]
          add     x10, sp, #0x20
          bfxil   x10, x8, #0, #4
          ldrb    w10, [x10]
          cbz     w10, <L1>
          str     q1, [sp, #0x10]
          add     x10, sp, #0x10
          bfxil   x10, x8, #0, #4
          strb    wzr, [x10]
          ldr     q1, [sp, #0x10]
          cmp     x8, #0xf
          b.ne    <L2>
          b       <L3>
        L1:
          str     q1, [sp]
          mov     x10, sp
          bfxil   x10, x8, #0, #4
          strb    w9, [x10]
          ldr     q1, [sp]
          cmp     x8, #0xf
          b.eq    <L3>
        L2:
          add     x8, x8, #0x1
          b       <L0>
        L3:
          mov.16b v0, v1
          add     sp, sp, #0x30
          ret
        ── 6.5 or newer ──
          cmeq.16b v0, v0, #0
          ret
        """
      }
    }

    @Test func `compiler versions parse and compare`() {
      #expect(
        CompilerVersion(parsing: "Apple Swift version 6.4.4 (swiftlang-6.4.4.3.6 clang-2100)")
          == "6.4.4"
      )
      let development = CompilerVersion(parsing: "Swift version 6.5-dev (LLVM …)")
      #expect(development?.isDevelopment == true)
      #expect(development.map { $0 >= "6.5" && $0 < "6.5.1" } == true)
      #expect(CompilerVersion("6.4") < "6.4.4")
    }
  }
}
