import Foundation

/// A strategy for turning compiled code into a value to assert on: a function's SIL, LLVM IR,
/// or assembly, the sections or symbols of an object file, the instructions a function uses, or
/// its size.
///
/// Outputs are used with ``assertCompilation(_:mode:imports:flags:targets:toolchains:packageBuild:message:record:of:output:fileID:file:function:line:column:)``,
/// which snapshots them inline, and with
/// ``compilerOutput(_:mode:imports:flags:target:toolchain:packageBuild:file:of:)``, which returns
/// them for use with `#expect`. Both also compile the package's own modules and products, given a
/// ``PackageSubject``:
///
/// ```swift
/// let counts = try await compilerOutput(.instructions(in: "sum(_:)"), flags: [.optimize(.speed)]) {
///   """
///   public func sum(_ xs: [Int]) -> Int { xs.reduce(0, &+) }
///   """
/// }
/// #expect(counts["add.2d"] > 0)
/// ```
///
/// Functions are chosen by their simplified demangled names, _e.g._ `sum(_:)` or `Foo.bar()`,
/// or by their mangled names.
///
/// New outputs can be built from any ``CompilerArtifact``, or by transforming an existing output
/// with ``map(_:)``.
public struct CompilerOutput<Value: Sendable>: Sendable {
  /// The kind of file the compiler emits for this output.
  public var artifact: CompilerArtifact.Kind

  /// Reads the emitted file into a value.
  public var read: @Sendable (CompilerArtifact) async throws -> Value

  /// The hosts the output applies to, or empty for every host.
  var hosts: [HostPlatform] = []

  public init(
    artifact: CompilerArtifact.Kind,
    read: @escaping @Sendable (CompilerArtifact) async throws -> Value
  ) {
    self.artifact = artifact
    self.read = read
  }

  /// Transforms this output's value.
  public func map<NewValue>(
    _ transform: @escaping @Sendable (Value) throws -> NewValue
  ) -> CompilerOutput<NewValue> {
    var output = CompilerOutput<NewValue>(artifact: artifact) { [read] in
      try transform(await read($0))
    }
    output.hosts = hosts
    return output
  }
}

extension CompilerArtifact {
  /// The kind of binary a binary output reads.
  public enum Binary: Sendable {
    /// An object file (`-c`).
    case object
    /// A linked executable. The snippet needs a `main.swift` or an `@main` entry point.
    case executable

    var kind: Kind {
      switch self {
      case .object: .object
      case .executable: .executable
      }
    }
  }
}

// MARK: - Text representations

extension CompilerOutput where Value == String {
  /// SIL for the module, or for one function.
  ///
  /// Canonical SIL by default, optimized when the flags ask for it, _e.g._
  /// `flags: [.optimize(.speed)]`. Use comments (`// user: %3`) are removed, and mangled
  /// names demangled.
  ///
  /// - Parameters:
  ///   - function: A function's simplified demangled name, _e.g._ `sum(_:)`, or its mangled
  ///     name. `nil` for every function defined in the module.
  ///   - raw: Whether to emit raw SIL (`-emit-silgen`), before any mandatory passes.
  public static func sil(function: String? = nil, raw: Bool = false) -> Self {
    Self(artifact: raw ? .rawSIL : .sil) { artifact in
      let functions = silFunctions(in: try artifact.text())
      let selected = try await select(function, from: functions, in: artifact)
      let text = selected.map { $0.lines.map(removingUseComments).joined(separator: "\n") }
      return try await artifact.demangle(text.joined(separator: "\n\n"))
    }
  }

  /// LLVM IR for the module, or for one function.
  ///
  /// - Parameter function: A function's simplified demangled name or mangled name, or `nil` for
  ///   every function defined in the module.
  public static func ir(function: String? = nil) -> Self {
    Self(artifact: .ir) { artifact in
      let functions = irFunctions(in: try artifact.text())
      let selected = try await select(function, from: functions, in: artifact)
      let text = selected.map { $0.lines.joined(separator: "\n") }
      return try await artifact.demangle(text.joined(separator: "\n\n"))
    }
  }

