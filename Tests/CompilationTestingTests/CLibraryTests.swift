import CompilationTesting
import Testing

extension BaseSuite {
  @Suite struct CLibraryTests {
    @Test func `import a C target`() async {
      await assertCompilation {
        """
        import CLibrary

        let size = tcl_size(width: 3, height: 4)
        let area: Int32 = tcl_area(size)
        """
      } diagnostics: {
        """
        import CLibrary
               ˄
               ╰─ error: no such module 'CLibrary'

        let size = tcl_size(width: 3, height: 4)
        let area: Int32 = tcl_area(size)
        """
      }
    }

    @Test func `import a Swift library that depends on a C target`() async {
      await assertCompilation {
        """
        import CLibraryWrapper

        let size = Size(width: 3, height: 4)
        let area: Int32 = size.area
        """
      } diagnostics: {
        """
        import CLibraryWrapper
               ˄
               ╰─ error: missing required module 'CLibrary'

        let size = Size(width: 3, height: 4)
        let area: Int32 = size.area
        """
      }
    }

    @Test func `diagnostics from a Swift library that depends on a C target`() async {
      await assertCompilation {
        """
        import CLibraryWrapper

        let size = Size(width: 3, height: 4)
        let value = area(of: size.rawValue)
        """
      } diagnostics: {
        """
        import CLibraryWrapper

        let size = Size(width: 3, height: 4)
        let value = area(of: size.rawValue)
                    ˄
                    ╰─ warning: 'area(of:)' is deprecated: renamed to 'Size.area' [#DeprecatedDeclaration]
                    ╰─ note: use 'Size.area' instead
                    ╰─ fix-it: Size.area
        """
      }
    }

    @Test func `C types used through a Swift library without importing the C module`() async {
      await assertCompilation {
        """
        import CLibraryWrapper

        let size = Size(width: 3, height: 4)
        let width: Int32 = size.rawValue.width
        """
      } diagnostics: {
        """
        import CLibraryWrapper
               ˄
               ╰─ error: missing required module 'CLibrary'

        let size = Size(width: 3, height: 4)
        let width: Int32 = size.rawValue.width
        """
      }
    }
  }
}
