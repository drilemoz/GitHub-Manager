import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:github_manager/core/errors/app_exception.dart';
import 'package:github_manager/core/network/github_api_client.dart';
import 'package:github_manager/features/builds/domain/action_artifact.dart';
import 'package:github_manager/features/builds/domain/build_manifest.dart';
import 'package:github_manager/features/builds/domain/release_asset.dart';
import 'package:github_manager/features/builds/domain/github_release.dart';
import 'package:github_manager/features/builds/domain/release_asset_group.dart';
import 'package:github_manager/features/repositories/domain/repository_git_models.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class OlderApkCleanupResult {
  const OlderApkCleanupResult({
    required this.artifactsDeleted,
    required this.releaseAssetsDeleted,
    required this.warnings,
  });

  final int artifactsDeleted;
  final int releaseAssetsDeleted;
  final List<String> warnings;

  int get totalDeleted => artifactsDeleted + releaseAssetsDeleted;
  bool get hasWarnings => warnings.isNotEmpty;
}

class ReleasePublishResult {
  const ReleasePublishResult({
    required this.tagName,
    required this.releaseName,
    required this.assetName,
    required this.htmlUrl,
  });

  final String tagName;
  final String releaseName;
  final String assetName;
  final String htmlUrl;
}

class ArtifactService {
  ArtifactService(this._client);

  final GitHubApiClient _client;
  final _buildTagHints = <String, Set<String>>{};

  /// Conserva somente pistas de versão durante a sessão, nunca APKs antigos.
  void rememberSuccessfulBuild(String repo, RepositoryWorkflowRun run) {
    if (run.conclusion != 'success') return;
    final tags = _versionTags(run.detectedVersion);
    if (tags.isEmpty) return;
    final key = repo.toLowerCase();
    final old = _buildTagHints.remove(key) ?? <String>{};
    _buildTagHints[key] = {...tags, ...old}.take(8).toSet();
    if (_buildTagHints.length > 32) _buildTagHints.remove(_buildTagHints.keys.first);
  }