  /// A function's machine code, disassembled from the object file or executable.
  ///
  /// Raw addresses are removed, and calls and references through relocations name their
  /// targets, so the listing only changes when the code does.
  public static func assembly(function: String, in binary: CompilerArtifact.Binary = .object)
    -> Self
  {
    Self(artifact: binary.kind) { artifact in
      let instructions = try await disassemble(function, in: artifact)
      return try await artifact.demangle(render(instructions))
    }
  }

  /// The binary's sections and their sizes in bytes.
  ///
  /// - Parameters:
  ///   - names: The sections to list, _e.g._ `["__text", "__const"]`, or `nil` for all.
  ///   - binary: Whether to read the object file or a linked executable.
  public static func sections(
    _ names: [String]? = nil,
    in binary: CompilerArtifact.Binary = .object
  ) -> Self {
    Self(artifact: binary.kind) { artifact in
      let sections = try await objdumpSections(artifact).filter {
        names?.contains($0.name) ?? true
      }
      let width = sections.map(\.name.count).max() ?? 0
      return
        sections
        .map { $0.name.padding(toLength: width, withPad: " ", startingAt: 0) + "  \($0.size)" }
        .joined(separator: "\n")
    }
  }

  /// The symbols a binary defines or needs, demangled and sorted.
  public static func symbols(
    _ kind: SymbolKind = .defined,
    in binary: CompilerArtifact.Binary = .object
  ) -> Self {
    Self(artifact: binary.kind) { artifact in
      let names = try await objdumpSymbols(artifact).filter { symbol in
        switch kind.value {
        case .defined: symbol.isDefined && symbol.isExported
        case .undefined: !symbol.isDefined
        }
      }.map(\.name)
      let demangled = try await artifact.demangle(names.joined(separator: "\n"))
      return Set(demangled.split(separator: "\n").map(String.init)).sorted()
        .joined(separator: "\n")
    }
  }
}

/// Which symbols ``CompilerOutput/symbols(_:in:)`` lists.
public struct SymbolKind: Sendable {
  enum Value { case defined, undefined }
  let value: Value
  /// Symbols the binary defines that other images can link against: global or weak, and not
  /// hidden.
  public static let defined = Self(value: .defined)
  /// Symbols the binary needs from elsewhere: the runtime, the standard library, other modules.
  public static let undefined = Self(value: .undefined)
}

// MARK: - Measurements

extension CompilerOutput where Value == InstructionCounts {
  /// How many times a function's machine code uses each instruction.
  ///
  /// ```swift
  /// let counts = try await compilerOutput(.instructions(in: "expand(_:_:)")) { … }
  /// #expect(counts["ld3.16b"] > 0)
  /// #expect(counts.contains { $0.hasPrefix("ins") } == false)
  /// ```
  public static func instructions(
    in function: String,
    in binary: CompilerArtifact.Binary = .object
  ) -> Self {
    Self(artifact: binary.kind) { artifact in
      var counts: [String: Int] = [:]
      for case .instruction(let mnemonic, _) in try await disassemble(function, in: artifact) {
        counts[mnemonic, default: 0] += 1
      }
      return InstructionCounts(counts: counts)
    }
  }
}

extension CompilerOutput where Value == Int {
  /// The size in bytes of a function's machine code: from its symbol to the next one in its
  /// section.
  public static func size(
    ofFunction function: String,
    in binary: CompilerArtifact.Binary = .object
  ) -> Self {
    Self(artifact: binary.kind) { artifact in
      let functions = try await functionSizes(artifact)
      let match = try await select(
        function,
        from: functions.map { Named(name: $0.name, lines: []) },
        in: artifact
      )
      return functions.first { $0.name == match[0].name }?.size ?? 0
    }
  }

  /// The total size in bytes of the machine code a module contributes to a binary: every
  /// function whose mangled name belongs to the module, including generic specializations made
  /// in it.
  ///
  /// Most useful on executables, which link many modules into one binary:
  ///
  /// ```swift
  /// let size = try await compilerOutput(
  ///   .size(ofModule: "MyLibrary", in: .executable),
  ///   of: .product("my-tool")
  /// )
  /// #expect(size < 64 * 1024)
  /// ```
  public static func size(
    ofModule module: String,
    in binary: CompilerArtifact.Binary = .object
  ) -> Self {
    Self(artifact: binary.kind) { artifact in
      try await functionSizes(artifact)
        .filter { mangledModule(of: $0.name) == module }
        .reduce(0) { $0 + $1.size }
    }
  }

