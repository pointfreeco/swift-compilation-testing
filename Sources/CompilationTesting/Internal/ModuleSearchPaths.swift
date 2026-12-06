import Foundation

let moduleSearchFlags = Result<[SwiftFlag], any Error> {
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

private func searchFlags(forBuildDirectory directory: URL) -> [SwiftFlag] {
  let fileManager = FileManager.default
  let contents = (try? fileManager.contentsOfDirectory(atPath: directory.path)) ?? []
  var flags: [SwiftFlag] = []
  var moduleMaps = ModuleMaps()

  // Modern build system:
  // • Swift modules
  flags.append(.importPath(directory))
  // • Dynamic libraries
  flags.append(.frameworkPath(directory.appendingPathComponent("PackageFrameworks")))
  flags.append(.frameworkPath(directory))
  // • C libraries
  let buildRoot = directory.deletingLastPathComponent().deletingLastPathComponent()
  let intermediates = buildRoot.appendingPathComponent("Intermediates.noindex")
  let suffix = directory.lastPathComponent.firstIndex(of: "-").map {
    directory.lastPathComponent[$0...]
  }
  let generatedModuleMaps = [suffix.map { "GeneratedModuleMaps\($0)" }, "GeneratedModuleMaps"]
    .compactMap { $0 }
    .map { intermediates.appendingPathComponent($0) }
    .first { fileManager.fileExists(atPath: $0.path) }
  if let generatedModuleMaps {
    let items = (try? fileManager.contentsOfDirectory(atPath: generatedModuleMaps.path)) ?? []
    for item in items.sorted() where item.hasSuffix(".modulemap") {
      flags += moduleMaps.flags(for: generatedModuleMaps.appendingPathComponent(item))
    }
  }
  // System libraries and C libraries with custom module maps
  // • SwiftPM
  let scratchDirectory = intermediates.deletingLastPathComponent().deletingLastPathComponent()
  for moduleMap in recordedModuleMaps(in: scratchDirectory.appendingPathComponent("manifest.pif")) {
    flags += moduleMaps.flags(for: moduleMap)
  }
  // • Xcode, which caches every version of every target, and so the newest are preferred
  let pifCache = intermediates.appendingPathComponent("XCBuildData/PIFCache/target")
  let cachedTargets =
    (try? fileManager.contentsOfDirectory(
      at: pifCache,
      includingPropertiesForKeys: [.contentModificationDateKey]
    )) ?? []
  func modificationDate(_ url: URL) -> Date {
    (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
      ?? .distantPast
  }
  for cachedTarget in cachedTargets.sorted(by: { modificationDate($0) > modificationDate($1) }) {
    for moduleMap in recordedModuleMaps(in: cachedTarget) {
      flags += moduleMaps.flags(for: moduleMap)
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
    flags += moduleMaps.flags(for: moduleMap)
  }
  // • System libraries, and C libraries with custom module maps
  let manifest = buildRoot.appendingPathComponent("\(directory.lastPathComponent).yaml")
  for moduleMap in recordedModuleMaps(in: manifest) {
    flags += moduleMaps.flags(for: moduleMap)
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

private func recordedModuleMaps(in url: URL) -> [URL] {
  guard let contents = try? String(contentsOf: url, encoding: .utf8)
  else { return [] }
  var paths: [String] = []
  for argument in contents.components(separatedBy: "-fmodule-map-file=").dropFirst() {
    var isEscaped = false
    let literal = argument.prefix { character in
      defer { isEscaped = !isEscaped && character == "\\" }
      return isEscaped || (character != "\"" && !character.isNewline)
    }
    guard
      let path = try? JSONDecoder().decode(String.self, from: Data("\"\(literal)\"".utf8)),
      !paths.contains(path),
      FileManager.default.fileExists(atPath: path)
    else { continue }
    paths.append(path)
  }
  return paths.map { URL(fileURLWithPath: $0) }
}

private struct ModuleMaps {
  private var modules: Set<String> = []

  mutating func flags(for url: URL) -> [SwiftFlag] {
    guard
      let contents = try? String(contentsOf: url, encoding: .utf8),
      !contents.contains("-Swift.h\"")
    else { return [] }
    var flags: [SwiftFlag] = [.moduleMap(url)]
    var modules: Set<String> = []
    var depth = 0
    for line in contents.split(separator: "\n") {
      let line = line.trimmingCharacters(in: .whitespaces)
      if depth == 0 {
        let words = line.split(whereSeparator: { " {[".contains($0) })
        if let keyword = words.firstIndex(of: "module"), words.count > keyword + 1 {
          modules.insert(words[keyword + 1].trimmingCharacters(in: ["\""]))
        }
      }
      depth += line.filter { $0 == "{" }.count - line.filter { $0 == "}" }.count
      let directory: URL
      if line.hasPrefix("umbrella header "), let path = quotedPath(in: line) {
        directory = URL(fileURLWithPath: path, relativeTo: url).deletingLastPathComponent()
      } else if line.hasPrefix("umbrella "), let path = quotedPath(in: line) {
        directory = URL(fileURLWithPath: path, relativeTo: url)
      } else {
        continue
      }
      flags.append(.headerSearchPath(directory.standardizedFileURL))
    }
    guard self.modules.isDisjoint(with: modules)
    else { return [] }
    self.modules.formUnion(modules)
    return flags
  }

  private func quotedPath(in line: String) -> String? {
    let components = line.split(separator: "\"", omittingEmptySubsequences: false)
    return components.count > 2 ? String(components[1]) : nil
  }
}
