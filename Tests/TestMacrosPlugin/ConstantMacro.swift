import SwiftDiagnostics
import SwiftSyntax
import SwiftSyntaxMacros

public struct ConstantMacro: PeerMacro {
  public static func expansion(
    of node: AttributeSyntax,
    providingPeersOf declaration: some DeclSyntaxProtocol,
    in context: some MacroExpansionContext
  ) throws -> [DeclSyntax] {
    if let variable = declaration.as(VariableDeclSyntax.self),
      variable.bindingSpecifier.tokenKind == .keyword(.var)
    {
      context.diagnose(
        Diagnostic(
          node: variable.bindingSpecifier,
          message: MacroExpansionErrorMessage(
            "'@Constant' can only be applied to 'let' declarations"
          )
        )
      )
    }
    return []
  }
}
