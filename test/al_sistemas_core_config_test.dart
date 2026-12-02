import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:github_manager/core/al_sistemas_core/core_config.dart';

void main() {
  final trusted = CoreConfig.fromJson(File('assets/al_sistemas_core.json').readAsStringSync());
  Map<String, dynamic> remote() => CoreConfig.map(jsonDecode(jsonEncode(trusted.data)));

  test('local contract valid, offline payment trusted', () {
    expect(CoreConfig.validate(remote(), trusted).section('donations')['pixKey'], 'drilemoz@gmail.com');
  });
  test('remote Pix, payload and QR ignored', () {
    final input = remote()..['donations'] = {'pixKey':'attacker@example.org', 'pixPayload':'fake', 'qrCodeUrl':'https://example.org/fake.png'};
    final result = CoreConfig.validate(input, trusted).section('donations');
    expect(result['pixKey'], trusted.section('donations')['pixKey']);
    expect(result['pixPayload'], isNull);
    expect(result['qrCodeUrl'], isNull);
  });
  test('invalid schema and unsafe links rejected', () {
    expect(() => CoreConfig.validate(remote()..['schemaVersion'] = 2, trusted), throwsFormatException);
    for (final url in ['javascript:alert(1)', 'http://example.org', 'https://user@example.org', 'file:///tmp/a']) {
      expect(CoreConfig.https(url), isFalse);
    }
    expect(CoreConfig.https('https://alsistemas.vercel.app'), isTrue);
  });
  test('supporter consent and anonymity preserved', () {
    final input = remote()..['supporters'] = [
      {'name':'Privado'},
      {'name':'Não publicar', 'anonymous':true, 'publicConsent':true, 'value':99, 'date':'2026-12-01T00:00:00Z'},
    ];
    final result = CoreConfig.validate(input, trusted).entries('supporters');
    expect(result, hasLength(1));
    expect(result.single['name'], 'Apoiador anônimo');
    expect(result.single.containsKey('value'), isFalse);
    expect(result.single.containsKey('date'), isFalse);
  });
  test('versions numeric and dates with timezone', () {
    expect(CoreConfig.compareVersions('2.0.158','2.0.99'), greaterThan(0));
    expect(CoreConfig.date('2026-12-01T00:00:00Z'), isNotNull);
    expect(CoreConfig.date('2026-12-01'), isNull);
  });
  test('malformed announcement and duplicate id rejected', () {
    final a = {'id':'one','title':'Teste','message':'Teste','publishedAt':'2026-12-01T00:00:00Z','expiresAt':'2026-12-02T00:00:00Z','priority':'normal','frequency':'once','targets':['*']};
    expect(CoreConfig.validate(remote()..['announcements']=[a], trusted).entries('announcements'), hasLength(1));
    expect(() => CoreConfig.validate(remote()..['announcements']=[a,a], trusted), throwsFormatException);
    expect(() => CoreConfig.validate(remote()..['announcements']=[{...a,'expiresAt':'2026-11-01T00:00:00Z'}], trusted), throwsFormatException);
  });
}
