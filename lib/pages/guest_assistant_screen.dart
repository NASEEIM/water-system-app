// مساعد شاشة الدخول: بدون حساب، ما يشوف أي بيانات. يرشد في مشاكل الدخول،
// ويرفع طلب «نسيت كلمة المرور» للإدارة (الإدارة تتصل وتتأكد بنفسها).
// المحادثة في الجوال بس، وتنمسح لما يطلع من الصفحة.

import 'package:dawadiya_core/api_client.dart';
import 'package:flutter/material.dart';

import '../theme/dawadiya_theme.dart';
import '../services/device_identity.dart';

class GuestAssistantScreen extends StatefulWidget {
  const GuestAssistantScreen({super.key, required this.api});
  final DawadiyaApiClient api;

  @override
  State<GuestAssistantScreen> createState() => _GuestAssistantScreenState();
}

class _GuestAssistantScreenState extends State<GuestAssistantScreen> {
  final _msgs = <({bool mine, String text})>[];
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  bool _busy = false;
  int? _remaining;

  static const _suggestions = [
    (Icons.password_rounded, 'نسيت كلمة المرور'),
    (Icons.lock_clock_outlined, 'حسابي موقوف مؤقتاً'),
    (Icons.system_update_outlined, 'التطبيق يطلب تحديث'),
    (Icons.wifi_off_outlined, 'ما أقدر أدخل بدون نت'),
  ];

  @override
  void dispose() {
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send(String text) async {
    final q = text.trim();
    if (q.isEmpty || _busy) return;
    setState(() {
      _msgs.add((mine: true, text: q));
      _busy = true;
      _ctrl.clear();
    });
    _toEnd();
    // آخر 10 رسايل بس تنرسل
    final history = [
      for (final m in _msgs.skip(_msgs.length > 10 ? _msgs.length - 10 : 0))
        {'role': m.mine ? 'user' : 'assistant', 'content': m.text}
    ];
    final r = await widget.api.askGuestAssistant(await DeviceIdentity.id(), history);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (r.ok) {
        _msgs.add((mine: false, text: '${r.body['answer'] ?? ''}'));
        _remaining = (r.body['remaining'] as num?)?.toInt();
      } else {
        _msgs.add((
          mine: false,
          text: r.isNetworkError ? 'ما فيه اتصال بالنت. شغّل النت وجرّب مرة ثانية.' : (r.error ?? 'ما قدرت أرد الحين.'),
        ));
      }
    });
    _toEnd();
  }

  void _toEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  Widget _bubble(bool mine, String text) => Align(
        alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.8),
          decoration: BoxDecoration(
            color: mine ? DawadiyaColors.blue : DawadiyaColors.tint(Colors.white),
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 6, offset: const Offset(0, 2)),
            ],
          ),
          child: SelectableText(text,
              style: TextStyle(color: mine ? Colors.white : DawadiyaColors.text, fontSize: 14.5, height: 1.4)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: DawadiyaColors.tint(const Color(0xFFEFF5FC)),
        appBar: AppBar(
          backgroundColor: DawadiyaColors.deep,
          foregroundColor: Colors.white,
          title: const Text('مساعد الدخول', style: TextStyle(fontWeight: FontWeight.w800)),
        ),
        body: Column(
          children: [
            Expanded(
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                children: [
                  _bubble(false,
                      'أهلاً 👋 أنا مساعد الدخول. أساعدك لو نسيت كلمة المرور أو ما قدرت تدخل.\n'
                      'ما أشوف أي حساب ولا فاتورة، وما أطلب منك كلمة المرور أبداً.'),
                  if (_msgs.isEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final s in _suggestions)
                          ActionChip(
                            avatar: Icon(s.$1, size: 18, color: DawadiyaColors.blue),
                            label: Text(s.$2),
                            onPressed: () => _send(s.$2),
                          ),
                      ],
                    ),
                  ],
                  for (final m in _msgs) _bubble(m.mine, m.text),
                  if (_busy)
                    const Padding(
                      padding: EdgeInsets.all(10),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4)),
                      ),
                    ),
                ],
              ),
            ),
            if (_remaining != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('باقي لك $_remaining سؤال اليوم',
                    style: TextStyle(fontSize: 12, color: DawadiyaColors.muted)),
              ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _ctrl,
                        minLines: 1,
                        maxLines: 4,
                        maxLength: 500,
                        textInputAction: TextInputAction.send,
                        onSubmitted: _send,
                        decoration: InputDecoration(
                          hintText: 'اكتب مشكلتك…',
                          counterText: '',
                          isDense: true,
                          filled: true,
                          fillColor: DawadiyaColors.tint(Colors.white),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton.filled(
                      onPressed: _busy ? null : () => _send(_ctrl.text),
                      icon: const Icon(Icons.send_rounded),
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
}
