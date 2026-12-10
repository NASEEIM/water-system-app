// شاشة المساعد الذكي: محادثة بسيطة مع أسئلة مقترحة حسب نوع الحساب.

import 'package:dawadiya_core/api_client.dart';
import 'package:flutter/material.dart';

import 'dawadiya_theme.dart';

class AssistantScreen extends StatefulWidget {
  const AssistantScreen({super.key, required this.api, required this.isClient});

  final DawadiyaApiClient api;
  final bool isClient;

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  final List<Map<String, String>> _messages = [];
  bool _busy = false;

  List<String> get _suggestions => widget.isClient
      ? const [
          'كم عليّ؟',
          'ليش فاتورة هالشهر كذا؟',
          'كيف أشحن محفظتي وأسدد؟',
          'فيه انقطاع أو صيانة عندنا؟',
        ]
      : const [
          'كم دخل المشروع هالشهر وكم صرفنا صيانة؟',
          'أعلى 10 عملاء متأخرات',
          'مين ما سدد في كل منطقة؟',
          'ملخص المشروع كامل',
        ];

  Future<void> _send(String text) async {
    final q = text.trim();
    if (q.isEmpty || _busy) return;
    setState(() {
      _messages.add({'role': 'user', 'content': q});
      _busy = true;
      _ctrl.clear();
    });
    _toBottom();
    final r = await widget.api.askAssistant(_messages);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (r.ok) {
        _messages.add({'role': 'assistant', 'content': (r.body['answer'] ?? '').toString()});
      } else {
        // السؤال اللي ما انجاب ما يبقى في المحادثة
        _messages.removeLast();
        _ctrl.text = q;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(r.isNetworkError ? 'ما فيه اتصال، جرّب مرة ثانية.' : r.error),
          backgroundColor: DawadiyaColors.danger,
        ));
      }
    });
    _toBottom();
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: DawadiyaColors.text,
          foregroundColor: Colors.white,
          title: const Text('المساعد الذكي 🤖', style: TextStyle(fontSize: 16)),
        ),
        body: Column(
          children: [
            Expanded(
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.all(14),
                children: [
                  if (_messages.isEmpty) ...[
                    const SizedBox(height: 12),
                    Icon(Icons.smart_toy_outlined, size: 56, color: DawadiyaColors.blue),
                    const SizedBox(height: 8),
                    Text(
                      widget.isClient
                          ? 'اسألني عن فواتيرك ورصيدك وطريقة السداد.'
                          : 'اسألني عن الدخل والمتأخرين والمناطق والصيانة.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: DawadiyaColors.text, fontSize: 15),
                    ),
                    const SizedBox(height: 16),
                    for (final s in _suggestions)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: OutlinedButton(
                          onPressed: () => _send(s),
                          child: Text(s),
                        ),
                      ),
                  ],
                  for (final m in _messages) _bubble(m),
                  if (_busy)
                    const Padding(
                      padding: EdgeInsets.all(10),
                      child: Row(children: [
                        SizedBox(
                            width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                        SizedBox(width: 10),
                        Text('يكتب...'),
                      ]),
                    ),
                ],
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _ctrl,
                        minLines: 1,
                        maxLines: 4,
                        maxLength: 1000,
                        textInputAction: TextInputAction.send,
                        onSubmitted: _send,
                        decoration: const InputDecoration(
                          hintText: 'اكتب سؤالك...',
                          counterText: '',
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.all(Radius.circular(24))),
                          contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton.filled(
                      onPressed: _busy ? null : () => _send(_ctrl.text),
                      icon: const Icon(Icons.send),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bubble(Map<String, String> m) {
    final mine = m['role'] == 'user';
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.82),
        decoration: BoxDecoration(
          color: mine ? DawadiyaColors.blue : DawadiyaColors.tint(const Color(0xFFEAF2F8)),
          borderRadius: BorderRadius.circular(16),
        ),
        child: SelectableText(
          m['content'] ?? '',
          style: TextStyle(color: mine ? Colors.white : DawadiyaColors.text, height: 1.5),
        ),
      ),
    );
  }
}
