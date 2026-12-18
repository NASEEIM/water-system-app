// المساعد عن طريق OpenRouter (الدفع بالعملات الرقمية)

import 'dart:convert';

import 'package:dawadiya_core/dawadiya_core.dart';
import 'package:dawadiya_server/dawadiya_server.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  test('الإعداد: Anthropic مباشرة بدون تغيير', () {
    final c = AssistantConfig.fromEnv({'ANTHROPIC_API_KEY': 'sk-ant-xxxxxxxxxxxx'});
    expect(c.baseUrl, 'https://api.anthropic.com');
    expect(c.model, 'claude-haiku-5-5');
    expect(c.viaOpenRouter, isFalse);
  });

  test('الإعداد: OpenRouter يختار اسم النموذج الصحيح', () {
    final c = AssistantConfig.fromEnv({
      'ANTHROPIC_API_KEY': ' sk-or-v1-xxxxxxxxxxxx ',
      'ANTHROPIC_BASE_URL': 'https://openrouter.ai/api/',
    });
    expect(c.baseUrl, 'https://openrouter.ai/api');
    expect(c.model, 'anthropic/claude-haiku-5.5');
    expect(c.apiKey, 'sk-or-v1-xxxxxxxxxxxx');
    expect(c.viaOpenRouter, isTrue);
  });

  test('OpenRouter: الطلب يروح للرابط الصح ومعه مفتاح Bearer', () async {
    late http.Request seen;
    final client = MockClient((req) async {
      seen = req;
      return http.Response(
          jsonEncode({
            'stop_reason': 'end_turn',
            'content': [
              {'type': 'text', 'text': 'هلا'}
            ],
          }),
          200,
          headers: {'content-type': 'application/json'});
    });
    final a = Assistant(
        AssistantConfig.fromEnv({
          'ANTHROPIC_API_KEY': 'sk-or-v1-test-key',
          'ANTHROPIC_BASE_URL': 'https://openrouter.ai/api',
        }),
        client: client);
    final out = await a.ask(system: 's', messages: [
      {'role': 'user', 'content': 'سلام'}
    ]);
    expect(out, 'هلا');
    expect(seen.url.toString(), 'https://openrouter.ai/api/v1/messages');
    expect(seen.headers['authorization'], 'Bearer sk-or-v1-test-key');
    expect((jsonDecode(seen.body) as Map)['model'], 'anthropic/claude-haiku-5.5');
  });
  test('الحدود: العميل 20، المحصّل 50، والمفتاح ينظف من الحروف المخفية', () {
    final c = AssistantConfig.fromEnv({'ANTHROPIC_API_KEY': '\u200F sk-or-v1-abc\r\n'});
    expect(c.apiKey, 'sk-or-v1-abc');
    expect(c.clientDailyLimit, 20);
    expect(c.staffDailyLimit, 50);
    final a = Assistant(const AssistantConfig(apiKey: 'sk-or-v1-xxxxxxxxxxxx', clientDailyLimit: 2));
    expect(a.takeQuota('client:1', 'client'), isTrue);
    expect(a.takeQuota('client:1', 'client'), isTrue);
    expect(a.takeQuota('client:1', 'client'), isFalse);
    expect(a.remaining('client:1', 'client'), 0);
    // عميل ثاني ما يتأثر (ما فيه حد عام)
    expect(a.takeQuota('client:2', 'client'), isTrue);
    a.refund('client:1');
    expect(a.remaining('client:1', 'client'), 1);
    expect(a.remaining('staff:ali', 'staff'), 50);
  });

  test('المساعد يعرف خطوات البطارية حسب شركة الجوال', () {
    final store = DawadiyaStore();
    final p = Assistant.systemPrompt(role: 'client', today: '2026-12-18', store: store, device: 'HUAWEI');
    expect(p, contains('هواوي'));
    expect(p, contains('الإشعارات ما توصله'));
    final q = Assistant.systemPrompt(role: 'client', today: '2026-12-18', store: store, device: 'Redmi');
    expect(q, contains('شاومي'));
    final r = Assistant.systemPrompt(role: 'client', today: '2026-12-18', store: store);
    expect(r, contains('سامسونج'), reason: 'بدون نوع الجوال: كل الشركات');
  });
}
