// السيرفر القديم: يوصّل أي نسخة قديمة لآخر تحديث (إجباري)

import 'dart:convert';

import 'package:dawadiya_server/dawadiya_server.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  test('آخر نسخة تصير إجبارية لكل النسخ الأقدم', () {
    final out = UpdateMirror.forcedLatest({'ok': true, 'versionCode': 108, 'sha256': 'x', 'forced': false});
    expect(out['forced'], isTrue);
    expect(out['minVersionCode'], 108);
    expect(out['sha256'], 'x');
    expect(UpdateMirror.forcedLatest({'ok': true, 'versionCode': 0})['forced'], isNull);
  });

  test('ملف التحديث يتحوّل للسيرفر الجديد، وأي طلب ثاني يقول حدّث', () async {
    final m = UpdateMirror('https://new.example/');
    final apk = await m.handle(Request('GET', Uri.parse('http://old/api/app/apk/108?abi=arm64-v8a')));
    expect(apk.statusCode, 302);
    expect(apk.headers['location'], 'https://new.example/api/app/apk/108?abi=arm64-v8a');
    final login = await m.handle(Request('POST', Uri.parse('http://old/api/auth/login'), body: '{}'));
    expect(login.statusCode, 410);
    expect((jsonDecode(await login.readAsString()) as Map)['error'], contains('حدّث'));
    final h = await m.handle(Request('GET', Uri.parse('http://old/health')));
    expect(h.statusCode, 200);
  });
}
