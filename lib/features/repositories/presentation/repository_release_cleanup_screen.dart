import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:github_manager/core/errors/app_exception.dart';
import 'package:github_manager/features/builds/data/artifact_service.dart';
import 'package:github_manager/features/builds/domain/action_artifact.dart';
import 'package:github_manager/features/builds/domain/github_release.dart';
import 'package:github_manager/features/builds/domain/release_asset.dart';
import 'package:github_manager/features/builds/presentation/build_providers.dart';

String _errorText(Object error) => error is AppException
    ? '${error.message}${error.httpStatus == null ? '' : ' (HTTP ${error.httpStatus})'}'
    : error.toString();

class RepositoryReleaseCleanupScreen extends ConsumerStatefulWidget {
  const RepositoryReleaseCleanupScreen({required this.repositoryFullName, super.key});
  final String repositoryFullName;

  @override
  ConsumerState<RepositoryReleaseCleanupScreen> createState() => _ReleaseCleanupState();
}

class _ReleaseCleanupState extends ConsumerState<RepositoryReleaseCleanupScreen> {
  List<GitHubRelease> _items = const [];
  final Set<int> _selected = {};
  bool _loading = true;
  bool _deleting = false;
  String? _error;
  String? _summary;
  List<String> _failures = const [];
  int _completed = 0;
  int _total = 0;
  String _stage = '';

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() { _loading = true; _error = null; });
    try {
      final result = await ref.read(artifactServiceProvider).discoverGitHubReleases(widget.repositoryFullName);
      if (!mounted) return;
      final items = result.toList()..sort((a, b) {
        final order = (b.date ?? DateTime.fromMillisecondsSinceEpoch(0))
            .compareTo(a.date ?? DateTime.fromMillisecondsSinceEpoch(0));
        return order != 0 ? order : b.id.compareTo(a.id);
      });
      setState(() {
        _items = items;
        _selected.retainAll(items.map((item) => item.id).toSet());
        _loading = false;
      });
    } catch (error) {
      if (mounted) setState(() { _error = _errorText(error); _loading = false; });
    }
  }

  bool get _ready => !_loading && !_deleting && _error == null;

  Future<void> _delete() async {
    if (!_ready || _selected.isEmpty) return;
    final targets = _items.where((r) => _selected.contains(r.id)).toList(growable: false);
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text('Excluir ${targets.length} Release(s)?'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('As publicações, notas e todos os arquivos anexados (inclusive APKs e outros formatos) serão removidos permanentemente. Tags Git, código-fonte, builds e arquivos no celular serão mantidos.'),
        if (targets.length == _items.length) const Padding(padding: EdgeInsets.only(top: 8), child: Text('Atenção: todas as Releases, inclusive a mais recente, foram selecionadas. A atualização dos aplicativos pode ficar indisponível.')),
        const SizedBox(height: 8),
        for (final item in targets) Text('• ${item.tagName}'),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Excluir Releases'))],
    ));
    if (confirmed != true || !mounted || !_ready) return;
    setState(() { _deleting = true; _completed = 0; _total = targets.length;
      _stage = ''; _summary = null; _failures = const []; });
    try {
      final result = await ref.read(artifactServiceProvider).deleteGitHubReleases(
        repositoryFullName: widget.repositoryFullName, releases: targets,
        onProgress: (done, total, tag) {
          if (mounted) setState(() { _completed = done; _total = total; _stage = tag; });
        },
      );
      if (!mounted) return;
      setState(() {
        _items = _items.where((item) => !result.deletedIds.contains(item.id)).toList();
        _selected.removeAll(result.deletedIds);
        _summary = '${result.deletedIds.length} Release(s) excluída(s). ${result.failures.length} falha(s).';
        _failures = result.failures.values.toList();
      });
      // Consultar novamente, sem considerar falhas como remoções confirmadas.
      await _reload();
    } catch (error) {
      if (mounted) setState(() { _summary = _errorText(error); });
      if (mounted) await _reload();
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_deleting,
    child: Scaffold(
      appBar: AppBar(title: const Text('Gerenciar Releases'), actions: [
        IconButton(onPressed: !_deleting && !_loading ? _reload : null,
          tooltip: 'Atualizar lista', icon: const Icon(Icons.refresh)),
      ]),
      body: SafeArea(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 4), child: Text(widget.repositoryFullName,
          style: Theme.of(context).textTheme.bodySmall)),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Wrap(spacing: 6, runSpacing: 4, children: [
          OutlinedButton.icon(onPressed: _ready && _items.isNotEmpty ? () => setState(() {
            _selected.addAll(_items.map((r) => r.id));
          }) : null, icon: const Icon(Icons.select_all), label: const Text('Selecionar tudo')),
          OutlinedButton(onPressed: _ready && _items.isNotEmpty ? () => setState(() {
            _selected..clear()..addAll(olderReleaseIds(_items));
          }) : null, child: const Text('Selecionar anteriores')),
          TextButton(onPressed: _ready && _selected.isNotEmpty ? () => setState(_selected.clear) : null,
            child: const Text('Limpar seleção')),
        ])),
        Padding(padding: const EdgeInsets.all(12), child: Text('${_selected.length} de ${_items.length} Releases selecionadas')),
        if (_loading) const LinearProgressIndicator(),
        if (_deleting) Padding(padding: const EdgeInsets.all(12), child: Column(children: [
          LinearProgressIndicator(value: _total == 0 ? null : _completed / _total),
          Text('$_completed / $_total • $_stage'),
        ])),
        if (_summary != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text(_summary!)),
        if (_error != null) Padding(padding: const EdgeInsets.all(12), child: Text(_error!)),
        Expanded(child: ListView.builder(padding: const EdgeInsets.only(bottom: 8),
          itemCount: _items.length + (_failures.isEmpty ? 0 : 1) + (!_loading && _error == null && _items.isEmpty ? 1 : 0),
          itemBuilder: (context, index) {
            if (_failures.isNotEmpty) {
              if (index == 0) return ExpansionTile(title: Text('${_failures.length} falha(s) — ver detalhes'),
                children: [for (final failure in _failures) ListTile(dense: true, title: Text(failure))]);
              index--;
            }
            if (_items.isEmpty) return const ListTile(title: Text('Nenhuma Release encontrada.'));
            final item = _items[index];
            return CheckboxListTile(dense: true, value: _selected.contains(item.id),
              onChanged: _ready ? (value) => setState(() {
                if (value == true) { _selected.add(item.id); } else { _selected.remove(item.id); }
              }) : null,
              title: Text(item.tagName),
              subtitle: Text('${item.name} • ${item.assetCount} anexo(s)${item.draft ? ' • Rascunho' : ''}${item.prerelease ? ' • Pré-release' : ''}${item.date == null ? '' : ' • ${item.date!.toLocal().toString().split(' ').first}'}'),
            );
          })),
        Padding(padding: const EdgeInsets.fromLTRB(12, 4, 12, 12), child: FilledButton.icon(
          onPressed: _ready && _selected.isNotEmpty ? _delete : null,
          icon: const Icon(Icons.delete_forever_outlined), label: Text('Excluir selecionadas (${_selected.length})'))),
      ])),
    ),
  );
}