  /// The size in bytes of a section, _e.g._ `__text`, or `0` if the binary doesn't have it.
  public static func size(
    ofSection name: String,
    in binary: CompilerArtifact.Binary = .object
  ) -> Self {
    Self(artifact: binary.kind) { artifact in
      try await objdumpSections(artifact).first { $0.name == name }?.size ?? 0
    }
  }
}

// MARK: - Large binaries

extension CompilerOutput where Value == String {
  /// The functions a binary contains, demangled and sorted, optionally only one module's.
  ///
  /// Shows which of a library's functions survive into an executable after inlining and dead
  /// stripping, or which internal helpers the optimizer kept out of line.
  ///
  /// - Parameters:
  ///   - module: The module whose functions to list, or `nil` for all.
  ///   - binary: Whether to read the object file or a linked executable.
  public static func functions(
    module: String? = nil,
    in binary: CompilerArtifact.Binary = .object
  ) -> Self {
    Self(artifact: binary.kind) { artifact in
      let names = try await functionSizes(artifact)
        .filter { module == nil || mangledModule(of: $0.name) == module }
        .map(\.name)
      let demangled = try await artifact.demangle(names.joined(separator: "\n"))
      return Set(demangled.split(separator: "\n").map(String.init)).sorted()
        .joined(separator: "\n")
    }
  }

  /// A binary's largest functions with their sizes in bytes, largest first: a size budget's
  /// first stop in a large executable.
  ///
  /// - Parameters:
  ///   - count: How many functions to list.
  ///   - module: The module whose functions to rank, or `nil` for all.
  ///   - binary: Whether to read the object file or a linked executable.
  public static func largestFunctions(
    _ count: Int,
    module: String? = nil,
    in binary: CompilerArtifact.Binary = .object
  ) -> Self {
    Self(artifact: binary.kind) { artifact in
      let largest = try await functionSizes(artifact)
        .filter { module == nil || mangledModule(of: $0.name) == module }
        .sorted { ($0.size, $1.name) > ($1.size, $0.name) }
        .prefix(count)
      let names = try await artifact.demangle(largest.map(\.name).joined(separator: "\n"))
        .split(separator: "\n", omittingEmptySubsequences: false)
      let width = largest.map { String($0.size).count }.max() ?? 0
      return zip(largest, names).map { function, name in
        String(repeating: " ", count: width - String(function.size).count)
          + "\(function.size)  \(name)"
      }
      .joined(separator: "\n")
    }
  }
}

/// How many times each instruction appears in a function's machine code.
public struct InstructionCounts: Sendable, Hashable, CustomStringConvertible {
  /// The count of each mnemonic, _e.g._ `["ldp": 2, "add.2d": 7]`.
  public var counts: [String: Int]

  public init(counts: [String: Int]) {
    self.counts = counts
  }

  /// The number of times an instruction appears, or `0`.
  public subscript(mnemonic: String) -> Int {
    counts[mnemonic, default: 0]
  }

  /// The total number of instructions.
  public var total: Int {
    counts.values.reduce(0, +)
  }

  /// Whether any instruction's mnemonic satisfies a predicate.
  public func contains(where predicate: (String) -> Bool) -> Bool {
    counts.keys.contains(where: predicate)
  }

  /// The instructions, most frequent first, after the total.
  public var description: String {
    let rows = counts.sorted { ($1.value, $0.key) < ($0.value, $1.key) }
    let width = rows.map(\.key.count).max() ?? 0
    return
      (["total: \(total)"]
      + rows.map { $0.key.padding(toLength: width, withPad: " ", startingAt: 0) + "  \($0.value)" })
      .joined(separator: "\n")
  }
}

// MARK: - Parsing

struct Named {
  var name: String
  var lines: [Substring]
}

private func silFunctions(in text: String) -> [Named] {
  var functions: [Named] = []
  var current: Named?
  for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
    if var function = current {
      function.lines.append(line)
      if line.hasPrefix("}") {
        if let index = function.lines.indices.last {
          function.lines[index] = "}"
        }
        functions.append(function)
        current = nil
      } else {
        current = function
      }
    } else if line.hasPrefix("sil "), line.hasSuffix("{"),
      let at = line.range(of: " @")
    {
      let name = line[at.upperBound...].prefix { $0 != " " }
      current = Named(name: String(name), lines: [line])
    }
  }
  return functions
}

