import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:github_manager/core/platform/platform_actions.dart';
import 'package:github_manager/core/widgets/installed_version_banner.dart';

import 'core_config.dart';
import 'core_service.dart';

final _core = AlSistemasCore.instance;

Future<void> _open(BuildContext context, String url) async {
  if (!CoreConfig.https(url) && !url.startsWith('mailto:')) return;
  try { await PlatformActions.openUri(url); } catch (_) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Não foi possível abrir o link.')));
  }
}
Future<void> _share(BuildContext context) async {
  try { await PlatformActions.shareText('${_core.brand} • Apoio voluntário\nChave Pix (e-mail): ${_core.pix}\n${_core.local.section('contacts')['website']}'); }
  catch (_) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Não foi possível compartilhar.'))); }
}
Widget _logo() => Image.asset('assets/al_app_icon.png', width: 48, height: 48, errorBuilder: (_, _, _) => const Icon(Icons.apps, size: 42));
Widget _contact(BuildContext c, IconData icon, String label, String url) => OutlinedButton.icon(onPressed: () => _open(c, url), icon: Icon(icon, size: 18), label: Text(label));
Widget _pix(BuildContext c) => const _PixCopyTile();
class _PixCopyTile extends StatefulWidget {
  const _PixCopyTile();
  @override State<_PixCopyTile> createState() => _PixCopyTileState();
}
class _PixCopyTileState extends State<_PixCopyTile> {
  String? feedback;
  Future<void> _copy() async {
    try {
      await Clipboard.setData(ClipboardData(text: _core.pix));
      if (mounted) setState(() => feedback = 'Chave Pix copiada.');
    } catch (_) {
      if (mounted) setState(() => feedback = 'Não foi possível copiar.');
    }
  }
  @override Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start, children: [
      ListTile(contentPadding: EdgeInsets.zero, title: const Text('Chave Pix • e-mail'),
        subtitle: SelectableText(_core.pix), trailing: IconButton(tooltip: 'Copiar chave Pix', onPressed: _copy, icon: const Icon(Icons.copy_outlined))),
      if (feedback != null) Semantics(liveRegion: true, child: Text(feedback!, style: Theme.of(context).textTheme.bodySmall)),
    ]);
}
Future<void> showSupport(BuildContext context) async {
  await _core.initialize();
  if (!context.mounted) return;
  await showDialog<void>(context: context, builder: (c) => AlertDialog(
    icon: const Icon(Icons.volunteer_activism_outlined), title: Text('Apoie a ${_core.brand}'), scrollable: true,
    content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Ajude a manter nossos projetos vivos. Sua contribuição incentiva novos recursos, melhorias e ferramentas independentes. Obrigado por fazer parte dessa história!'),
      const SizedBox(height: 8), _pix(c), const Text('Contribuição totalmente voluntária. QR Code e Pix Copia e Cola ainda não configurados.'),
      Wrap(spacing: 6, children: [
        OutlinedButton.icon(onPressed: () => _share(c), icon: const Icon(Icons.share_outlined), label: const Text('Compartilhar')),
        _contact(c, Icons.language, 'Site', _core.local.section('contacts')['website'] as String),
        _contact(c, Icons.chat_outlined, 'WhatsApp', _core.local.section('contacts')['whatsappUrl'] as String),
        TextButton(onPressed: () async { Navigator.of(c).pop(); if (context.mounted) await showSupporters(context); }, child: const Text('Apoiadores')),
      ]),
    ]), actions: [TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Fechar'))],
  ));
}
Future<void> showSupporters(BuildContext context) async {
  await _core.initialize(); if (!context.mounted) return;
  final entries = _core.config.entries('supporters').where((s) => s['projectId'] == null || s['projectId'] == _core.appId || s['projectId'] == '*').toList();
  await showDialog<void>(context: context, builder: (c) => AlertDialog(title: const Text('Mural de apoiadores'), scrollable: true,
    content: entries.isEmpty ? const Text('Seja um dos primeiros a apoiar nossos projetos e fazer parte dessa história.') : Column(mainAxisSize: MainAxisSize.min, children: [for (final s in entries) ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.favorite_border), title: Text(s['name'].toString()), subtitle: Text([s['projectId'] == _core.appId ? _core.appName : 'AL Sistemas', if (s['message'] != null) s['message'], if (s['date'] != null) s['date'].toString().split('T').first].join('\n')))]), actions: [TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Fechar'))]));
}
Widget _catalogIcon(Map<String,dynamic> app) {
  final url = app['iconUrl'];
  final portal = Uri.tryParse(_core.local.section('contacts')['website'] as String);
  if (CoreConfig.https(url) && Uri.parse(url as String).host == portal?.host) {
    return Image.network(url as String, width: 36, height: 36, fit: BoxFit.contain,
      cacheWidth: 72, cacheHeight: 72, errorBuilder: (_, _, _) => const Icon(Icons.apps));
  }
  return const Icon(Icons.apps);
}
Future<void> showProjects(BuildContext context) async {
  await _core.initialize(); if (!context.mounted) return;
  final entries = _core.config.entries('applications').where((a) => a['id'] != _core.appId);
  await showDialog<void>(context: context, builder: (c) => AlertDialog(title: const Text('Outros aplicativos'), scrollable: true,
    content: Column(mainAxisSize: MainAxisSize.min, children: [
      if (entries.isEmpty) const Text('Conheça os projetos no portal institucional. O catálogo integrado estará disponível quando a API for configurada.'),
      for (final a in entries) ListTile(contentPadding: EdgeInsets.zero, leading: _catalogIcon(a), title: Text(a['name'].toString()), subtitle: Text([a['description'], a['platform'], a['version']].whereType<String>().join(' • ')), onTap: () => _open(c, a['url'] as String), trailing: a['downloadUrl'] == null ? null : IconButton(tooltip: 'Download oficial', onPressed: () => _open(c, a['downloadUrl'] as String), icon: const Icon(Icons.download_outlined))),
      _contact(c, Icons.language, 'Portal AL Sistemas', _core.contact('website')),
    ]), actions: [TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Fechar'))]));
}
Future<void> showAnnouncement(BuildContext context, Map<String,dynamic> a) async {
  final result = await showDialog<bool>(context: context, builder: (c) => AlertDialog(title: Text(a['title'] as String), scrollable: true,
    content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [Text(a['message'] as String), if (a['url'] != null) _contact(c, Icons.open_in_new, 'Saiba mais', a['url'] as String)]),
    actions: [TextButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Dispensar')), FilledButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Continuar'))]));
  await _core.markAnnouncement(a['id'] as String, dismissed: result == true);
}
class AnnouncementsScreen extends StatefulWidget {
  const AnnouncementsScreen({super.key});
  @override State<AnnouncementsScreen> createState() => _AnnouncementsScreenState();
}
class _AnnouncementsScreenState extends State<AnnouncementsScreen> {
  @override Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Comunicados')), body: ListenableBuilder(listenable: _core, builder: (c, _) {
    final entries = _core.announcements();
    return ListView(padding: const EdgeInsets.all(12), children: [
      if (entries.isEmpty) const ListTile(title: Text('Nenhum comunicado disponível.')),
      for (final a in entries) FutureBuilder<Map<String,dynamic>>(future: _core.announcementState(a['id'] as String), builder: (c, snap) => ListTile(leading: Icon(snap.data?['seenAt'] == null ? Icons.mark_email_unread_outlined : Icons.drafts_outlined), title: Text(a['title'] as String), subtitle: Text([if (a['type'] is String) a['type'], snap.data?['dismissed'] == true ? 'Dispensado' : snap.data?['seenAt'] == null ? 'Não lido' : 'Lido'].join(' • ')), onTap: () => showAnnouncement(c, a))),
    ]);
  }));
}
Future<bool> showInstitutionalStartup(BuildContext context, {required String version, required String? previous, required bool Function() mayPresent}) async {
  await _core.initialize(); if (!context.mounted) return false;
  final welcome = previous == null;
  if (welcome && _core.appConfig['welcomeEnabled'] == false) return true;
  final notes = welcome ? null : await _core.releaseNotes(version.split('+').first);
  if (!context.mounted || !mayPresent()) return false;
  final action = await showDialog<String>(context: context, builder: (c) => AlertDialog(
    icon: _logo(), title: Text(welcome ? 'Bem-vindo ao ${_core.appName}!' : 'Novidades da atualização'), scrollable: true,
    content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${_core.brand} • ${_core.developer}', style: Theme.of(c).textTheme.titleSmall),
      const SizedBox(height: 8),
      if (welcome) Text(CoreConfig.text(_core.appConfig['welcomeMessage'], 2000) ? _core.appConfig['welcomeMessage'] as String : 'Este projeto é desenvolvido de forma independente por ${_core.developer}, através da ${_core.brand}. Se este aplicativo é útil para você, considere apoiar seu desenvolvimento. Qualquer contribuição é bem-vinda e totalmente voluntária.'),
      if (!welcome) ...[Text('$previous → $version'), const SizedBox(height: 8), Text(notes ?? 'Notas oficiais indisponíveis nesta instalação.'), TextButton.icon(onPressed: () => _open(c, '${_core.repository}/releases'), icon: const Icon(Icons.history), label: const Text('Histórico completo')), const Text('Se desejar, apoie o desenvolvimento independente.')],
      _pix(c),
    ]), actions: [TextButton(onPressed: () => Navigator.of(c).pop('support'), child: Text(welcome ? 'Apoiar o projeto' : 'Apoiar')), FilledButton(key: const ValueKey('whats_new_continue'), onPressed: () => Navigator.of(c).pop('continue'), child: const Text('Continuar'))],
  ));
  if (action == 'support' && context.mounted) await showSupport(context);
  return true;
}
class AlAboutScreen extends StatefulWidget {
  const AlAboutScreen({required this.checkUpdates, super.key});
  final VoidCallback checkUpdates;
  @override State<AlAboutScreen> createState() => _AlAboutScreenState();
}
class _AlAboutScreenState extends State<AlAboutScreen> {
  late final Future<void> _ready = _core.initialize();
  late final Future<AndroidDeviceInfo> _device = PlatformActions.getAndroidDeviceInfo();
  @override Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Sobre')), body: FutureBuilder<void>(future: _ready, builder: (c, snapshot) {
    if (snapshot.hasError) return const Center(child: Text('Informações indisponíveis.'));
    if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
    return ListenableBuilder(listenable: _core, builder: (c, _) => ListView(padding: const EdgeInsets.all(12), children: [
      Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [Row(children: [_logo(), const SizedBox(width: 12), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(_core.appName, style: Theme.of(c).textTheme.titleLarge), FutureBuilder<String>(future: InstalledVersionBanner.versionLabel, builder: (_, s) => Text(s.data ?? 'Versão instalada')), Text('${_core.brand} • ${_core.developer}'), const Text('Desenvolvimento independente • Brasil')]))]), const SizedBox(height: 8), Text('${_core.project['framework']} / ${_core.project['language']} • Android'), FutureBuilder<AndroidDeviceInfo>(future: _device, builder: (_, s) => Text(s.data == null ? 'ABI do dispositivo: não identificada' : 'ABI do dispositivo: ${s.data!.primaryAbi}')), Wrap(spacing: 6, children: [_contact(c, Icons.language, 'Site', _core.contact('website')), _contact(c, Icons.person_outline, 'Desenvolvedor', _core.contact('developerWebsite')), _contact(c, Icons.code, 'GitHub', _core.repository), _contact(c, Icons.chat_outlined, 'WhatsApp', _core.contact('whatsappUrl')), _contact(c, Icons.email_outlined, 'E-mail', 'mailto:${_core.contact('email')}')])]))),
      _tile(Icons.volunteer_activism_outlined, 'Central de doações', () => showSupport(c)),
      _tile(Icons.favorite_border, 'Mural de apoiadores', () => showSupporters(c)),
      _tile(Icons.apps, 'Outros aplicativos', () => showProjects(c)),
      _tile(Icons.campaign_outlined, 'Comunicados', () => Navigator.of(c).push(MaterialPageRoute<void>(builder: (_) => const AnnouncementsScreen()))),
      _tile(Icons.history, 'Histórico de versões', () => _open(c, '${_core.repository}/releases')),
      _tile(Icons.system_update, 'Verificar atualizações', widget.checkUpdates),
      _tile(Icons.lightbulb_outline, 'Enviar sugestões', () => _open(c, 'mailto:${_core.contact('email')}?subject=Sugestao%20GitHub%20Manager')),
      _tile(Icons.bug_report_outlined, 'Comunicar problemas', () => _open(c, '${_core.repository}/issues')),
      if (CoreConfig.https(_core.appConfig['privacyUrl'])) _tile(Icons.privacy_tip_outlined, 'Política de privacidade', () => _open(c, _core.appConfig['privacyUrl'] as String)),
      _tile(Icons.description_outlined, 'Licenças de terceiros', () => showLicensePage(context: c, applicationName: _core.appName, applicationVersion: _core.version)),
      FutureBuilder<bool>(future: _core.optionalMessages(), builder: (_, s) => SwitchListTile(title: const Text('Comunicados opcionais'), subtitle: const Text('Lembretes de doação desativados'), value: s.data ?? true, onChanged: s.hasData ? (v) => _core.setOptionalMessages(v) : null)),
      ListTile(leading: const Icon(Icons.refresh), title: const Text('Atualizar informações'), subtitle: Text(_core.status), trailing: _core.refreshing ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)) : null, onTap: _core.refreshing ? null : () => _core.refresh(manual: true)),
      Padding(padding: const EdgeInsets.all(12), child: Text('© ${DateTime.now().year} ${_core.brand} • Projeto independente, sem afiliação com o GitHub.', textAlign: TextAlign.center)),
    ]));
  }));
  Widget _tile(IconData icon, String title, VoidCallback action) => ListTile(leading: Icon(icon), title: Text(title), trailing: const Icon(Icons.chevron_right), onTap: action, dense: true);
}
