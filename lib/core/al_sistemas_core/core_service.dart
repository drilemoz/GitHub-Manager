import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:github_manager/core/persistence/local_database.dart';

import 'core_config.dart';

class AlSistemasCore extends ChangeNotifier {
  AlSistemasCore._();
  static final instance = AlSistemasCore._();
  static const endpoint = String.fromEnvironment('AL_CORE_ENDPOINT');
  static const _prefix = 'al.core.';
  final _db = LocalDatabase.shared;
  late CoreConfig local;
  late CoreConfig config;
  late Map<String, dynamic> project;
  Future<void>? _initialization;
  bool refreshing = false;
  String status = 'Configuração local';
  String get appId => CoreConfig.map(project['android'])['applicationId'] as String;
  String get appName => project['displayName'] as String;
  String get version => project['version'] as String;
  Map<String, dynamic> get appConfig => {...localAppConfig, ...CoreConfig.map(config.section('appConfig')[appId])};
  Map<String, dynamic> get localAppConfig => CoreConfig.map(local.section('appConfig')[appId]);
  String get repository => localAppConfig['repository'] as String;
  String get pix => local.section('donations')['pixKey'] as String;
  String get brand => config.section('organization')['name'] as String;
  String get developer => config.section('developer')['name'] as String;
  String contact(String key) => config.section('contacts')[key] as String;
  Future<void> initialize() => _initialization ??= _load();
  Future<void> _load() async {
    local = CoreConfig.fromJson(await rootBundle.loadString('assets/al_sistemas_core.json'));
    config = local;
    project = CoreConfig.map(jsonDecode(await rootBundle.loadString('github-manager.json')));
    try {
      final cached = await _db.readJson('${_prefix}cache');
      if (cached != null && CoreConfig.https(endpoint)) {
        final valid = CoreConfig.validate(cached, local);
        if ((valid.data['configVersion'] as int) >= (local.data['configVersion'] as int)) {
          config = valid;
          status = 'Última configuração válida';
        }
      }
    } catch (_) { /* fallback local */ }
  }
  Future<void> refresh({bool manual = false}) async {
    await initialize();
    if (refreshing) return;
    if (!CoreConfig.https(endpoint)) {
      status = 'API ainda não configurada • modo local';
      notifyListeners();
      return;
    }
    refreshing = true;
    notifyListeners();
    HttpClient? client;
    try {
      final last = CoreConfig.date(await _db.readJson('${_prefix}attempt'));
      final elapsed = last == null ? null : DateTime.now().difference(last);
      if (elapsed != null && !elapsed.isNegative && elapsed < (manual ? const Duration(minutes: 1) : const Duration(hours: 24))) return;
      await _db.putJson('${_prefix}attempt', DateTime.now().toUtc().toIso8601String());
      final http = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      client = http;
      final raw = await (() async {
        final request = await http.getUrl(Uri.parse(endpoint));
        request.followRedirects = false;
        request.headers.set(HttpHeaders.acceptHeader, 'application/json');
        final response = await request.close();
        if (response.statusCode != 200) throw const FormatException('HTTP');
        final bytes = <int>[];
        await for (final chunk in response) {
          if (bytes.length + chunk.length > 512 * 1024) throw const FormatException('Configuração muito grande');
          bytes.addAll(chunk);
        }
        return jsonDecode(utf8.decode(bytes));
      })().timeout(const Duration(seconds: 15));
      final valid = CoreConfig.validate(raw, local);
      if ((valid.data['configVersion'] as int) < (config.data['configVersion'] as int)) throw const FormatException('Versão antiga');
      await _db.putJson('${_prefix}cache', valid.data);
      config = valid;
      status = 'Informações atualizadas';
    } catch (_) {
      status = 'Sem atualização • informações locais preservadas';
    } finally {
      client?.close(force: true);
      refreshing = false;
      notifyListeners();
    }
  }
  Future<bool> optionalMessages() async => await _db.readJson('${_prefix}optional') != false;
  Future<void> setOptionalMessages(bool value) async {
    await _db.putJson('${_prefix}optional', value);
    notifyListeners();
  }
  List<Map<String, dynamic>> announcements({DateTime? at}) {
    final now = at ?? DateTime.now();
    if (appConfig['announcementsEnabled'] == false) return [];
    return config.entries('announcements').where((a) {
      final start = CoreConfig.date(a['publishedAt']);
      final end = CoreConfig.date(a['expiresAt']);
      final targets = a['targets'];
      if (start == null || end == null || now.isBefore(start) || !now.isBefore(end) || targets is! List || !(targets.contains('*') || targets.contains(appId))) return false;
      if (a['minVersion'] != null && CoreConfig.compareVersions(version, a['minVersion'] as String) < 0) return false;
      if (a['maxVersion'] != null && CoreConfig.compareVersions(version, a['maxVersion'] as String) > 0) return false;
      return true;
    }).toList()..sort((a,b) => ['low','normal','high'].indexOf(b['priority'] as String).compareTo(['low','normal','high'].indexOf(a['priority'] as String)));
  }
  Future<Map<String,dynamic>> announcementState(String id) async => CoreConfig.map(await _db.readJson('${_prefix}notice.$id'));
  Future<void> markAnnouncement(String id, {bool dismissed = false}) async {
    await _db.putJson('${_prefix}notice.$id', {'seenAt': DateTime.now().toUtc().toIso8601String(), 'dismissed': dismissed});
    notifyListeners();
  }
  Future<Map<String,dynamic>?> nextAnnouncement() async {
    if (!await optionalMessages()) return null;
    for (final a in announcements()) {
      if (a['frequency'] == 'manual') continue;
      final state = await announcementState(a['id'] as String);
      if (state['dismissed'] == true) continue;
      final seen = CoreConfig.date(state['seenAt']);
      if (seen == null || (a['frequency'] == 'daily' && DateTime.now().difference(seen) >= const Duration(hours: 24))) return a;
    }
    return null;
  }
  Future<void> saveRelease(String version, String notes) async {
    if (CoreConfig.version(version) && notes.trim().isNotEmpty) {
      await _db.putJson('${_prefix}release.$version', notes.length > 24000 ? notes.substring(0,24000) : notes);
    }
  }
  Future<String?> releaseNotes(String version) async {
    final cached = await _db.readJson('${_prefix}release.$version');
    if (cached is String && cached.trim().isNotEmpty) return cached;
    try { return await rootBundle.loadString('docs/RELEASE_$version.md'); } catch (_) { return null; }
  }
}