private func irFunctions(in text: String) -> [Named] {
  var functions: [Named] = []
  var current: Named?
  for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
    if var function = current {
      function.lines.append(line)
      if line == "}" {
        functions.append(function)
        current = nil
      } else {
        current = function
      }
    } else if line.hasPrefix("define "), let at = line.firstIndex(of: "@") {
      var name = line[line.index(after: at)...]
      if name.first == "\"" {
        name = name.dropFirst().prefix { $0 != "\"" }
      } else {
        name = name.prefix { $0 != "(" }
      }
      current = Named(name: String(name), lines: [line])
    }
  }
  return functions
}

private func removingUseComments(_ line: Substring) -> Substring {
  for marker in [" // user: ", " // users: ", " // id: "] {
    if let range = line.range(of: marker) {
      var trimmed = line[..<range.lowerBound]
      while trimmed.last == " " { trimmed.removeLast() }
      return trimmed
    }
  }
  return line
}

/// Chooses the functions an output describes: all of them, or the one a selector names.
func select(
  _ selector: String?,
  from functions: [Named],
  in artifact: CompilerArtifact
) async throws -> [Named] {
  guard let selector else { return functions }
  if let exact = functions.first(where: { $0.name == selector }) { return [exact] }
  let demangled = try await artifact.demangle(functions.map(\.name).joined(separator: "\n"))
    .split(separator: "\n", omittingEmptySubsequences: false)
    .map(String.init)
  func isNamed(_ name: String, _ selector: Substring) -> Bool {
    name == selector || name.hasSuffix(".\(selector)")
  }
  // `Module.name` also matches `name` in that module, which tells apart the functions of
  // modules linked into one executable.
  let qualifier = selector.firstIndex(of: ".").map { selector[..<$0] }
  let matches = zip(functions, demangled).filter { function, name in
    isNamed(name, Substring(selector))
      || qualifier.map { qualifier in
        mangledModule(of: function.name) == String(qualifier)
          && isNamed(name, selector[selector.index(after: qualifier.endIndex)...])
      } ?? false
  }
  guard matches.count == 1
  else {
    // In a large binary, list the functions named like the selector, not all of them.
    let baseName = selector.split(separator: ".").last?.prefix { $0 != "(" } ?? ""
    var names = matches.isEmpty ? demangled : matches.map(\.1)
    if matches.isEmpty, names.count > 20 {
      let similar = names.filter { !baseName.isEmpty && $0.contains(baseName) }
      names = similar.isEmpty ? Array(names.prefix(20)) : similar
    }
    let candidates = Array(Set(names)).sorted()
      .map { "  \($0)" }
      .joined(separator: "\n")
    throw ToolError(
      description: """
        \(matches.isEmpty ? "No" : "More than one") function in the \(artifact.kind) \
        matches '\(selector)'. Candidates:
        \(candidates)
        """
    )
  }
  return [matches[0].0]
}

/// The module a mangled Swift symbol belongs to, _e.g._ `MyLibrary` for
/// `$s9MyLibrary3sumyS2iF`, or `nil` for symbols that aren't Swift's.
func mangledModule(of symbol: String) -> String? {
  var name = Substring(symbol)
  if name.hasPrefix("_") { name = name.dropFirst() }
  guard name.hasPrefix("$s") || name.hasPrefix("$S") else { return nil }
  name = name.dropFirst(2)
  if name.hasPrefix("s") || name.hasPrefix("S") && !name.hasPrefix("So") { return "Swift" }
  if name.hasPrefix("So") { return "__C" }
  let digits = name.prefix(while: \.isNumber)
  guard let length = Int(digits), length > 0 else { return nil }
  let identifier = name.dropFirst(digits.count).prefix(length)
  return identifier.count == length ? String(identifier) : nil
}

