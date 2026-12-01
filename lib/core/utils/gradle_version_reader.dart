/// Lê apenas versionName literal de Gradle Kotlin/Groovy, sem executar scripts.
/// Chaves de propriedades, comentários e expressões dinâmicas são ignorados.
class GradleVersionReader {
  GradleVersionReader._();

  static final _tokens = RegExp(
    r"""//[^\r\n]*|/\*[\s\S]*?(?:\*/|$)|"""
    r'"""[\s\S]*?(?:"""|$)|'
    r"'''[\s\S]*?(?:'''|$)|"
    r"""\bversionName(?:[ \t]*=[ \t]*|[ \t]+)(["'])([0-9A-Za-z][0-9A-Za-z._+\-]*)\1(?=[ \t]*(?:[\r\n;}]|//|/\*|$))|"""
    r""""(?:\\[^\r\n]|[^"\\\r\n])*"|'(?:\\[^\r\n]|[^'\\\r\n])*'""",
  );

  static String? read(String source) {
    for (final match in _tokens.allMatches(source)) {
      final value = match.group(2);
      if (value != null) return value;
    }
    return null;
  }
}
