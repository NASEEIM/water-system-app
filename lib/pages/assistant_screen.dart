// شاشة المساعد الذكي: رأس بالروبوت وحالة الاتصال، فقاعات بأسماء أصحابها،
// ردود منظمة (خط عريض وقوائم ومبالغ بارزة)، و«يكتب الحين…»، وأسئلة سريعة حسب الدور.

import 'dart:math' as math;

import 'package:dawadiya_core/api_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../services/device_identity.dart';
import '../theme/dawadiya_theme.dart';

part 'assistant_rich_answer.dart';
part 'assistant_widgets.dart';

/// مين يتكلم مع المساعد
enum AssistantRole { client, staff, admin, owner }

class AssistantScreen extends StatefulWidget {
  const AssistantScreen({
    super.key,
    required this.api,
    required this.role,
    required this.userName,
    this.avatar,
    this.remaining,
    this.limit,
    this.unlimited = false,
    this.history = const [],
  });

  final DawadiyaApiClient api;
  final AssistantRole role;
  final String userName;
  final ImageProvider? avatar;
  final int? remaining;
  final int? limit;
  final bool unlimited;
  // المحادثة المحفوظة في الحساب (آخر 12 ساعة)
  final List<Map<String, dynamic>> history;

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _Msg {
  final bool mine;
  final String text;
  final DateTime at;
  // انسأل من جهاز ثاني (يبين لو أحد استخدم الحساب)
  final String? otherDevice;
  _Msg(this.mine, this.text, {DateTime? at, this.otherDevice}) : at = at ?? DateTime.now();
}

class _Suggestion {
  final IconData icon;
  final String label;
  final String question;
  const _Suggestion(this.icon, this.label, this.question);
}

class _AssistantScreenState extends State<AssistantScreen> {
  static const _botName = 'المساعد الذكي';
  static const _navy = Color(0xFF0A2A66);
  static const _blue = Color(0xFF1565C0);
  static const _bright = Color(0xFF1E88E5);

  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  final List<_Msg> _messages = [];
  bool _busy = false;
  bool _online = true;
  int? _remaining;
  int? _limit;

  @override
  void initState() {
    super.initState();
    _remaining = widget.unlimited ? null : widget.remaining;
    _limit = widget.unlimited ? null : widget.limit;
    for (final h in widget.history) {
      final t = (h['text'] ?? '').toString();
      if (t.isEmpty) continue;
      _messages.add(_Msg(
        h['mine'] == true,
        t,
        at: DateTime.tryParse((h['at'] ?? '').toString())?.toLocal(),
        otherDevice: h['otherDevice'] == true
            ? ((h['device'] ?? '').toString().isEmpty ? 'جهاز آخر' : h['device'].toString())
            : null,
      ));
    }
    if (_messages.isNotEmpty) _toBottom();
  }

