import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:github_manager/core/errors/app_exception.dart';
import 'package:github_manager/core/network/github_api_client.dart';
import 'package:github_manager/core/security/secure_storage_service.dart';
import 'package:github_manager/features/builds/data/artifact_service.dart';
import 'package:github_manager/features/builds/domain/github_release.dart';

Map<String, dynamic> releaseJson(int id, {String? date, bool draft = false}) => {
  'id': id, 'tag_name': 'v$id', 'name': 'Release $id', 'published_at': date,
  'assets': <dynamic>[], 'draft': draft,
};

void main() {
  test('selecionar anteriores preserva publicação mais recente, rascunhos e datas desconhecidas', () {
    final items = [releaseJson(1, date: '2026-01-01T00:00:00Z'),
      releaseJson(2, date: '2026-02-01T00:00:00Z'), releaseJson(3),
      releaseJson(4, date: '2026-03-01T00:00:00Z', draft: true)]
      .map(GitHubRelease.fromJson);
    expect(olderReleaseIds(items), {1});
  });
  test('lista Releases reais sem assets e exclui por ID, nunca por tag', () async {
    final client = _Client();
    final service = ArtifactService(client);
    final releases = await service.listGitHubReleases('owner/repo');
    expect(releases.map((item) => item.id), [1, 2, 3]);
    expect(releases.first.assetCount, 0);
    final progress = <int>[];
    final result = await service.deleteGitHubReleases(repositoryFullName: 'owner/repo',
      releases: [releases[0], releases[1], releases[0], releases[2]],
      onProgress: (done, total, tag) => progress.add(done));
    expect(result.deletedIds, {1, 3});
    expect(result.failures.keys, [2]);
    expect(result.failures[2], contains('HTTP 403'));
    expect(client.paths, ['/repos/owner/repo/releases/1', '/repos/owner/repo/releases/2', '/repos/owner/repo/releases/3']);
    expect(progress.last, 3);
  });
  test('bloqueia IDs inválidos antes de excluir', () async {
    final client = _Client();
    await expectLater(ArtifactService(client).deleteGitHubRelease(repositoryFullName: 'owner/repo', releaseId: 0), throwsArgumentError);
    expect(client.paths, isEmpty);
  });
}
class _Client extends GitHubApiClient {
  _Client() : super(SecureStorageService());
  final paths = <String>[];
  @override
  Future<Response<T>> get<T>(String path, {Map<String, dynamic>? queryParameters, CancelToken? cancelToken}) async {
    return Response<T>(requestOptions: RequestOptions(path: path),
      data: <dynamic>[releaseJson(1), releaseJson(2), releaseJson(3)] as T, statusCode: 200);
  }
  @override
  Future<Response<T>> delete<T>(String path, {Object? data, CancelToken? cancelToken}) async {
    paths.add(path);
    if (path.endsWith('/2')) throw const GitHubPermissionException(httpStatus: 403);
    return Response<T>(requestOptions: RequestOptions(path: path), statusCode: 204);
  }
}
