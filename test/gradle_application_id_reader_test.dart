import 'package:flutter_test/flutter_test.dart';
import 'package:github_manager/core/utils/gradle_application_id_reader.dart';

void main() {
  const id = 'com.alsistemas.uaicortes';
  test('Kotlin e Groovy', () {
    expect(GradleApplicationIdReader.read('applicationId = "$id"'), id);
    expect(GradleApplicationIdReader.read("applicationId '$id'"), id);
  });
  test('ignora comentários, namespace e chaves de propriedades', () {
    expect(GradleApplicationIdReader.read('''
// applicationId = "com.old.app"
/* applicationId = "com.other.app" */
namespace = "com.namespace.app"
val v = properties.getProperty("applicationId")
applicationId = "$id"
'''), id);
    expect(GradleApplicationIdReader.read('namespace = "com.namespace.app"'), isNull);
  });
  test('não inventa IDs dinâmicos, ambíguos ou inválidos', () {
    expect(GradleApplicationIdReader.read('applicationId = project.id'), isNull);
    expect(GradleApplicationIdReader.read('applicationId = "com.old.app" + suffix'), isNull);
    expect(GradleApplicationIdReader.read('applicationId = "com.old.app"\napplicationId = "$id"'), isNull);
    expect(GradleApplicationIdReader.validate('nome_flutter'), isNull);
    expect(GradleApplicationIdReader.validate('com..app'), isNull);
  });
}
