#if os(macOS) || os(Linux) || os(Windows)
  import Foundation

  private final class BundleLocator {}

  /// Search path flags for the current test's build directory, so that compiled code can import
  /// the modules of the package under test.
  ///
  /// The build directory is located from the running test executable itself, and probes the
  /// layouts of SwiftPM's native build system ('debug/Modules'), the Swift Build system and
  /// Xcode ('Products/Debug' with loose '.swiftmodule's and 'PackageFrameworks'), on Apple
  /// platforms, Linux, and Windows.
  let testModuleSearchFlags: [SwiftFlag] = {
    var directories: [URL] = []
    func addCandidate(_ url: URL) {
      let url = url.resolvingSymlinksInPath()
      guard !directories.contains(where: { $0.path == url.path }) else { return }
      directories.append(url)
      if url.lastPathComponent == "PackageFrameworks" {
        addCandidate(url.deletingLastPathComponent())
      }
    }
    #if canImport(ObjectiveC)
      // NB: This library is linked into the running test bundle, which lives in the build's
      //     products directory.
      addCandidate(Bundle(for: BundleLocator.self).bundleURL.deletingLastPathComponent())
    #endif
    if let executable = CommandLine.arguments.first {
      addCandidate(URL(fileURLWithPath: executable).deletingLastPathComponent())
    }

    return directories.flatMap(searchFlags(forBuildDirectory:))
  }()

  private func searchFlags(forBuildDirectory directory: URL) -> [SwiftFlag] {
    let fileManager = FileManager.default
    let contents = (try? fileManager.contentsOfDirectory(atPath: directory.path)) ?? []
    var flags: [SwiftFlag] = []
    let modules = directory.appendingPathComponent("Modules")
    if fileManager.fileExists(atPath: modules.path) {
      flags.append(.importPath(modules))
    }
    if contents.contains(where: { $0.hasSuffix(".swiftmodule") }) {
      flags.append(.importPath(directory))
    }
    let packageFrameworks = directory.appendingPathComponent("PackageFrameworks")
    if fileManager.fileExists(atPath: packageFrameworks.path) {
      flags.append(.frameworkPath(packageFrameworks))
    }
    if contents.contains(where: { $0.hasSuffix(".framework") }) {
      flags.append(.frameworkPath(directory))
    }
    for item in contents.sorted() {
      let url = directory.appendingPathComponent(item)
      guard url.pathExtension.isEmpty || url.pathExtension == "exe"
      else { continue }
      var isDirectory: ObjCBool = false
      guard
        fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory),
        !isDirectory.boolValue,
        fileManager.isExecutableFile(atPath: url.path)
      else { continue }
      flags.append(
        .loadPluginExecutable(url, module: url.deletingPathExtension().lastPathComponent)
      )
    }
    return flags
  }
#endif