/// Every function in a binary with its size: from its symbol to the next symbol in its section,
/// or the section's end.
func functionSizes(_ artifact: CompilerArtifact) async throws -> [(name: String, size: Int)] {
  let symbols = try await objdumpSymbols(artifact).filter(\.isDefined)
  let sections = try await objdumpSections(artifact)
  var boundaries: [String: [UInt64]] = [:]
  for symbol in symbols {
    boundaries[symbol.section, default: []].append(symbol.address)
  }
  for key in boundaries.keys {
    boundaries[key] = Set(boundaries[key]!).sorted()
  }
  return symbols.filter { $0.isFunction && !$0.name.hasPrefix("ltmp") }.map { symbol in
    let addresses = boundaries[symbol.section] ?? []
    // Binary search for the first boundary past the symbol: large executables have tens of
    // thousands of symbols.
    var low = 0
    var high = addresses.count
    while low < high {
      let middle = (low + high) / 2
      if addresses[middle] > symbol.address { high = middle } else { low = middle + 1 }
    }
    let end =
      (low < addresses.count ? addresses[low] : nil)
      ?? sections.first { $0.name == symbol.sectionName }.map { $0.address + UInt64($0.size) }
      ?? symbol.address
    return (symbol.name, Int(end - symbol.address))
  }
}

enum DisassemblyLine {
  case label(String)
  case instruction(mnemonic: String, operands: String)
}

private func disassemble(
  _ function: String,
  in artifact: CompilerArtifact
) async throws -> [DisassemblyLine] {
  let symbols = try await objdumpSymbols(artifact).filter { $0.isDefined && $0.isFunction }
  let match = try await select(
    function,
    from: symbols.map { Named(name: $0.name, lines: []) },
    in: artifact
  )
  let output = try await artifact.objdump([
    "--disassemble-symbols=\(match[0].name)",
    "--no-show-raw-insn",
    "--no-leading-addr",
    "--symbolize-operands",
    "--reloc",
  ])
  var lines: [DisassemblyLine] = []
  var isInFunction = false
  for line in output.split(separator: "\n") {
    if line.hasPrefix("<"), line.hasSuffix(">:") {
      let name = line.dropFirst().dropLast(2)
      if name == match[0].name {
        isInFunction = true
      } else if isInFunction {
        lines.append(.label(String(name)))
      }
    } else if !isInFunction {
      continue
    } else if line.hasPrefix("\t\t") {
      // A relocation of the previous instruction: name its target in place of an address.
      guard let target = line.split(separator: "\t").last.map(String.init),
        case .instruction(let mnemonic, let operands)? = lines.last
      else { continue }
      lines[lines.count - 1] = .instruction(
        mnemonic: mnemonic,
        operands: replacingLabel(in: operands, with: target)
          ?? replacingAddress(in: operands, with: target)
          ?? "\(operands) ; \(target)"
      )
    } else if line.first == " " || line.first == "\t" {
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      guard !trimmed.isEmpty else { continue }
      let parts = trimmed.split(separator: "\t", maxSplits: 1)
      let operands = parts.count > 1 ? collapsingSpaces(parts[1]) : ""
      lines.append(
        .instruction(
          mnemonic: String(parts[0]),
          operands: replacingAddress(in: operands, with: nil) ?? operands
        )
      )
    }
  }
  // In an object file a relocated branch's encoded target is its own address, so objdump labels
  // it. Drop labels no remaining operand refers to.
  let referenced = Set(
    lines.flatMap { line -> [String] in
      guard case .instruction(_, let operands) = line else { return [] }
      return operands.split(separator: "<", omittingEmptySubsequences: false).dropFirst().compactMap
      {
        $0.split(separator: ">").first.map(String.init)
      }
    }
  )
  return lines.filter { line in
    guard case .label(let label) = line else { return true }
    return referenced.contains(label)
  }
}

/// Replaces a symbolized operand such as `<L0>` with a relocation's target.
private func replacingLabel(in operands: String, with target: String) -> String? {
  guard let open = operands.range(of: "<L"),
    let close = operands[open.upperBound...].firstIndex(of: ">"),
    operands[open.upperBound..<close].allSatisfy(\.isNumber)
  else { return nil }
  return operands[..<open.lowerBound] + target + operands[operands.index(after: close)...]
}

private func render(_ lines: [DisassemblyLine]) -> String {
  lines.map { line in
    switch line {
    case .label(let label):
      return "\(label):"
    case .instruction(let mnemonic, let operands):
      guard !operands.isEmpty else { return "  \(mnemonic)" }
      let width = max(8, mnemonic.count + 1)
      return "  " + mnemonic.padding(toLength: width, withPad: " ", startingAt: 0) + operands
    }
  }
  .joined(separator: "\n")
}