/// Limpeza de APKs (não de Releases completas), com resultado por origem.
class OlderApkCleanupDialog extends StatefulWidget {
  const OlderApkCleanupDialog({required this.service, required this.repositoryFullName,
    required this.artifactsFuture, required this.releasesFuture, super.key});
  final ArtifactService service;
  final String repositoryFullName;
  final Future<List<ActionArtifact>> artifactsFuture;
  final Future<List<ReleaseAsset>> releasesFuture;
  @override
  State<OlderApkCleanupDialog> createState() => _OlderApkCleanupDialogState();
}
class _OlderApkCleanupDialogState extends State<OlderApkCleanupDialog> {
  String _stage = 'Consultando arquivos…';
  bool _busy = true;
  final List<String> _warnings = [];
  @override
  void initState() { super.initState(); _run(); }
  Future<void> _run() async {
    var artifacts = <ActionArtifact>[];
    var releases = <ReleaseAsset>[];
    // As origens são independentes: uma falha de Actions não impede limpar Releases.
    await Future.wait<void>([
      () async { try { artifacts = await widget.artifactsFuture; }
        catch (e) { _warnings.add('Artifacts: ${_errorText(e)}'); } }(),
      () async { try { releases = await widget.releasesFuture; }
        catch (e) { _warnings.add('Releases: ${_errorText(e)}'); } }(),
    ]);
    try {
      final result = await widget.service.deleteOlderApkOutputs(widget.repositoryFullName,
        artifactsSnapshot: artifacts, releaseAssetsSnapshot: releases,
        onProgress: (stage) { if (mounted) setState(() => _stage = stage); });
      _warnings.addAll(result.warnings);
      _stage = '${result.artifactsDeleted} artifact(s) e ${result.releaseAssetsDeleted} APK(s) de Release excluídos.';
    } catch (e) { _warnings.add(_errorText(e)); _stage = 'Limpeza não concluída.'; }
    if (mounted) setState(() => _busy = false);
  }
  @override
  Widget build(BuildContext context) => PopScope(canPop: !_busy, child: AlertDialog(
    title: Text(_busy ? 'Excluindo APKs anteriores' : 'Resultado da limpeza'),
    content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (_busy) const LinearProgressIndicator(),
      const SizedBox(height: 8), Text(_stage),
      if (!_busy && _warnings.isNotEmpty) ...[
        const SizedBox(height: 8), Text('${_warnings.length} falha(s):'),
        for (final warning in _warnings) Padding(padding: const EdgeInsets.only(top: 4), child: Text(warning)),
      ],
    ])),
    actions: [TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Fechar'))],
  ));
}
