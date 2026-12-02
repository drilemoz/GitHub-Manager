class GitHubRelease {
  const GitHubRelease({required this.id, required this.tagName,
    required this.name, required this.date, required this.assetCount,
    required this.draft, required this.prerelease});

  final int id;
  final String tagName;
  final String name;
  final DateTime? date;
  final int assetCount;
  final bool draft;
  final bool prerelease;

  factory GitHubRelease.fromJson(Map<String, dynamic> json) {
    final id = (json['id'] as num?)?.toInt() ?? 0;
    final tag = json['tag_name'];
    final assets = json['assets'];
    if (id <= 0 || tag is! String || tag.isEmpty || assets is! List) {
      throw const FormatException('Release inválida; atualize a lista antes de excluir.');
    }
    return GitHubRelease(id: id, tagName: tag,
      name: json['name'] as String? ?? tag,
      date: DateTime.tryParse((json['published_at'] ?? json['created_at'] ?? '') as String),
      assetCount: assets.length, draft: json['draft'] == true,
      prerelease: json['prerelease'] == true);
  }
}

/// Conserva a publicação mais recente pela data; datas desconhecidas não são
/// selecionadas automaticamente. Seleção manual continua disponível.
Set<int> olderReleaseIds(Iterable<GitHubRelease> releases) {
  final items = releases.where((r) => r.date != null && !r.draft).toList()
    ..sort((a, b) {
      final order = b.date!.compareTo(a.date!);
      return order != 0 ? order : b.id.compareTo(a.id);
    });
  if (items.isEmpty) return <int>{};
  return items.skip(1).map((r) => r.id).toSet();
}

class ReleaseDeletionResult {
  const ReleaseDeletionResult(this.deletedIds, this.failures);
  final Set<int> deletedIds;
  final Map<int, String> failures;
}
