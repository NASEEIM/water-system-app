// المساعد عن طريق OpenRouter (الدفع بالعملات الرقمية)

import 'dart:convert';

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
  test('الحد العام: العملاء يوقفون عنده، والإدارة تكمل', () {
    final a = Assistant(const AssistantConfig(
        apiKey: 'sk-or-v1-xxxxxxxxxxxx', clientDailyLimit: 5, globalDailyLimit: 3));
    expect(a.takeQuota('client:1', false), isTrue);
    expect(a.takeQuota('client:2', false), isTrue);
    expect(a.takeQuota('client:3', false), isTrue);
    expect(a.takeQuota('client:4', false), isFalse);
    expect(a.takeQuota('admin:owner', true), isTrue);
  });
}
