/// Reads literal Android application IDs without executing Gradle.
class GradleApplicationIdReader {
  GradleApplicationIdReader._();

  static final _valid = RegExp(r'^[A-Za-z][A-Za-z0-9_]*(?:\.[A-Za-z][A-Za-z0-9_]*)+$');

  static String? validate(Object? value) {
    if (value is! String) return null;
    final id = value.trim();
    return _valid.hasMatch(id) ? id : null;
  }

  static final _tokens = RegExp(
    r"""//[^\r\n]*|/\*[\s\S]*?(?:\*/|$)|"""
    r'"""[\s\S]*?(?:"""|$)|'
    r"'''[\s\S]*?(?:'''|$)|"
    r"""\bapplicationId(?:[ \t]*=[ \t]*|[ \t]+)(["'])([A-Za-z][A-Za-z0-9_.]*)\1(?=[ \t]*(?:[\r\n;}]|//|/\*|$))|"""
    r""""(?:\\[^\r\n]|[^"\\\r\n])*"|'(?:\\[^\r\n]|[^'\\\r\n])*'""",
  );

  static String? read(String source) {
    final ids = <String>{};
    for (final match in _tokens.allMatches(source)) {
      final id = validate(match.group(2));
      if (id != null) ids.add(id);
    }
    // Different flavor IDs cannot be resolved safely without building Gradle.
    return ids.length == 1 ? ids.single : null;
  }
}