  Future<List<ActionArtifact>> listArtifacts(String repositoryFullName) async {
    final artifacts = <ActionArtifact>[];
    final seenIds = <int>{};
    for (var page = 1; page <= 100; page++) {
      final response = await _client.get<Map<String, dynamic>>(
        '/repos/$repositoryFullName/actions/artifacts',
        queryParameters: {'per_page': 100, 'page': page},
      );
      final raw = response.data?['artifacts'];
      if (raw is! List || raw.any((item) => item is! Map)) {
        throw const FormatException(
          'Resposta de artifacts incompleta ou inválida; a ausência de arquivos não pode ser confirmada.',
        );
      }
      final pageItems = raw
          .map((json) => ActionArtifact.fromJson(Map<String, dynamic>.from(json as Map)))
          .toList(growable: false);
      if (pageItems.any((item) => item.id <= 0)) {
        throw const FormatException('Artifact retornado sem ID válido.');
      }
      for (final artifact in pageItems) {
        if (!seenIds.add(artifact.id)) {
          throw const FormatException(
            'Artifacts duplicados entre páginas; refaça a consulta antes de excluir.',
          );
        }
      }
      artifacts.addAll(pageItems);
      if (raw.length < 100) break;
      if (page == 100) {
        throw StateError('Mais de 10.000 artifacts: contagem incompleta; não é seguro apresentar este total como completo.');
      }
    }
    artifacts.sort(
      (a, b) => (b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0))
          .compareTo(a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0)),
    );
    return artifacts;
  }

  Future<List<ActionArtifact>> listArtifactsForRun({
    required String repositoryFullName,
    required int runId,
  }) async {
    final artifacts = <ActionArtifact>[];
    final seenIds = <int>{};
    for (var page = 1; page <= 100; page++) {
      final response = await _client.get<Map<String, dynamic>>(
        '/repos/$repositoryFullName/actions/runs/$runId/artifacts',
        queryParameters: {'per_page': 100, 'page': page},
      );
      final raw = response.data?['artifacts'];
      if (raw is! List || raw.any((item) => item is! Map)) {
        throw const FormatException(
          'Resposta de artifacts incompleta ou inválida; a ausência de arquivos não pode ser confirmada.',
        );
      }
      final pageItems = raw
          .map((json) => ActionArtifact.fromJson(Map<String, dynamic>.from(json as Map)))
          .toList(growable: false);
      if (pageItems.any((item) => item.id <= 0)) {
        throw const FormatException('Artifact retornado sem ID válido.');
      }
      for (final artifact in pageItems) {
        if (!seenIds.add(artifact.id)) {
          throw const FormatException(
            'Artifacts duplicados entre páginas; refaça a consulta antes de excluir.',
          );
        }
      }
      artifacts.addAll(pageItems);
      if (raw.length < 100) break;
      if (page == 100) {
        throw StateError('Mais de 10.000 artifacts na execução: consulta incompleta.');
      }
    }
    return List<ActionArtifact>.unmodifiable(artifacts);
  }

  /// Consulta pontual usada para confirmar a exclusão de uma execução sem
  /// percorrer todos os artifacts de um repositório a cada build apagada.
  /// 404 representa ausência; outros erros precisam ser informados ao usuário.
  Future<ActionArtifact?> getArtifactById({
    required String repositoryFullName,
    required int artifactId,
  }) async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/repos/$repositoryFullName/actions/artifacts/$artifactId',
      );
      final raw = response.data;
      if (raw == null) throw const FormatException('Resposta de artifact vazia.');
      final artifact = ActionArtifact.fromJson(raw);
      if (artifact.id != artifactId) {
        throw const FormatException('O GitHub retornou um ID de artifact incompatível.');
      }
      return artifact;
    } on AppException catch (error) {
      if (error.httpStatus == 404) return null;
      rethrow;
    }
  }

  /// Busca sob demanda, somente quando a pessoa abre a seleção do APK.
  /// O artifact de metadados é um ZIP pequeno e separado do artifact do APK.
  Future<BuildManifest?> loadBuildManifest({
    required String repositoryFullName,
    required int runId,
    required String commitSha,
    List<ActionArtifact>? knownArtifacts,
  }) async {
    final artifacts = knownArtifacts ?? await listArtifactsForRun(
      repositoryFullName: repositoryFullName,
      runId: runId,
    );
    final available = artifacts.where((item) => !item.expired &&
        (item.name == 'build-info' || item.name.startsWith('build-info-')) &&
        item.sizeBytes < 1024 * 1024 && item.id > 0).toList();
    if (available.isEmpty) return null;
    final temporary = await getTemporaryDirectory();
    final download = File(p.join(temporary.path,
        'gm-build-info-$runId-${DateTime.now().microsecondsSinceEpoch}.zip'));
    try {
      await _client.downloadRedirectedFile(
        '/repos/$repositoryFullName/actions/artifacts/${available.first.id}/zip',
        download.path,
      );
      if (!await download.exists() || await download.length() > 2 * 1024 * 1024) {
        return null;
      }
      final input = InputFileStream(download.path);
      try {
        final zip = ZipDecoder().decodeStream(input, verify: true);
        for (final entry in zip) {
          if (!entry.isFile || entry.name != 'build-info.json' ||
              entry.size > 128 * 1024) continue;
          final bytes = entry.readBytes();
          if (bytes == null) return null;
          final parsed = jsonDecode(utf8.decode(bytes)) as Object?;
          return BuildManifest.parse(parsed,
              expectedRunId: runId, expectedCommit: commitSha);
        }
      } finally {
        input.closeSync();
      }
    } on Exception {
      // Metadados são opcionais: o seletor continua funcionando sem eles.
      return null;
    } finally {
      try { if (await download.exists()) await download.delete(); } catch (_) {}
    }
    return null;
  }

  Future<void> deleteArtifact({
    required String repositoryFullName,
    required int artifactId,
  }) =>
      _client.delete<void>(
        '/repos/$repositoryFullName/actions/artifacts/$artifactId',
      );

  Future<int> deleteArtifacts({
    required String repositoryFullName,
    required Iterable<int> artifactIds,
  }) async {
    var deleted = 0;
    for (final artifactId in artifactIds.toSet()) {
      await deleteArtifact(
        repositoryFullName: repositoryFullName,
        artifactId: artifactId,
      );
      deleted++;
    }
    return deleted;
  }

  Future<List<GitHubRelease>> listGitHubReleases(String repositoryFullName) async {
    final releases = <GitHubRelease>[];
    final seen = <int>{};
    for (var page = 1; page <= 100; page++) {
      final response = await _client.get<List<dynamic>>(
        '/repos/$repositoryFullName/releases',
        queryParameters: {'per_page': 100, 'page': page},
      );
      final raw = response.data;
      if (raw == null || raw.any((item) => item is! Map)) {
        throw const FormatException('Lista de Releases inválida.');
      }
      for (final item in raw) {
        final release = GitHubRelease.fromJson(Map<String, dynamic>.from(item as Map));
        if (!seen.add(release.id)) {
          throw const FormatException('Releases duplicadas; atualize a lista.');
        }
        releases.add(release);
      }
      if (raw.length < 100) return List<GitHubRelease>.unmodifiable(releases);
    }
    throw StateError('Lista de Releases incompleta; exclusão bloqueada.');
  }

  Future<void> deleteGitHubRelease({required String repositoryFullName,
    required int releaseId}) async {
    if (releaseId <= 0) throw ArgumentError.value(releaseId, 'releaseId');
    await _client.delete<void>('/repos/$repositoryFullName/releases/$releaseId');
  }

  Future<ReleaseDeletionResult> deleteGitHubReleases({
    required String repositoryFullName,
    required Iterable<GitHubRelease> releases,
    void Function(int completed, int total, String tag)? onProgress,
  }) async {
    final items = {for (final release in releases) release.id: release}.values.toList();
    final deleted = <int>{};
    final failures = <int, String>{};
    var completed = 0;
    for (final release in items) {
      onProgress?.call(completed, items.length, release.tagName);
      try {
        await deleteGitHubRelease(repositoryFullName: repositoryFullName, releaseId: release.id);
        deleted.add(release.id);
      } catch (error) {
        failures[release.id] = '${release.tagName}: ${_cleanupMessage(error)}';
      }
      completed++;
      onProgress?.call(completed, items.length, release.tagName);
    }
    return ReleaseDeletionResult(Set<int>.unmodifiable(deleted), Map<int, String>.unmodifiable(failures));
  }

  Future<List<ReleaseAsset>> listReleaseAssets(String repositoryFullName) async {
    final result = <ReleaseAsset>[];
    final seen = <int>{};
    for (var page = 1; page <= 100; page++) {
      final response = await _client.get<List<dynamic>>(
        '/repos/$repositoryFullName/releases',
        queryParameters: {'per_page': 100, 'page': page},
      );
      final releases = response.data;
      if (releases == null || releases.any((item) => item is! Map)) {
        throw const FormatException('Lista de Releases inválida.');
      }
      for (final rawRelease in releases) {
        if (rawRelease is! Map) continue;
        final release = Map<String, dynamic>.from(rawRelease);
        final tag = release['tag_name'] as String? ?? '';
        final published =
            DateTime.tryParse(release['published_at'] as String? ?? '');
        final releaseId = (release['id'] as num?)?.toInt() ?? 0;
        final releaseName = release['name'] as String? ?? tag;
        final targetCommitish = release['target_commitish'] as String? ?? '';
        final assets = release['assets'];
        if (releaseId <= 0 || !seen.add(releaseId) || assets is! List || assets.any((item) => item is! Map)) {
          throw const FormatException('Dados de Release incompletos ou duplicados.');
        }
        for (final rawAsset in assets) {
          if (rawAsset is! Map) continue;
          final asset = ReleaseAsset.fromJson(
            Map<String, dynamic>.from(rawAsset),
            tagName: tag,
            publishedAt: published,
            releaseId: releaseId,
            releaseName: releaseName,
            targetCommitish: targetCommitish,
          );
          if (asset.id <= 0) throw const FormatException('Anexo de Release sem ID válido.');
          result.add(asset);
        }
      }
      if (releases.length < 100) break;
      if (page == 100) throw StateError('Lista de Releases incompleta.');
    }
    result.sort(
      (a, b) => (b.publishedAt ?? DateTime.fromMillisecondsSinceEpoch(0))
          .compareTo(a.publishedAt ?? DateTime.fromMillisecondsSinceEpoch(0)),
    );
    return List<ReleaseAsset>.unmodifiable(result);
  }

  /// Consulta exata, inclusive pre-releases. Apenas HTTP 404 representa
  /// ausência; falhas de autorização, rede ou dados inválidos não são vazias.
  Future<Map<String, dynamic>?> _releaseByTag(String repo, String tag) async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/repos/$repo/releases/tags/${Uri.encodeComponent(tag)}',
      );
      final data = response.data;
      if (data == null || data['tag_name'] != tag) {
        throw const FormatException('Resposta de Release por tag incompatível.');
      }
      GitHubRelease.fromJson(data);
      return data;
    } on AppException catch (error) {
      if (error.httpStatus == 404) return null;
      rethrow;
    }
  }

  static List<ReleaseAsset> _assetsFromRelease(Map<String, dynamic> release) {
    final info = GitHubRelease.fromJson(release);
    if (info.draft) return const [];
    final raw = release['assets'] as List;
    return raw.map((item) {
      if (item is! Map) throw const FormatException('Anexo inválido.');
      final asset = ReleaseAsset.fromJson(Map<String, dynamic>.from(item),
        tagName: info.tagName, publishedAt: info.date, releaseId: info.id,
        releaseName: info.name,
        targetCommitish: release['target_commitish'] as String? ?? '');
      if (asset.id <= 0) throw const FormatException('Anexo sem ID válido.');
      return asset;
    }).toList(growable: false);
  }

  /// Tags são pistas de descoberta, não evidência de que uma Release existe.
  /// Limita consultas adicionais a oito tags recentes e evita polling contínuo.
  Future<List<String>> _recentReleaseTags(String repo) async {
    final tags = <String>{};
    final fromRuns = <String>{};
    Future<void> readTags() async {
      try {
        final response = await _client.get<List<dynamic>>('/repos/$repo/tags',
          queryParameters: {'per_page': 12}).timeout(const Duration(seconds: 6));
        for (final item in response.data ?? const []) {
          if (item is Map && item['name'] is String) {
            final tag = item['name'] as String;
            if (tag.isNotEmpty && tag.length <= 200) tags.add(tag);
          }
        }
      } catch (_) { /* Fonte auxiliar: a listagem oficial continua disponível. */ }
    }
    Future<void> readRuns() async {
      try {
        final response = await _client.get<Map<String, dynamic>>(
          '/repos/$repo/actions/runs', queryParameters: {'per_page': 5, 'status': 'success'},
        ).timeout(const Duration(seconds: 6));
        final runs = response.data?['workflow_runs'];
        if (runs is List) {
          for (final item in runs) {
            if (item is! Map) continue;
            final run = RepositoryWorkflowRun.fromJson(Map<String, dynamic>.from(item));
            fromRuns.addAll(_versionTags(run.detectedVersion));
          }
        }
      } catch (_) { /* Acesso a Actions pode não estar disponível. */ }
    }
    await Future.wait<void>([readTags(), readRuns()]);
    return {...?_buildTagHints[repo.toLowerCase()], ...fromRuns, ...tags}.toList(growable: false);
  }

  Future<List<Map<String, dynamic>>> _supplementalReleases(
      String repo, Set<String> knownTags) async {
    final hints = await _recentReleaseTags(repo);
    final missing = hints.where((tag) => !knownTags.contains(tag)).take(8);
    final results = await Future.wait(missing.map((tag) async {
      try {
        return await _releaseByTag(repo, tag).timeout(const Duration(seconds: 6));
      } catch (_) {
        // Descoberta auxiliar não invalida a resposta geral já recebida.
        return null;
      }
    }));
    return results.whereType<Map<String, dynamic>>().toList(growable: false);
  }

  /// Catálogo de download: complementa a coleção quando o GitHub ainda não
  /// indexou uma publicação. Não guarda resultados antigos em cache local.
  Future<List<ReleaseAsset>> discoverReleaseAssets(String repo) async {
    final listed = await listReleaseAssets(repo);
    final byId = {for (final asset in listed) asset.id: asset};
    final extra = await _supplementalReleases(repo, listed.map((a) => a.tagName).toSet());
    for (final release in extra) {
      for (final asset in _assetsFromRelease(release)) {
        byId[asset.id] = asset;
      }
    }
    final sorted = byId.values.toList()..sort((a, b) {
      final date = (b.publishedAt ?? DateTime.fromMillisecondsSinceEpoch(0))
          .compareTo(a.publishedAt ?? DateTime.fromMillisecondsSinceEpoch(0));
      return date != 0 ? date : b.id.compareTo(a.id);
    });
    return List<ReleaseAsset>.unmodifiable(sorted);
  }

  /// Inclui também publicações recentes que ainda não entraram na coleção.
  Future<List<GitHubRelease>> discoverGitHubReleases(String repo) async {
    final listed = await listGitHubReleases(repo);
    final byId = {for (final release in listed) release.id: release};
    final extra = await _supplementalReleases(repo, listed.map((r) => r.tagName).toSet());
    for (final raw in extra) {
      final release = GitHubRelease.fromJson(raw);
      byId[release.id] = release;
    }
    return List<GitHubRelease>.unmodifiable(byId.values);
  }

  Future<void> deleteReleaseAsset({
    required String repositoryFullName,
    required int assetId,
  }) =>
      _client.delete<void>(
        '/repos/$repositoryFullName/releases/assets/$assetId',
      );

  Future<List<ReleaseAsset>> findReleaseApksForBuild({
    required String repositoryFullName,
    required RepositoryWorkflowRun run,
  }) async {
    rememberSuccessfulBuild(repositoryFullName, run);
    final sha = run.headSha.trim().toLowerCase();
    if (sha.isEmpty) return const [];
    final resolvedTags = <String, String?>{};
    final matches = <int, ReleaseAsset>{};
    final version = _normalizedVersionToken(run.detectedVersion ?? '');
    Object? lookupError;

    Future<void> matchAssets(Iterable<ReleaseAsset> assets) async {
      for (final asset in assets.where((a) => a.isApk)) {
        final target = asset.targetCommitish.trim().toLowerCase();
        if (target == sha) {
          matches[asset.id] = asset;
          continue;
        }
        if (version == null || !_releaseMentionsVersion(asset, version)) continue;
        final tag = asset.tagName.trim();
        if (tag.isEmpty) continue;
        if (!resolvedTags.containsKey(tag)) {
          try {
            final response = await _client.get<Map<String, dynamic>>(
              '/repos/$repositoryFullName/commits/${Uri.encodeComponent(tag)}',
            );
            final actual = response.data?['sha'];
            if (actual is! String || actual.trim().isEmpty) {
              throw const FormatException('Commit da tag não identificado.');
            }
            resolvedTags[tag] = actual.trim().toLowerCase();
          } on AppException catch (error) {
            if (error.httpStatus != 404) lookupError = error;
            resolvedTags[tag] = null;
          } catch (error) {
            lookupError = error;
            resolvedTags[tag] = null;
          }
        }
        if (resolvedTags[tag] == sha) matches[asset.id] = asset;
      }
    }

    final candidates = _versionTags(run.detectedVersion);
    // Consulta direta antes da coleção. Pequena nova tentativa apenas para
    // versões conhecidas e builds bem-sucedidas sem APK encontrado.
    Future<void> lookupTags() async {
      for (final tag in candidates) {
        try {
          final release = await _releaseByTag(repositoryFullName, tag);
          if (release != null) {
            await matchAssets(_assetsFromRelease(release));
            if (matches.isNotEmpty) return;
          }
        } catch (error) { lookupError = error; }
      }
    }
    await lookupTags();
    if (matches.isNotEmpty) return List<ReleaseAsset>.unmodifiable(matches.values);
    try {
      await matchAssets(await listReleaseAssets(repositoryFullName));
    } catch (error) { lookupError = error; }
    if (matches.isEmpty && candidates.isNotEmpty && run.conclusion == 'success' &&
        lookupError == null) {
      await Future<void>.delayed(const Duration(milliseconds: 800));
      resolvedTags.clear();
      await lookupTags();
    }
    if (matches.isEmpty && lookupError != null) throw lookupError!;
    return List<ReleaseAsset>.unmodifiable(matches.values);
  }

  static List<String> _versionTags(String? value) {
    final version = _normalizedVersionToken(value ?? '');
    return version == null ? const [] : ['v$version', version];
  }

  static bool _releaseMentionsVersion(ReleaseAsset asset, String version) {
    return <String>[asset.tagName, asset.name, asset.releaseName]
        .map(_normalizedVersionToken).whereType<String>()
        .any((value) => value == version);
  }

  static String? _normalizedVersionToken(String value) {
    final match = RegExp(
      r'v?(\d+\.\d+\.\d+(?:-(?:alpha|beta|preview|pre|rc|dev)(?:[.-]\d+)*|-(?!source(?:\b|$))[A-Za-z0-9]+(?:\.[A-Za-z0-9]+)*)?)(?:\+[A-Za-z0-9.-]+)?',
      caseSensitive: false,
    ).firstMatch(value.trim());
    return match?.group(1)?.toLowerCase();
  }

  Future<ReleasePublishResult> publishArtifactAsRelease({
    required String repositoryFullName,
    required String targetCommitish,
    required ActionArtifact artifact,
    required String tagName,
    required String releaseName,
    required String notes,
    required bool makeLatest,
    required bool prerelease,
    void Function(String stage)? onProgress,
  }) async {
    if (artifact.expired) {
      throw const FormatException(
        'Este artifact expirou e não pode mais ser publicado em uma Release.',
      );
    }

    final tempRoot = await getTemporaryDirectory();
    final work = await Directory(
      p.join(
        tempRoot.path,
        'release-${artifact.id}-${DateTime.now().microsecondsSinceEpoch}',
      ),
    ).create(recursive: true);
    final artifactZip = File(p.join(work.path, 'artifact.zip'));
    File? apkFile;
    int? releaseId;

    try {
      onProgress?.call('Baixando o artifact do GitHub');
      await _client.downloadRedirectedFile(
        '/repos/$repositoryFullName/actions/artifacts/${artifact.id}/zip',
        artifactZip.path,
      );

      onProgress?.call('Localizando o APK dentro do artifact');
      final input = InputFileStream(artifactZip.path);
      try {
        final archive = ZipDecoder().decodeStream(input, verify: false);
        final apkEntries = archive
            .where(
              (entry) =>
                  entry.isFile && entry.name.toLowerCase().endsWith('.apk'),
            )
            .toList(growable: false);

        if (apkEntries.isNotEmpty) {
          final selected = apkEntries.firstWhere(
            (entry) {
              final lower = entry.name.toLowerCase();
              return lower.contains('universal') ||
                  (!lower.contains('arm64') &&
                      !lower.contains('armeabi') &&
                      !lower.contains('x86'));
            },
            orElse: () =>
                apkEntries.reduce((a, b) => a.size >= b.size ? a : b),
          );

          final bytes = selected.readBytes();
          if (bytes == null) {
            throw const FormatException(
              'Não foi possível extrair o APK do artifact.',
            );
          }
          final safeAssetName = _safeAssetName(selected.name.split('/').last);
          apkFile = File(p.join(work.path, safeAssetName));
          await apkFile.writeAsBytes(bytes, flush: true);
        } else {
          final names = archive
              .where((entry) => entry.isFile)
              .map((entry) => entry.name.replaceAll('\\', '/').toLowerCase())
              .toSet();
          final directApk = names.contains('androidmanifest.xml') &&
              (names.contains('classes.dex') ||
                  names.contains('resources.arsc'));
          if (!directApk) {
            throw const FormatException(
              'O artifact selecionado não contém um APK.',
            );
          }

          // upload-artifact v7 com archive:false já entregou o APK real.
          // Reutiliza o arquivo baixado em vez de descompactar/recompactar.
          final directName = artifact.name.toLowerCase().endsWith('.apk')
              ? artifact.name
              : 'app-release.apk';
          final safeAssetName = _safeAssetName(directName);
          apkFile = File(p.join(work.path, safeAssetName));
          await artifactZip.copy(apkFile.path);
        }
        archive.clearSync();
      } finally {
        input.closeSync();
      }

      onProgress?.call('Criando a Release no GitHub');
      final releaseResponse = await _client.post<Map<String, dynamic>>(
        '/repos/$repositoryFullName/releases',
        data: {
          'tag_name': tagName.trim(),
          'target_commitish': targetCommitish.trim(),
          'name': releaseName.trim(),
          'body': notes.trim(),
          'draft': false,
          'prerelease': prerelease,
          'make_latest': makeLatest ? 'true' : 'false',
        },
      );
      final release = releaseResponse.data ?? const <String, dynamic>{};
      releaseId = (release['id'] as num?)?.toInt();
      if (releaseId == null || releaseId <= 0) {
        throw const FormatException(
          'O GitHub criou uma resposta de Release inválida.',
        );
      }

      onProgress?.call('Enviando o APK para a Release');
      final fileLength = await apkFile.length();
      final assetName = p.basename(apkFile.path);
      await _client.uploadBinary<Map<String, dynamic>>(
        url:
            'https://uploads.github.com/repos/$repositoryFullName/releases/$releaseId/assets',
        stream: apkFile.openRead(),
        contentLength: fileLength,
        contentType: 'application/vnd.android.package-archive',
        queryParameters: {'name': assetName},
      );

      return ReleasePublishResult(
        tagName: tagName.trim(),
        releaseName: releaseName.trim(),
        assetName: assetName,
        htmlUrl: release['html_url'] as String? ?? '',
      );
    } catch (_) {
      if (releaseId != null) {
        try {
          await _client.delete<void>(
            '/repos/$repositoryFullName/releases/$releaseId',
          );
        } catch (_) {
          // A falha original é mais importante; rollback é apenas proteção.
        }
      }
      rethrow;
    } finally {
      if (await work.exists()) {
        await work.delete(recursive: true);
      }
    }
  }

  /// Exclui saídas APK antigas sem apagar a mais recente de cada origem.
  ///
  /// Artifacts do Actions e APKs anexados a Releases são recursos diferentes
  /// no GitHub. A limpeza precisa tratar os dois grupos separadamente; caso
  /// contrário, a opção "Excluir APKs anteriores" pode parecer não funcionar
  /// quando os APKs antigos foram publicados como assets de Release.
  Future<OlderApkCleanupResult> deleteOlderApkOutputs(
    String repositoryFullName, {
    List<ActionArtifact>? artifactsSnapshot,
    List<ReleaseAsset>? releaseAssetsSnapshot,
    void Function(String stage)? onProgress,
  }) async {
    final warnings = <String>[];
    var artifactsDeleted = 0;
    var releaseAssetsDeleted = 0;

    try {
      final artifacts = artifactsSnapshot ?? await listArtifacts(repositoryFullName);
      final apks = artifacts
          .where((item) => item.likelyContainsApk)
          .toList(growable: false);
      if (apks.length > 1) {
        // A lista já vem ordenada do mais recente para o mais antigo. Quando
        // houver um artifact ativo, preservamos toda a saída APK do mesmo run;
        // se todos expiraram, usamos o run do registro mais recente.
        final keep = apks.firstWhere(
          (item) => !item.expired,
          orElse: () => apks.first,
        );
        final keepRunId = keep.workflowRunId;
        for (final artifact in apks.where(
          (item) => keepRunId != null
              ? item.workflowRunId != keepRunId
              : item.id != keep.id,
        )) {
          try {
            onProgress?.call('Excluindo artifact ${artifact.name}');
            await deleteArtifact(
              repositoryFullName: repositoryFullName,
              artifactId: artifact.id,
            );
            artifactsDeleted++;
          } catch (error) {
            warnings.add(
              'Não foi possível excluir o artifact ${artifact.name}: ${_cleanupMessage(error)}',
            );
          }
        }
      }
    } catch (error) {
      warnings.add(
        'Não foi possível listar os artifacts para limpeza: ${_cleanupMessage(error)}',
      );
    }

    try {
      final releaseAssets = (releaseAssetsSnapshot ??
              await listReleaseAssets(repositoryFullName))
          .where((item) => item.isApk)
          .toList(growable: false);
      final releaseGroups = groupReleaseAssets(releaseAssets);
      if (releaseGroups.length > 1) {
        // Mantém todas as variantes da versão mais recente. Isso também
        // funciona em projetos que acumulam várias versões dentro de uma única
        // Release/tag fixa, pois o agrupamento considera a versão do asset.
        final keepIds = releaseGroups.first.assets.map((asset) => asset.id).toSet();
        for (final asset in releaseAssets.where(
          (item) => !keepIds.contains(item.id),
        )) {
          try {
            onProgress?.call('Excluindo APK ${asset.name}');
            await deleteReleaseAsset(
              repositoryFullName: repositoryFullName,
              assetId: asset.id,
            );
            releaseAssetsDeleted++;
          } catch (error) {
            warnings.add(
              'Não foi possível excluir o APK ${asset.name} da Release ${asset.tagName}: ${_cleanupMessage(error)}',
            );
          }
        }
      }
    } catch (error) {
      warnings.add(
        'Não foi possível listar os APKs de Release para limpeza: ${_cleanupMessage(error)}',
      );
    }

    return OlderApkCleanupResult(
      artifactsDeleted: artifactsDeleted,
      releaseAssetsDeleted: releaseAssetsDeleted,
      warnings: List<String>.unmodifiable(warnings),
    );
  }

  /// Mantido por compatibilidade com chamadas antigas.
  Future<int> deleteOlderApkArtifacts(String repositoryFullName) async {
    final result = await deleteOlderApkOutputs(repositoryFullName);
    return result.artifactsDeleted;
  }

  static String _cleanupMessage(Object error) {
    if (error is AppException) {
      return [error.message, if (error.httpStatus != null) 'HTTP ${error.httpStatus}',
        if (error.apiMessage?.isNotEmpty == true) error.apiMessage!].join(' • ');
    }
    final value = error.toString().trim();
    return value.isEmpty ? 'falha não identificada' : value;
  }

  static String _safeAssetName(String value) {
    final cleaned = value
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '-')
        .replaceAll(RegExp(r'\s+'), '-')
        .trim();
    return cleaned.isEmpty ? 'app-release.apk' : cleaned;
  }
}
