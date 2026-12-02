import 'dart:convert';

/// Versioned, data-only contract. Payment information is never taken from the
/// network until a verifiable signing scheme is implemented.
class CoreConfig {
  CoreConfig(this.data);
  final Map<String, dynamic> data;
  Map<String, dynamic> section(String key) => map(data[key]);
  List<Map<String, dynamic>> entries(String key) =>
      (data[key] as List? ?? []).map(map).toList(growable: false);
  static Map<String, dynamic> map(Object? value) => value is Map
      ? Map<String, dynamic>.from(value) : <String, dynamic>{};
  static bool https(Object? value) {
    if (value is! String || value.length > 2048) return false;
    final uri = Uri.tryParse(value);
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty &&
        uri.userInfo.isEmpty;
  }
  static bool text(Object? value, [int max = 500]) =>
      value is String && value.trim().isNotEmpty && value.length <= max;
  static DateTime? date(Object? value) => value is String &&
      RegExp(r'T.*(?:Z|[+-]\d\d:\d\d)$').hasMatch(value)
      ? DateTime.tryParse(value) : null;
  static int compareVersions(String a, String b) {
    final x = a.split('+').first.split('.').map(int.parse).toList();
    final y = b.split('+').first.split('.').map(int.parse).toList();
    for (var i = 0; i < 3; i++) {
      final c = x[i].compareTo(y[i]);
      if (c != 0) return c;
    }
    return 0;
  }
  static bool version(Object? v) => v is String &&
      RegExp(r'^\d{1,9}\.\d{1,9}\.\d{1,9}$').hasMatch(v);
  static CoreConfig validate(Object? raw, CoreConfig trusted) {
    final m = map(raw);
    if (m['schemaVersion'] != 1 || m['configVersion'] is! int ||
        (m['configVersion'] as int) < 1 || date(m['updatedAt']) == null) {
      throw const FormatException('Contrato incompatível');
    }
    for (final key in ['organization', 'developer', 'contacts', 'donations', 'appConfig', 'preferences']) {
      if (m[key] is! Map) throw FormatException('Campo inválido: $key');
    }
    final contacts = map(m['contacts']);
    for (final key in ['website', 'developerWebsite', 'whatsappUrl']) {
      if (!https(contacts[key])) throw const FormatException('Contato inválido');
    }
    if (!text(contacts['email'], 254) || !RegExp(r'^[^\s@?&#]+@[^\s@?&#]+\.[^\s@?&#]+$').hasMatch(contacts['email'] as String)) {
      throw const FormatException('E-mail inválido');
    }
    if (!text(map(m['organization'])['name']) || !text(map(m['developer'])['name'])) {
      throw const FormatException('Identidade inválida');
    }
    for (final key in ['supporters', 'applications', 'announcements']) {
      final list = m[key];
      if (list is! List || list.length > 300 || list.any((e) => e is! Map)) {
        throw FormatException('Lista inválida: $key');
      }
    }
    for (final app in map(m['appConfig']).values) {
      if (app is! Map) throw const FormatException('Configuração de app inválida');
      for (final key in ['welcomeEnabled', 'announcementsEnabled']) {
        if (app[key] != null && app[key] is! bool) throw const FormatException('Flag inválida');
      }
      if (app['welcomeMessage'] != null && !text(app['welcomeMessage'], 2000)) throw const FormatException('Boas-vindas inválidas');
      if (app['privacyUrl'] != null && !https(app['privacyUrl'])) throw const FormatException('Link inválido');
    }
    final ids = <String>{};
    for (final a in (m['announcements'] as List).map(map)) {
      if (!text(a['id'], 100) || !ids.add(a['id'] as String) ||
          !text(a['title']) || !text(a['message'], 10000) ||
          date(a['publishedAt']) == null || date(a['expiresAt']) == null ||
          !date(a['expiresAt'])!.isAfter(date(a['publishedAt'])!) ||
          !['once', 'daily', 'manual'].contains(a['frequency']) ||
          !['low', 'normal', 'high'].contains(a['priority']) ||
          a['targets'] is! List || (a['targets'] as List).any((e) => !text(e, 200)) ||
          (a['url'] != null && !https(a['url'])) ||
          (a['minVersion'] != null && !version(a['minVersion'])) ||
          (a['maxVersion'] != null && !version(a['maxVersion']))) {
        throw const FormatException('Comunicado inválido');
      }
    }
    for (final a in (m['applications'] as List).map(map)) {
      if (!text(a['id']) || !text(a['name']) || !https(a['url']) ||
          (a['downloadUrl'] != null && !https(a['downloadUrl'])) ||
          (a['iconUrl'] != null && !https(a['iconUrl']))) {
        throw const FormatException('Aplicativo inválido');
      }
    }
    // Apenas registros com consentimento explícito; nunca conservar dados bancários/valores.
    m['supporters'] = (m['supporters'] as List).map(map)
        .where((s) => s['publicConsent'] == true)
        .map((s) => <String, dynamic>{
          'name': s['anonymous'] == true ? 'Apoiador anônimo' : (text(s['name']) ? s['name'] : 'Apoiador anônimo'),
          if (text(s['projectId'])) 'projectId': s['projectId'],
          if (text(s['message'], 1000)) 'message': s['message'],
          if (s['dateConsent'] == true && date(s['date']) != null) 'date': s['date'],
          'publicConsent': true, 'anonymous': s['anonymous'] == true, 'dateConsent': s['dateConsent'] == true,
        }).toList();
    // Never trust remote payment fields, even in the persisted cache.
    m['donations'] = trusted.section('donations');
    return CoreConfig(m);
  }
  static CoreConfig fromJson(String raw) => CoreConfig(map(jsonDecode(raw)));
}
