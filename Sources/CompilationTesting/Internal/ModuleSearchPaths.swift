import Foundation

private final class BundleLocator {}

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
  for item in contents.sorted() where item.hasSuffix(".build") {
    let moduleMap = directory
      .appendingPathComponent(item)
      .appendingPathComponent("module.modulemap")
    flags += clangFlags(forModuleMap: moduleMap)
  }
  let generatedModuleMaps = directory
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .appendingPathComponent("Intermediates.noindex")
    .appendingPathComponent("GeneratedModuleMaps")
  let moduleMaps = (try? fileManager.contentsOfDirectory(atPath: generatedModuleMaps.path)) ?? []
  for item in moduleMaps.sorted() where item.hasSuffix(".modulemap") {
    flags += clangFlags(forModuleMap: generatedModuleMaps.appendingPathComponent(item))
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

private func clangFlags(forModuleMap url: URL) -> [SwiftFlag] {
  guard
    let contents = try? String(contentsOf: url, encoding: .utf8),
    !contents.contains("-Swift.h\"")
  else { return [] }
  var flags: [SwiftFlag] = [.moduleMap(url)]
  for line in contents.split(separator: "\n") {
    let line = line.trimmingCharacters(in: .whitespaces)
    let headerSearchPath: URL?
    if line.hasPrefix("umbrella header "), let path = quotedPath(in: line) {
      headerSearchPath = URL(fileURLWithPath: path).deletingLastPathComponent()
    } else if line.hasPrefix("umbrella "), let path = quotedPath(in: line) {
      headerSearchPath = URL(fileURLWithPath: path)
    } else {
      headerSearchPath = nil
    }
    if let headerSearchPath {
      flags.append(.headerSearchPath(headerSearchPath))
    }
  }
  return flags
}

private func quotedPath(in line: String) -> String? {
  guard
    let start = line.firstIndex(of: "\""),
    let end = line[line.index(after: start)...].firstIndex(of: "\"")
  else { return nil }
  return String(line[line.index(after: start)..<end])
}
