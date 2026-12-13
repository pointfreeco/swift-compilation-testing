import CompilationTesting
import Testing

// Assertions against the package's own code: the `CodegenFixtures` module and the `CodegenTool`
// executable, built in release in `.build/compilation-testing`. Modules are built for the host,
// so outputs that show machine code are limited to the host they were recorded on.
extension BaseSuite {
  @Suite(.host(.macOS))
  struct PackageModuleTests {
    @Test func `public API a module exports`() async {
      await assertCompilation(.symbols(.defined), of: .module("CodegenFixtures")) {
        """
        Checksum.init()
        Checksum.update(_:)
        Checksum.value.getter
        nominal type descriptor for Checksum
        property descriptor for Checksum.value
        sum(_:)
        twice<A>(_:)
        type metadata accessor for Checksum
        type metadata for Checksum
        variable initialization expression of Checksum.value
        """
      }
    }

    @Test func `public method's SIL`() async {
      await assertCompilation(.sil(function: "Checksum.update(_:)"), of: .module("CodegenFixtures"))
      {
        """
        sil @Checksum.update(_:) : $@convention(method) (@guaranteed Array<UInt8>, @inout Checksum) -> () {
        [%0: noescape **, read s0.s0.s0.c*.i*.s0.v**]
        [%1: read s0.v**, write v**]
        [global: ]
        // %0 "bytes"
        // %1 "self"
        bb0(%0 : $Array<UInt8>, %1 : $*Checksum):
          debug_value %0, let, name "bytes", argno 1
          debug_value %1, var, name "self", argno 2, expr op_deref
          %4 = struct_element_addr %1, #Checksum.value
          %5 = load %4
          // function_ref fold(_:into:)
          %6 = function_ref @fold(_:into:) : $@convention(thin) (@guaranteed Array<UInt8>, UInt32) -> UInt32
          %7 = apply %6(%0, %5) : $@convention(thin) (@guaranteed Array<UInt8>, UInt32) -> UInt32
          %8 = struct $Checksum (%7)
          store %8 to %1
          %10 = tuple ()
          return %10
        }
        """
      }
    }

    @Test func `internal function's assembly`() async {
      await assertCompilation(
        .assembly(function: "fold(_:into:)").onHost(.macOS(.arm64)),
        of: .module("CodegenFixtures")
      ) {
        """
          ldr     x8, [x0, #0x10]
          cbz     x8, <L1>
          add     x9, x0, #0x20
        L0:
          ldrb    w10, [x9], #0x1
          sub     w10, w10, w1
          add     w1, w10, w1, lsl #5
          subs    x8, x8, #0x1
          b.ne    <L0>
        L1:
          mov     x0, x1
          ret
        """
      }
    }

    @Test(.host(.arm64))
    func `public loop vectorizes`() async throws {
      let counts = try await compilerOutput(
        .instructions(in: "sum(_:)"),
        of: .module("CodegenFixtures")
      )
      #expect(counts["add.2d"] > 0)
    }

    @Test func `module built for each architecture`() async {
      await assertCompilation(
        .instructions(in: "fold(_:into:)"),
        of: .module("CodegenFixtures"),
        targets: ["arm64-apple-macosx13.0", "x86_64-apple-macosx13.0"]
      ) {
        """
        ── arm64-apple-macosx13.0 ──
        total: 10
        add   2
        b.ne  1
        cbz   1
        ldr   1
        ldrb  1
        mov   1
        ret   1
        sub   1
        subs  1
        ── x86_64-apple-macosx13.0 ──
        total: 59
        movl    9
        addl    5
        movzbl  5
        shll    5
        subl    5
        addq    3
        cmpq    3
        xorl    3
        je      2
        jne     2
        movq    2
        nopw    2
        popq    2
        retq    2
        testq   2
        andl    1
        andq    1
        incq    1
        jae     1
        jmp     1
        nopl    1
        pushq   1
        """
      }
    }

    @Test func `client code inlines public API`() async {
      await assertCompilation(
        .assembly(function: "client()").onHost(.macOS(.arm64)),
        flags: [.optimize(.speed)],
        packageBuild: .release
      ) {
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
    }

    @Test func `library functions in an executable`() async {
      await assertCompilation(
        .functions(module: "CodegenFixtures", in: .executable),
        of: .product("CodegenTool")
      ) {
        """
        Checksum.init()
        Checksum.update(_:)
        Checksum.value.getter
        fold(_:into:)
        sum(_:)
        twice<A>(_:)
        type metadata accessor for Checksum
        variable initialization expression of Checksum.value
        """
      }
    }

    @Test func `module-qualified function in an executable`() async {
      await assertCompilation(
        .assembly(function: "CodegenFixtures.fold(_:into:)", in: .executable)
          .onHost(.macOS(.arm64)),
        of: .product("CodegenTool")
      ) {
        """
          ldr     x8, [x0, #0x10]
          cbz     x8, <L1>
          add     x9, x0, #0x20
        L0:
          ldrb    w10, [x9], #0x1
          sub     w10, w10, w1
          add     w1, w10, w1, lsl #5
          subs    x8, x8, #0x1
          b.ne    <L0>
        L1:
          mov     x0, x1
          ret
        """
      }
    }

    @Test func `executable size budget`() async throws {
      let module = try await compilerOutput(
        .size(ofModule: "CodegenFixtures", in: .executable),
        of: .product("CodegenTool")
      )
      let text = try await compilerOutput(
        .size(ofSection: "__text", in: .executable),
        of: .product("CodegenTool")
      )
      #expect(module > 0)
      #expect(module < text)

      let largest = try await compilerOutput(
        .largestFunctions(3, in: .executable),
        of: .product("CodegenTool")
      )
      #expect(largest.split(separator: "\n").count == 3)
    }

    @Test func `products only have binary outputs`() async {
      await assertCompilation(.sil(), of: .product("CodegenTool")) {
        """
        Failed: A product is a linked binary, so only binary outputs apply. Read SIL from its module with .module(_:).
        """
      }
    }

    @Test func `outputs for other hosts are skipped`() async {
      // Not compiled or recorded on this host: no snapshot is written.
      await assertCompilation(.sil(function: "f()").onHost(.windows)) {
        """
        public func f() {}
        """
      }
      #expect(HostPlatform.current.isCurrent)
      #expect(!HostPlatform.windows.isCurrent)
    }
  }
}
