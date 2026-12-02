import Foundation

var moduleSearchFlags: [SwiftFlag] {
  get throws {
    var flags: [SwiftFlag] = []

    // System modules and frameworks (e.g. XCTest)
    let environment = ProcessInfo.processInfo.environment
    for path in environment["DYLD_LIBRARY_PATH"]?.split(separator: ":") ?? [] {
      flags.append(.importPath(URL(fileURLWithPath: String(path))))
    }
    for path in environment["DYLD_FRAMEWORK_PATH"]?.split(separator: ":") ?? [] {
      let url = URL(fileURLWithPath: String(path))
      guard containsFrameworkModules(url)
      else { continue }
      flags.append(.frameworkPath(url))
    }

    var directories: [URL] = []
    func addCandidate(_ url: URL) {
      let url = url.resolvingSymlinksInPath()
      guard !directories.contains(where: { $0.path == url.path })
      else { return }
      directories.append(url)
      // TODO: figure out what causes this one
      if url.lastPathComponent == "PackageFrameworks" {
        addCandidate(url.deletingLastPathComponent())
      }
    }
    #if canImport(ObjectiveC)
      final class BundleLocator {}
      addCandidate(Bundle(for: BundleLocator.self).bundleURL.deletingLastPathComponent())
    #else
      guard let executable = CommandLine.arguments.first
      else {
        struct ExecutableNotFound: Error {}
        throw ExecutableNotFound()
      }
      addCandidate(URL(fileURLWithPath: executable).deletingLastPathComponent())

    #endif
    flags.append(contentsOf: directories.flatMap(searchFlags(forBuildDirectory:)))
    return flags
  }
}

private func searchFlags(forBuildDirectory directory: URL) -> [SwiftFlag] {
  let fileManager = FileManager.default
  let contents = (try? fileManager.contentsOfDirectory(atPath: directory.path)) ?? []
  var flags: [SwiftFlag] = []

  // Modern build system:
  // • Swift modules
  flags.append(.importPath(directory))
  // • Dynamic libraries
  flags.append(.frameworkPath(directory.appendingPathComponent("PackageFrameworks")))
  flags.append(.frameworkPath(directory))
  // • C libraries
  let intermediates =
    directory
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .appendingPathComponent("Intermediates.noindex")
  let generatedModuleMaps: URL?
  if let dash = directory.lastPathComponent.firstIndex(of: "-"),
    let suffix = Optional(directory.lastPathComponent[dash...]),
    let possibleGeneratedModuleMaps = Optional(
      intermediates.appendingPathComponent("GeneratedModuleMaps\(suffix)")
    ),
    fileManager.fileExists(atPath: possibleGeneratedModuleMaps.path)
  {
    generatedModuleMaps = possibleGeneratedModuleMaps
  } else if let possibleGeneratedModuleMaps = Optional(intermediates.appendingPathComponent("GeneratedModuleMaps")),
    fileManager.fileExists(atPath: possibleGeneratedModuleMaps.path)
  {
    generatedModuleMaps = possibleGeneratedModuleMaps
  } else {
    generatedModuleMaps = nil
  }
  if let generatedModuleMaps {
    let moduleMaps = (try? fileManager.contentsOfDirectory(atPath: generatedModuleMaps.path)) ?? []
    for item in moduleMaps.sorted() where item.hasSuffix(".modulemap") {
      flags += clangFlags(forModuleMap: generatedModuleMaps.appendingPathComponent(item))
    }
  }

  // Legacy build system:
  // • Swift modules and dynamic libraries
  flags.append(.importPath(directory.appendingPathComponent("Modules")))
  // • C libraries
  for item in contents.sorted() where item.hasSuffix(".build") {
    let moduleMap =
      directory
      .appendingPathComponent(item)
      .appendingPathComponent("module.modulemap")
    flags += clangFlags(forModuleMap: moduleMap)
  }

  // Both build systems:
  // • Macro plugin executables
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
    var module = url.deletingPathExtension().lastPathComponent
    if module.hasSuffix("-tool") {
      module.removeLast("-tool".count)
    }
    flags.append(.loadPluginExecutable(url, module: module))
  }
  return flags
}

private func containsFrameworkModules(_ directory: URL) -> Bool {
  let fileManager = FileManager.default
  let contents = (try? fileManager.contentsOfDirectory(atPath: directory.path)) ?? []
  return contents.contains { item in
    item.hasSuffix(".framework")
      && fileManager.fileExists(
        atPath: directory.appendingPathComponent(item).appendingPathComponent("Modules").path
      )
  }
}

private func clangFlags(forModuleMap url: URL) -> [SwiftFlag] {
  guard
    let contents = try? String(contentsOf: url, encoding: .utf8),
    !contents.contains("-Swift.h\"")
  else { return [] }
  var flags: [SwiftFlag] = [.moduleMap(url)]
  for line in contents.split(separator: "\n") {
    let line = line.trimmingCharacters(in: .whitespaces)
    if line.hasPrefix("umbrella header "), let path = unquotedPath(in: line) {
      flags.append(.headerSearchPath(URL(fileURLWithPath: path).deletingLastPathComponent()))
    } else if line.hasPrefix("umbrella "), let path = unquotedPath(in: line) {
      flags.append(.headerSearchPath(URL(fileURLWithPath: path)))
    }
  }
  return flags
}

private func unquotedPath(in line: String) -> String? {
  guard
    let start = line.firstIndex(of: "\"")
  else { return nil }
  return String(line[line.index(after: start)...line.index(before: line.endIndex)])
}
