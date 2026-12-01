import 'package:flutter_test/flutter_test.dart';
import 'package:github_manager/core/utils/gradle_version_reader.dart';

void main() {
  test('não confunde uma chave de propriedades com versão', () {
    const source = '''
val v = properties.getProperty("versionName")
android {
  defaultConfig { versionName = v }
  signingConfigs {
    if (!keyPath.isNullOrBlank()) create("release") { }
  }
}
''';
    expect(GradleVersionReader.read(source), isNull);
  });

  test('encontra declaração real depois de chave e comentários', () {
    const source = '''
val v = properties.getProperty("versionName")
// versionName = "9.9.9"
/* versionName = "8.8.8" */
android { defaultConfig { versionName = "1.2.3-alpha.5" } }
''';
    expect(GradleVersionReader.read(source), '1.2.3-alpha.5');
  });

  test('aceita Groovy e Kotlin com metadados de build', () {
    expect(GradleVersionReader.read("versionName '1.2.3'"), '1.2.3');
    expect(GradleVersionReader.read('versionName = "1.2.3+42"'), '1.2.3+42');
  });

  test('ignora strings, sufixos, concatenação e interpolação', () {
    for (final source in [
      '''val example = "versionName = '9.9.9'"''',
      'versionNameSuffix = "-debug"',
      'versionName = "1.2.3" + suffix',
      r'versionName = "${project.version}"',
      'versionName = "1.2.3\n signingConfigs"',
      'versionName = "1.2.3\'',
    ]) {
      expect(GradleVersionReader.read(source), isNull, reason: source);
    }
  });
}
