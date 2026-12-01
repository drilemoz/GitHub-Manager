import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:github_manager/core/network/github_api_client.dart';
import 'package:github_manager/core/security/secure_storage_service.dart';
import 'package:github_manager/features/projects/data/local_project_service.dart';
import 'package:github_manager/features/repositories/data/repository_project_info_service.dart';
import 'package:github_manager/features/repositories/domain/github_repository.dart';

void main() {
  const nativeGradle = '''
android {
  namespace = "com.nomaderaiz.app"
  defaultConfig {
    applicationId = "com.nomaderaiz.app"
    versionCode = 100032
    versionName = "1.0.32-kotlin-alpha.5"
  }
}
''';

  test('ZIP Android nativo lê versão de app/build.gradle.kts', () async {
    final temp = await Directory.systemTemp.createTemp('gm-native-version-');
    addTearDown(() => temp.delete(recursive: true));

    final archive = Archive()
      ..addFile(ArchiveFile('app/build.gradle.kts', utf8.encode(nativeGradle).length, utf8.encode(nativeGradle)))
      ..addFile(ArchiveFile(
        'app/src/main/AndroidManifest.xml',
        utf8.encode('<manifest package="com.nomaderaiz.app" />').length,
        utf8.encode('<manifest package="com.nomaderaiz.app" />'),
      ));
    final bytes = ZipEncoder().encode(archive);
    final zip = File('${temp.path}/nomade.zip')..writeAsBytesSync(bytes);

    final preview = await LocalProjectService().analyzeZip(zip.path);

    expect(preview.projectType, 'Android');
    expect(preview.applicationId, 'com.nomaderaiz.app');
    expect(preview.version, '1.0.32-kotlin-alpha.5');
    expect(preview.versionCode, 100032);
  });

  test('repositório Android nativo lê versão de app/build.gradle.kts', () async {
    final client = _FakeGitHubApiClient(nativeGradle);
    final service = RepositoryProjectInfoService(client);
    const repository = GitHubRepository(
      id: 1,
      name: 'Nomade-Raiz',
      fullName: 'owner/Nomade-Raiz',
      isPrivate: false,
      isArchived: false,
      defaultBranch: 'main',
      updatedAt: null,
      htmlUrl: 'https://github.com/owner/Nomade-Raiz',
      language: 'Kotlin',
    );

    final info = await service.load(repository);

    expect(info.applicationId, 'com.nomaderaiz.app');
    expect(info.version, '1.0.32-kotlin-alpha.5');
    expect(info.versionCode, 100032);
    expect(info.technologies, contains('Kotlin'));
  });

  test('resumo, detalhes e ZIP não usam código de assinatura como versão', () async {
    const gradle = """
val v = properties.getProperty("versionName")
android {
  defaultConfig {
    versionName = v
    versionCode = 42
  }
  signingConfigs {
    if (!keyPath.isNullOrBlank()) create("release") { }
  }
}
""";
    final service = RepositoryProjectInfoService(_FakeGitHubApiClient(gradle));
    const repository = GitHubRepository(
      id: 1,
      name: 'Nomade-Raiz',
      fullName: 'owner/Nomade-Raiz',
      isPrivate: false,
      isArchived: false,
      defaultBranch: 'main',
      updatedAt: null,
      htmlUrl: 'https://github.com/owner/Nomade-Raiz',
      language: 'Kotlin',
    );
    expect((await service.loadSummary(repository)).version, isNull);
    final info = await service.load(repository);
    expect(info.version, isNull);
    expect(info.versionCode, 42);

    final temp = await Directory.systemTemp.createTemp('gm-invalid-version-');
    addTearDown(() => temp.delete(recursive: true));
    final archive = Archive()
      ..addFile(ArchiveFile('app/build.gradle.kts', utf8.encode(gradle).length, utf8.encode(gradle)))
      ..addFile(ArchiveFile('app/src/main/AndroidManifest.xml', 11, utf8.encode('<manifest/>')));
    final zip = File('${temp.path}/native.zip')..writeAsBytesSync(ZipEncoder().encode(archive));
    final preview = await LocalProjectService().analyzeZip(zip.path);
    expect(preview.version, isNull);
    expect(preview.versionCode, 42);
  });

  test('leitura do repositório respeita a branch escolhida para o envio', () async {
    final client = _FakeGitHubApiClient(nativeGradle);
    final service = RepositoryProjectInfoService(client);
    const repository = GitHubRepository(
      id: 1,
      name: 'Nomade-Raiz',
      fullName: 'owner/Nomade-Raiz',
      isPrivate: false,
      isArchived: false,
      defaultBranch: 'main',
      updatedAt: null,
      htmlUrl: 'https://github.com/owner/Nomade-Raiz',
      language: 'Kotlin',
    );

    await service.load(repository, branch: 'develop');

    expect(client.requestedRefs, isNotEmpty);
    expect(client.requestedRefs, everyElement('develop'));
  });

}

class _FakeGitHubApiClient extends GitHubApiClient {
  _FakeGitHubApiClient(this.gradle) : super(SecureStorageService());

  final String gradle;
  final List<String> requestedRefs = <String>[];

  @override
  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
  }) async {
    final ref = queryParameters?['ref'];
    if (ref is String) requestedRefs.add(ref);
    dynamic data;
    if (path == '/repos/owner/Nomade-Raiz/contents') {
      data = <dynamic>[
        <String, dynamic>{'name': 'app', 'path': 'app', 'type': 'dir'},
      ];
    } else if (path == '/repos/owner/Nomade-Raiz/languages') {
      data = <String, dynamic>{'Kotlin': 1000};
    } else if (path == '/repos/owner/Nomade-Raiz/contents/app/build.gradle.kts') {
      data = <String, dynamic>{
        'encoding': 'base64',
        'content': base64.encode(utf8.encode(gradle)),
      };
    } else {
      throw StateError('Unexpected path: $path');
    }
    return Response<T>(
      requestOptions: RequestOptions(path: path),
      data: data as T,
      statusCode: 200,
    );
  }
}