private func collapsingSpaces(_ text: Substring) -> String {
  var result = ""
  var previousWasSpace = false
  for character in text {
    let isSpace = character == " " || character == "\t"
    if isSpace, previousWasSpace { continue }
    result.append(isSpace ? " " : character)
    previousWasSpace = isSpace
  }
  return result.trimmingCharacters(in: .whitespaces)
}

/// Replaces an operand such as `0x14 <ltmp0+0x14>` with a relocation's target, or with its
/// symbolic part (`<L0>`) when there's no relocation. Returns `nil` if there's no such operand.
private func replacingAddress(in operands: String, with target: String?) -> String? {
  guard let open = operands.range(of: " <"),
    let close = operands[open.upperBound...].firstIndex(of: ">")
  else { return nil }
  let before = operands[..<open.lowerBound]
  let addressStart =
    before.lastIndex(where: { $0 == " " || $0 == "," }).map { before.index(after: $0) }
    ?? before.startIndex
  let address = before[addressStart...]
  guard address.hasPrefix("0x") || (!address.isEmpty && address.allSatisfy(\.isHexDigit))
  else { return nil }
  let symbolic = operands[open.upperBound..<close]
  let replacement = target ?? (symbolic.contains("+") ? String(symbolic) : "<\(symbolic)>")
  var result = String(operands[..<addressStart])
  if result.last != " ", !result.isEmpty { result.append(" ") }
  return result + replacement + operands[operands.index(after: close)...]
}

struct ObjdumpSection {
  var name: String
  var size: Int
  var address: UInt64
}

private func objdumpSections(_ artifact: CompilerArtifact) async throws -> [ObjdumpSection] {
  let output = try await artifact.objdump(["--section-headers"])
  var sections: [ObjdumpSection] = []
  for line in output.split(separator: "\n") {
    let fields = line.split(whereSeparator: \.isWhitespace)
    guard fields.count >= 4, Int(fields[0]) != nil,
      let size = Int(fields[2], radix: 16),
      let address = UInt64(fields[3], radix: 16)
    else { continue }
    sections.append(ObjdumpSection(name: String(fields[1]), size: size, address: address))
  }
  return sections
}

struct ObjdumpSymbol {
  var address: UInt64
  var flags: String
  var section: String
  var name: String
  var isHidden = false

  var isDefined: Bool { section != "*UND*" }
  /// Whether other images can link against the symbol: global or weak, and not hidden.
  var isExported: Bool { !isHidden && (flags.first == "g" || flags.dropFirst().first == "w") }
  var isFunction: Bool { flags.last == "F" || (isDefined && sectionName.hasSuffix("text")) }
  /// The section's name without its segment: `__TEXT,__text` → `__text`.
  var sectionName: String { section.split(separator: ",").last.map(String.init) ?? section }
}

private func objdumpSymbols(_ artifact: CompilerArtifact) async throws -> [ObjdumpSymbol] {
  let output = try await artifact.objdump(["--syms"])
  var symbols: [ObjdumpSymbol] = []
  for line in output.split(separator: "\n") {
    // `0000000000000000 g     F __TEXT,__text _$s6Source3sumySiSaySiGF`
    guard let space = line.firstIndex(of: " "),
      let address = UInt64(line[..<space], radix: 16)
    else { continue }
    let afterAddress = line[line.index(after: space)...]
    guard afterAddress.count > 8 else { continue }
    let flags = String(afterAddress.prefix(7))
    var rest = afterAddress.dropFirst(8).drop(while: \.isWhitespace)
    let section = rest.prefix { !$0.isWhitespace }
    rest = rest.dropFirst(section.count).drop(while: \.isWhitespace)
    // ELF lists a size before the name.
    if let size = rest.split(separator: "\t", maxSplits: 1).first,
      size.count >= 8, size.allSatisfy(\.isHexDigit), rest.contains("\t")
    {
      rest = rest.dropFirst(size.count).drop(while: \.isWhitespace)
    }
    let isHidden = rest.hasPrefix(".hidden ")
    if isHidden {
      rest = rest.dropFirst(".hidden ".count)
    }
    guard !rest.isEmpty else { continue }
    symbols.append(
      ObjdumpSymbol(
        address: address,
        flags: flags,
        section: String(section),
        name: String(rest),
        isHidden: isHidden
      )
    )
  }
  return symbols
}
