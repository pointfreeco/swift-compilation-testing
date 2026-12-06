import CompilationTesting
import Testing

extension BaseSuite {
  @Suite struct SystemLibraryTests {
    @Test func `import a system library target`() async {
      await assertCompilation {
        """
        import SystemLibrary

        let version = tsl_version(major: 1, minor: 2)
        let number: Int32 = tsl_version_number(version)
        """
      } diagnostics: {
        ""
      }
    }

    @Test func `import a Swift library that depends on a system library target`() async {
      await assertCompilation {
        """
        import SystemLibraryWrapper

        let version = Version(major: 1, minor: 2)
        let number: Int32 = version.number
        """
      } diagnostics: {
        ""
      }
    }

    @Test func `diagnostics from a Swift library that depends on a system library target`() async {
      await assertCompilation {
        """
        import SystemLibraryWrapper

        let version = Version(major: 1, minor: 2)
        let value = number(of: version.rawValue)
        """
      } diagnostics: {
        """
        import SystemLibraryWrapper

        let version = Version(major: 1, minor: 2)
        let value = number(of: version.rawValue)
                    ˄
                    ╰─ warning: 'number(of:)' is deprecated: renamed to 'Version.number' [#DeprecatedDeclaration]
                    ╰─ note: use 'Version.number' instead
                    ╰─ fix-it: Version.number
        """
      }
    }

    @Test func `import a C target with a custom module map`() async {
      await assertCompilation {
        """
        import CustomModuleMapLibrary

        let point = tcm_point(x: 3, y: -4)
        let length: Int32 = tcm_manhattan_length(point)
        """
      } diagnostics: {
        ""
      }
    }
  }
}