  Future<void> _newChat() async {
    if (_messages.isEmpty || _busy) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('محادثة جديدة'),
          content: const Text('تنمسح المحادثة الحالية من حسابك وتبدأ من جديد.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('ابدأ جديد')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final r = await widget.api.clearAssistant();
    if (!mounted) return;
    if (!r.ok) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(r.isNetworkError ? 'ما فيه اتصال، جرّب مرة ثانية.' : r.error),
        backgroundColor: DawadiyaColors.danger,
      ));
      return;
    }
    setState(() => _messages.clear());
  }

  String get _roleLabel => switch (widget.role) {
        AssistantRole.client => 'عميل',
        AssistantRole.staff => 'محصّل',
        AssistantRole.admin => 'مسؤول',
        AssistantRole.owner => 'المالك',
      };

  String get _welcome => switch (widget.role) {
        AssistantRole.client =>
          'أهلاً ${_firstName()} 👋\nاسألني عن فواتيرك ورصيدك وطريقة السداد، أو بلّغ عن مشكلة.',
        AssistantRole.staff =>
          'أهلاً ${_firstName()} 👋\nاسألني كم باقي في مربعك، أو وين عداد معيّن، أو كم قريت اليوم.',
        _ => 'أهلاً ${_firstName()} 👋\nاسألني عن الدخل والمتأخرين والمناطق والصيانة والبلاغات.',
      };

  List<_Suggestion> get _suggestions => switch (widget.role) {
        AssistantRole.client => const [
            _Suggestion(Icons.receipt_long, 'فواتيري', 'وش فواتيري آخر الشهور؟'),
            _Suggestion(Icons.account_balance_wallet, 'كم عليّ؟', 'كم المتبقي عليّ؟'),
            _Suggestion(Icons.bar_chart_rounded, 'استهلاكي', 'كم استهلاكي هالشهر وليش فاتورتي كذا؟'),
            _Suggestion(Icons.payments_outlined, 'كيف أسدد؟', 'كيف أشحن محفظتي وأسدد؟'),
            _Suggestion(Icons.campaign_outlined, 'انقطاع أو صيانة', 'فيه انقطاع أو صيانة عندنا؟'),
            _Suggestion(Icons.report_problem_outlined, 'بلاغ', 'عندي مشكلة وأبي أرفع بلاغ'),
          ],
        AssistantRole.staff => const [
            _Suggestion(Icons.grid_view_rounded, 'الباقي في المربعات', 'كم عداد باقي ما انقرأ في كل مربع؟'),
            _Suggestion(Icons.checklist_rounded, 'كم قريت اليوم؟', 'كم قراءة سجلت اليوم؟'),
            _Suggestion(Icons.location_on_outlined, 'وين عداد؟', 'وين عداد رقم '),
            _Suggestion(Icons.pending_actions, 'الباقي هالشهر', 'كم باقي على قراءات هالشهر؟'),
            _Suggestion(Icons.lock_clock, 'مقفول أو مسافر', 'مين قراءتهم 0 أو ما تغيرت هالشهر؟'),
            _Suggestion(Icons.help_outline, 'مساعدة', 'وش تقدر تساعدني فيه؟'),
          ],
        _ => const [
            _Suggestion(Icons.groups_rounded, 'أعلى المتأخرين', 'أعلى 10 عملاء متأخرات'),
            _Suggestion(Icons.bar_chart_rounded, 'دخل الشهر', 'كم دخل المشروع هالشهر وكم صرفنا صيانة؟'),
            _Suggestion(Icons.map_outlined, 'المناطق', 'مين ما سدد في كل منطقة؟'),
            _Suggestion(Icons.build_circle_outlined, 'الصيانة', 'كم مصروفات الصيانة هالشهر؟'),
            _Suggestion(Icons.report_problem_outlined, 'البلاغات', 'وش البلاغات المفتوحة؟'),
            _Suggestion(Icons.info_outline, 'ملخص المشروع', 'ملخص المشروع كامل'),
          ],
      };

  String _firstName() {
    final n = widget.userName.trim();
    if (n.isEmpty) return '';
    return n.split(RegExp(r'\s+')).first;
  }

  String _initial() {
    final n = widget.userName.trim();
    return n.isEmpty ? '؟' : n.characters.first;
  }

  Future<void> _send(String text) async {
    final q = text.trim();
    if (q.isEmpty || _busy) return;
    setState(() {
      _messages.add(_Msg(true, q));
      _busy = true;
      _ctrl.clear();
    });
    _toBottom();
    // شركة الجوال: المساعد يعطي خطوات البطارية الصحيحة لو الإشعارات ما توصل
    final r = await widget.api.askAssistantQuestion(q, device: await DeviceIdentity.manufacturer());
    if (!mounted) return;
    setState(() {
      _busy = false;
      final rem = r.body['remaining'];
      final lim = r.body['limit'];
      if (r.body['unlimited'] == true) {
        _remaining = null;
        _limit = null;
      }
      if (rem is num) _remaining = rem.toInt();
      if (lim is num) _limit = lim.toInt();
      if (r.ok) {
        _online = true;
        _messages.add(_Msg(false, (r.body['answer'] ?? '').toString()));
      } else {
        // السؤال اللي ما انجاب ما يبقى في المحادثة
        _messages.removeLast();
        _ctrl.text = q;
        if (r.isNetworkError || r.status == 503) _online = false;
        if (r.status == 429) _remaining = 0;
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
            duration: const Duration(milliseconds: 280), curve: Curves.easeOut);
      }
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// «9:18 م» (بدون صفر قدام الساعة)، ولو مو اليوم: «أمس 9:18 م» أو اسم اليوم
  String _time(DateTime t) {
    final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
    final m = t.minute.toString().padLeft(2, '0');
    final clock = '$h:$m ${t.hour < 12 ? 'ص' : 'م'}';
    final now = DateTime.now();
    final d0 = DateTime(now.year, now.month, now.day);
    final d1 = DateTime(t.year, t.month, t.day);
    final days = d0.difference(d1).inDays;
    if (days <= 0) return clock;
    if (days == 1) return 'أمس $clock';
    const names = ['الإثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
    return '${names[t.weekday - 1]} $clock';
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFEAF3FC),
        body: Stack(
          children: [
            const Positioned.fill(child: _SoftBackground()),
            Column(
              children: [
                _header(context),
                Expanded(
                  child: ListView(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                    children: [
                      _botRow(_welcome, null),
                      for (final m in _messages)
                        m.mine ? _userRow(m) : _botRow(m.text, m.at, actions: true),
                      if (_busy) _typingRow(),
                      if (!_busy) _suggestionGrid(),
                    ],
                  ),
                ),
                _inputBar(),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    return ClipPath(
      clipper: _WaveClipper(),
      child: Container(
        padding: EdgeInsets.fromLTRB(12, top + 8, 12, 34),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: [Color(0xFF061A3A), _navy, _blue],
          ),
        ),
        child: Row(
          children: [
            IconButton(
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.arrow_forward_ios_rounded, color: Colors.white),
            ),
            const _RobotAvatar(size: 54),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(_botName,
                      style: TextStyle(
                          color: Colors.white, fontSize: 19, fontWeight: FontWeight.w900)),
                  const Text('مشروع مياه الداودية',
                      style: TextStyle(color: Color(0xFFBBDEFB), fontSize: 12.5)),
                  const SizedBox(height: 3),
                  Row(children: [
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _online ? const Color(0xFF4CD964) : const Color(0xFFFF6B6B),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(_online ? 'متصل الآن' : 'غير متاح الحين',
                        style: const TextStyle(color: Colors.white, fontSize: 12)),
                  ]),
                ],
              ),
            ),
            if (_messages.isNotEmpty)
              IconButton(
                tooltip: 'محادثة جديدة',
                onPressed: _busy ? null : _newChat,
                icon: const Icon(Icons.add_comment_rounded, color: Colors.white),
              ),
            if (_remaining != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.14),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.white24),
                ),
                child: Column(children: [
                  Text('$_remaining',
                      style: const TextStyle(
                          color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
                  Text(_limit == null ? 'سؤال باقي' : 'من $_limit اليوم',
                      style: const TextStyle(color: Color(0xFFBBDEFB), fontSize: 10.5)),
                ]),
              ),
          ],
        ),
      ),
    );
  }

  Widget _userAvatar() => Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const LinearGradient(colors: [_bright, _navy]),
          boxShadow: [BoxShadow(color: _navy.withOpacity(0.25), blurRadius: 8)],
          image: widget.avatar == null
              ? null
              : DecorationImage(image: widget.avatar!, fit: BoxFit.cover),
        ),
        alignment: Alignment.center,
        child: widget.avatar == null
            ? Text(_initial(),
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17))
            : null,
      );

  Widget _nameLine(String name, String? role) => Padding(
        padding: const EdgeInsets.only(bottom: 3, right: 4, left: 4),
        child: Text.rich(
          TextSpan(children: [
            TextSpan(
                text: name,
                style: const TextStyle(fontWeight: FontWeight.w800, color: _navy, fontSize: 12.5)),
            if (role != null)
              TextSpan(
                  text: '  •  $role',
                  style: TextStyle(color: Colors.blueGrey.shade400, fontSize: 11.5)),
          ]),
        ),
      );

  Widget _userRow(_Msg m) {
    final maxW = MediaQuery.of(context).size.width * 0.72;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _userAvatar(),
          const SizedBox(width: 8),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _nameLine(widget.userName.trim().isEmpty ? 'أنت' : widget.userName.trim(), _roleLabel),
                Container(
                  constraints: BoxConstraints(maxWidth: maxW),
                  padding: const EdgeInsets.fromLTRB(16, 11, 16, 8),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                        begin: Alignment.topRight,
                        end: Alignment.bottomLeft,
                        colors: [_bright, _blue, _navy]),
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(20),
                      bottomLeft: Radius.circular(20),
                      bottomRight: Radius.circular(20),
                      topRight: Radius.circular(6),
                    ),
                    boxShadow: [
                      BoxShadow(color: _navy.withOpacity(0.25), blurRadius: 10, offset: const Offset(0, 4))
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SelectableText(m.text,
                          style: const TextStyle(color: Colors.white, fontSize: 15, height: 1.5)),
                      const SizedBox(height: 4),
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        Text(_time(m.at),
                            style: const TextStyle(color: Color(0xFFBBDEFB), fontSize: 11)),
                        const SizedBox(width: 4),
                        const Icon(Icons.done_all, size: 15, color: Color(0xFF90CAF9)),
                      ]),
                      if (m.otherDevice != null) ...[
                        const SizedBox(height: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFB74D).withOpacity(0.25),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.devices_other, size: 13, color: Color(0xFFFFE0B2)),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text('من ${m.otherDevice}',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Color(0xFFFFE0B2), fontSize: 11)),
                            ),
                          ]),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _botCard({required Widget child, double? maxW}) => Container(
        constraints: BoxConstraints(maxWidth: maxW ?? MediaQuery.of(context).size.width * 0.78),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: const BorderRadius.only(
            topRight: Radius.circular(20),
            bottomLeft: Radius.circular(20),
            bottomRight: Radius.circular(20),
            topLeft: Radius.circular(6),
          ),
          border: Border.all(color: const Color(0xFFDCE9F7)),
          boxShadow: [
            BoxShadow(color: _navy.withOpacity(0.08), blurRadius: 14, offset: const Offset(0, 5))
          ],
        ),
        child: child,
      );

  Widget _botRow(String text, DateTime? at, {bool actions = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _nameLine(_botName, null),
                _botCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ..._RichAnswer.build(text),
                      if (at != null || actions) const SizedBox(height: 6),
                      if (at != null || actions)
                        Row(children: [
                          if (at != null)
                            Text(_time(at),
                                style: TextStyle(color: Colors.blueGrey.shade300, fontSize: 11)),
                          const Spacer(),
                          if (actions) ...[
                            _miniAction(Icons.copy_rounded, 'نسخ', () async {
                              await Clipboard.setData(ClipboardData(text: _plain(text)));
                              if (!mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('انسخ الرد ✅')));
                            }),
                            _miniAction(Icons.share_rounded, 'مشاركة',
                                () => Share.share(_plain(text))),
                          ],
                        ]),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          const _RobotAvatar(size: 40),
        ],
      ),
    );
  }

  Widget _miniAction(IconData icon, String tip, VoidCallback onTap) => Tooltip(
        message: tip,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Icon(icon, size: 18, color: _blue),
          ),
        ),
      );

  /// الرد بدون علامات التنسيق (للنسخ والمشاركة)
  static String _plain(String t) => t.replaceAll('**', '').replaceAll(RegExp(r'^#+\s*', multiLine: true), '');

  Widget _typingRow() => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              _nameLine(_botName, null),
              _botCard(
                maxW: 200,
                child: const Padding(
                  padding: EdgeInsets.only(bottom: 4),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text('يكتب الحين', style: TextStyle(color: _navy, fontSize: 13.5)),
                    SizedBox(width: 8),
                    _TypingDots(),
                  ]),
                ),
              ),
            ]),
            const SizedBox(width: 8),
            const _RobotAvatar(size: 40),
          ],
        ),
      );

  Widget _suggestionGrid() {
    if (_remaining == 0) {
      return Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 8),
        child: Text('خلصت أسئلة اليوم، ترجع بكرة 🌙',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.blueGrey.shade500, fontWeight: FontWeight.w700)),
      );
    }
    final items = _suggestions;
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 6),
      child: LayoutBuilder(builder: (context, c) {
        final w = (c.maxWidth - 10) / 2;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final s in items)
              SizedBox(
                width: w,
                child: Material(
                  color: Colors.white.withOpacity(0.92),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(26),
                    side: const BorderSide(color: Color(0xFFC9DDF4)),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(26),
                    onTap: () {
                      // سؤال ناقص (مثل رقم العداد): يحطه في الخانة يكمله
                      if (s.question.endsWith(' ')) {
                        _ctrl.text = s.question;
                        _ctrl.selection = TextSelection.collapsed(offset: _ctrl.text.length);
                      } else {
                        _send(s.question);
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      child: Row(children: [
                        Icon(s.icon, color: _blue, size: 22),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(s.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: _navy, fontWeight: FontWeight.w700, fontSize: 13.5)),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
          ],
        );
      }),
    );
  }

  Widget _inputBar() => SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(color: const Color(0xFFB7D3F2), width: 1.4),
                    boxShadow: [
                      BoxShadow(color: _navy.withOpacity(0.08), blurRadius: 10, offset: const Offset(0, 3))
                    ],
                  ),
                  child: TextField(
                    controller: _ctrl,
                    minLines: 1,
                    maxLines: 4,
                    maxLength: 1000,
                    enabled: _remaining != 0,
                    textInputAction: TextInputAction.send,
                    onSubmitted: _send,
                    style: const TextStyle(color: _navy, fontSize: 15),
                    decoration: const InputDecoration(
                      hintText: 'اكتب سؤالك هنا…',
                      counterText: '',
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: _busy || _remaining == 0 ? null : () => _send(_ctrl.text),
                child: Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: _busy || _remaining == 0
                          ? [Colors.blueGrey.shade200, Colors.blueGrey.shade300]
                          : const [_bright, _navy],
                    ),
                    boxShadow: [BoxShadow(color: _navy.withOpacity(0.3), blurRadius: 10)],
                  ),
                  // في العربي السهم يأشر لليسار
                  child: Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.rotationY(math.pi),
                    child: const Icon(Icons.send_rounded, color: Colors.white),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
}
