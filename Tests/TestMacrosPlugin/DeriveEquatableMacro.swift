import SwiftDiagnostics
import SwiftSyntax
import SwiftSyntaxMacros

public struct DeriveEquatableMacro: MemberAttributeMacro {
  public static func expansion(
    of node: AttributeSyntax,
    attachedTo declaration: some DeclGroupSyntax,
    providingAttributesFor member: some DeclSyntaxProtocol,
    in context: some MacroExpansionContext
  ) throws -> [AttributeSyntax] {
    guard
      let variable = member.as(VariableDeclSyntax.self),
      let binding = variable.bindings.first,
      binding.accessorBlock == nil,
      let type = binding.typeAnnotation?.type
    else { return [] }
    return ["@EquatableCheck(\(type.trimmed).self)"]
  }
}

public struct EquatableCheckPassMacro: PeerMacro {
  public static func expansion(
    of node: AttributeSyntax,
    providingPeersOf declaration: some DeclSyntaxProtocol,
    in context: some MacroExpansionContext
  ) throws -> [DeclSyntax] {
    []
  }
}

public struct EquatableCheckFailMacro: PeerMacro {
  public static func expansion(
    of node: AttributeSyntax,
    providingPeersOf declaration: some DeclSyntaxProtocol,
    in context: some MacroExpansionContext
  ) throws -> [DeclSyntax] {
    let type = node.arguments?.as(LabeledExprListSyntax.self)?.first?.expression
      .as(MemberAccessExprSyntax.self)?.base?.trimmedDescription
    context.diagnose(
      Diagnostic(
        node: Syntax(declaration),
        message: MacroExpansionErrorMessage(
          """
          '\(type ?? "Type")' does not conform to 'Equatable'
          """
        )
      )
    )
    return []
  }
}
