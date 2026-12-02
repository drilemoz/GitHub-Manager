import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('tela Secrets inclui exclusão global com confirmação forte', () {
    final screen = File(
      'lib/features/secrets/presentation/repository_secrets_screen.dart',
    ).readAsStringSync();
    final actions = File(
      'lib/features/secrets/presentation/repository_secrets_actions.dart',
    ).readAsStringSync();
    expect(screen, contains("label: const Text('Excluir todas')"));
    expect(actions, contains('Future<void> _deleteAllSecrets() async'));
    expect(actions, contains("confirmation.text.trim() == 'EXCLUIR'"));
    expect(actions, contains('deleteMany('));
    expect(actions, contains('onProgress: (completed, total)'));
    expect(actions, contains('Copiar resultado'));
  });

  test('seletor filtra por nome na pasta sem perder .env ocultos', () {
    final service = File(
      'lib/features/secrets/data/repository_secrets_service.dart',
    ).readAsStringSync();
    final native = File(
      'android/app/src/main/kotlin/br/com/githubmanager/app/SecretsFilePicker.kt',
    ).readAsStringSync();
    expect(service, contains("'pickSecretsFile'"));
    expect(native, contains('Intent.ACTION_OPEN_DOCUMENT_TREE'));
    expect(native, contains('directory || isSupportedName(name)'));
    expect(native, contains('Intent.EXTRA_MIME_TYPES'));
    expect(native, contains('name.startsWith(".env.")'));
    expect(native, contains('require(name != null && isSupportedName(name))'));
    expect(native, contains('total <= MAX_BYTES'));
    expect(service, contains("name == '.env'"));
    expect(service, contains("name.startsWith('.env.')"));
    expect(service, contains('utf8.decode(bytes, allowMalformed: false)'));
  });
}
