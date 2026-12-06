import SwiftSyntax
import SwiftSyntaxMacros

public struct InvalidDeriveEquatableMacro: ExtensionMacro {
  public static func expansion(
    of node: AttributeSyntax,
    attachedTo declaration: some DeclGroupSyntax,
    providingExtensionsOf type: some TypeSyntaxProtocol,
    conformingTo protocols: [TypeSyntax],
    in context: some MacroExpansionContext
  ) throws -> [ExtensionDeclSyntax] {
    let propertyNames = declaration.memberBlock.members.flatMap { member in
      member.decl.as(VariableDeclSyntax.self)?.bindings.compactMap {
        $0.pattern.as(IdentifierPatternSyntax.self)?.identifier.text
      } ?? []
    }
    let comparison =
      propertyNames
      .map { "lhs.\($0) == rhs.\($0)" }
      .joined(separator: " && ")
    return [
      try ExtensionDeclSyntax(
        """
        extension \(type.trimmed): Equatable {
          static func == (lhs: Self, rhs: Self) -> Bool {
            \(raw: comparison.isEmpty ? "true" : comparison)
          }
        }
        """
      )
    ]
  }
}
