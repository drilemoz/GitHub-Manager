import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:github_manager/core/errors/app_exception.dart';
import 'package:github_manager/core/network/github_api_client.dart';
import 'package:github_manager/core/security/secure_storage_service.dart';
import 'package:github_manager/features/builds/data/artifact_service.dart';
import 'package:github_manager/features/repositories/domain/repository_git_models.dart';

const sha = '4604d08c2cac564da5a8fb8647affa62e9eb3253';
const tag = 'v0.1.0-beta.19';
const repo = 'owner/repo';

Map<String, dynamic> release(String version, int id, String target) => {
  'id': id, 'tag_name': version, 'name': version, 'draft': false,
  'prerelease': true, 'target_commitish': target,
  'published_at': id == 19 ? '2026-12-02T16:39:39Z' : '2026-12-02T14:48:55Z',
  'assets': [for (final abi in ['arm64-v8a', 'armeabi-v7a', 'x86', 'x86_64', 'universal'])
    {'id': id * 100 + ['arm64-v8a', 'armeabi-v7a', 'x86', 'x86_64', 'universal'].indexOf(abi),
     'name': 'UaiTeclado-$version-$abi.apk', 'size': 8000000}],
};

RepositoryWorkflowRun run() => RepositoryWorkflowRun.fromJson({
  'id': 62, 'head_sha': sha, 'status': 'completed', 'conclusion': 'success',
  'head_commit': {'message': 'Atualização • UaiTeclado-v0.1.0-beta.19-source v0.1.0-beta.19+77'},
});

class FakeClient extends GitHubApiClient {
  FakeClient() : super(SecureStorageService());
  final paths = <String>[];
  String target = sha;
  String tagSha = sha;
  bool directDenied = false;
  bool listDenied = false;
  bool directMissing = false;
  bool inList = false;
  bool tagsUnavailable = false;
  @override
  Future<Response<T>> get<T>(String path, {Map<String, dynamic>? queryParameters,
      CancelToken? cancelToken}) async {
    paths.add(path);
    Object payload;
    if (path.endsWith('/releases/tags/$tag')) {
      if (directDenied) throw const GitHubPermissionException(httpStatus: 403);
      if (directMissing) throw const GitHubNotFoundException(httpStatus: 404);
      payload = release(tag, 19, target);
    } else if (path.contains('/releases/tags/')) {
      throw const GitHubNotFoundException(httpStatus: 404);
    } else if (path.endsWith('/releases')) {
      if (listDenied) throw const NetworkRequiredException();
      payload = <dynamic>[release('v0.1.0-beta.16', 16, 'other'),
        if (inList) release(tag, 19, target)];
    } else if (path.endsWith('/tags')) {
      if (tagsUnavailable) throw const GitHubPermissionException(httpStatus: 403);
      payload = <dynamic>[{'name': tag}];
    } else if (path.endsWith('/actions/runs')) {
      payload = <String, dynamic>{'workflow_runs': <dynamic>[]};
    } else if (path.contains('/commits/')) {
      payload = <String, dynamic>{'sha': tagSha};
    } else {
      throw StateError('Endpoint inesperado: $path');
    }
    return Response<T>(requestOptions: RequestOptions(path: path),
      data: payload as T, statusCode: 200);
  }
}

void main() {
  test('beta.19-source usa tag beta.19, mesmo se coleção falha', () async {
    final client = FakeClient()..listDenied = true;
    final result = await ArtifactService(client).findReleaseApksForBuild(repositoryFullName: repo, run: run());
    expect(result.length, 5);
    expect(result.every((a) => a.tagName == tag), isTrue);
    expect(client.paths.first, '/repos/$repo/releases/tags/$tag');
    expect(client.paths, isNot(contains('/repos/$repo/releases')));
  });
  test('coleção geral recupera a Release ausente pela tag', () async {
    final client = FakeClient();
    final result = await ArtifactService(client).discoverReleaseAssets(repo);
    expect(result.length, 10);
    expect(result.first.tagName, tag);
    expect(result.map((a) => a.id).toSet().length, 10);
  });
  test('gerenciador de publicações também recupera tag ausente', () async {
    final result = await ArtifactService(FakeClient()).discoverGitHubReleases(repo);
    expect(result.map((r) => r.id).toSet(), {16, 19});
  });
  test('pista de build observada recupera Release mesmo sem lista de tags', () async {
    final service = ArtifactService(FakeClient()..tagsUnavailable = true);
    service.rememberSuccessfulBuild(repo, run());
    expect((await service.discoverReleaseAssets(repo)).first.tagName, tag);
  });
  test('não repete consulta de Release já presente', () async {
    final client = FakeClient()..inList = true;
    final result = await ArtifactService(client).discoverReleaseAssets(repo);
    expect(result.length, 10);
    expect(client.paths, isNot(contains('/repos/$repo/releases/tags/$tag')));
  });
  test('tag de outra build não é vinculada por versão apenas', () async {
    final client = FakeClient()..target = 'main'..tagSha = 'different';
    final result = await ArtifactService(client).findReleaseApksForBuild(repositoryFullName: repo, run: run());
    expect(result, isEmpty);
  });
  test('target branch exige resolução do commit da tag', () async {
    final client = FakeClient()..target = 'main';
    final result = await ArtifactService(client).findReleaseApksForBuild(repositoryFullName: repo, run: run());
    expect(result.length, 5);
    expect(client.paths.where((p) => p.contains('/commits/')).length, 1);
  });
  test('HTTP 403 não vira ausência confirmada de APK', () async {
    final client = FakeClient()..directDenied = true;
    await expectLater(ArtifactService(client).findReleaseApksForBuild(repositoryFullName: repo, run: run()), throwsA(isA<GitHubPermissionException>()));
  });
  test('404 direto ainda permite a Release da coleção', () async {
    final client = FakeClient()..directMissing = true..inList = true;
    final result = await ArtifactService(client).findReleaseApksForBuild(repositoryFullName: repo, run: run());
    expect(result.length, 5);
  });
}
