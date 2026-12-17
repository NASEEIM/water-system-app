// صفحة الأجهزة (مثل تيليجرام): هذا الجوال فوق، وتحته جهاز واحد لكل سطر،
// والمحاولات الفاشلة مجمّعة، وإنهاء تلقائي للجلسات الخاملة (للمالك).
// صفحة مستقلة تقرأ من مدير البيانات (AppState) مباشرة: أول صفحة على الهيكل الجديد.

import 'package:dawadiya_core/dawadiya_core.dart';
import 'package:flutter/material.dart';

import '../state/app_state.dart';
import '../platform/platform_utils.dart';
import '../theme/dawadiya_theme.dart';

class DevicesPage extends StatefulWidget {
  const DevicesPage({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DevicesPage()));

  @override
  State<DevicesPage> createState() => _DevicesPageState();
}

class _DevicesPageState extends State<DevicesPage> {
  final _app = AppState.I;
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _sessions = [];
  List<Map<String, dynamic>> _failures = [];
  int _idleDays = 0;
  final Set<String> _openFailures = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final sync = _app.sync;
    if (sync == null || !sync.loggedIn) {
      setState(() {
        _loading = false;
        _error = 'لازم تكون مربوط بالسيرفر ومسجّل دخول.';
      });
      return;
    }
    final r = await sync.api.sessions();
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (r.ok) {
        _error = null;
        _sessions = [
          for (final x in (r.body['sessions'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)
        ];
        _failures = [
          for (final x in (r.body['failures'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)
        ];
        _idleDays = (r.body['idleDays'] as num?)?.toInt() ?? 0;
      } else {
        _error = r.isNetworkError ? 'ما فيه اتصال بالسيرفر.' : r.error;
      }
    });
  }

  // ------------------------------------------------------------ نصوص

  String _who(Map<String, dynamic> x) {
    final name = '${x['displayName'] ?? ''}'.trim().isEmpty ? '${x['username']}' : '${x['displayName']}';
    return switch (x['role']) {
      'owner' => 'المالك',
      'admin' => 'المسؤول: $name',
      'staff' => 'المحصّل: $name',
      _ => name,
    };
  }

  String _ago(Object? iso) {
    final d = DateTime.tryParse('${iso ?? ''}');
    if (d == null) return '';
    final diff = DateTime.now().toUtc().difference(d.toUtc());
    if (diff.inMinutes < 1) return 'الآن';
    if (diff.inMinutes < 60) return 'قبل ${diff.inMinutes} دقيقة';
    if (diff.inHours < 24) return 'قبل ${diff.inHours} ساعة';
    if (diff.inDays < 7) return 'قبل ${diff.inDays} يوم';
    return formatFullTimestamp(d.toLocal());
  }

  String _place(Map<String, dynamic> x) {
    final city = '${x['city'] ?? ''}'.trim();
    final cc = '${x['country'] ?? ''}'.trim().toUpperCase();
    final country = _countryNames[cc] ?? cc;
    return [if (city.isNotEmpty) city, if (country.isNotEmpty) country].join('، ');
  }

  String _subtitle(Map<String, dynamic> x) {
    final v = '${x['appVersion'] ?? ''}'.trim();
    return [
      if (v.isNotEmpty) 'التطبيق $v',
      if (_place(x).isNotEmpty) _place(x),
    ].join(' • ');
  }

  // ------------------------------------------------------------ عمليات

  Future<bool> _confirm(String title, String body, String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: DawadiyaColors.danger),
            onPressed: () => Navigator.pop(c, true),
            child: Text(action),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _revoke(Map<String, dynamic> x) async {
    if (!await _confirm('إنهاء الجلسة', 'بيطلع ${_who(x)} من ${x['device'] ?? 'الجوال'} فوراً.', 'إنهاء')) {
      return;
    }
    final r = await _app.sync!.api.revokeSession('${x['id']}');
    if (!mounted) return;
    if (!r.ok) {
      _app.toast(r.error ?? 'تعذّر الإنهاء.', isError: true);
      return;
    }
    _app.toast('تم إنهاء الجلسة ✅');
    await _load();
  }

  Future<void> _revokeOthers() async {
    if (!await _confirm('إنهاء جميع الجلسات الأخرى',
        'بيطلع حسابك من كل الأجهزة ما عدا هذا الجوال.', 'إنهاء الكل')) {
      return;
    }
    final r = await _app.sync!.api.revokeOtherSessions();
    if (!mounted) return;
    if (!r.ok) {
      _app.toast(r.error ?? 'تعذّر الإنهاء.', isError: true);
      return;
    }
    _app.toast('تم ✅ طلعت ${r.body['revoked'] ?? 0} جلسة.');
    await _load();
  }

  Future<void> _pickIdle() async {
    const options = {0: 'أبداً', 7: 'أسبوع', 30: 'شهر', 90: '3 شهور', 365: 'سنة'};
    final picked = await showModalBottomSheet<int>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(
            padding: EdgeInsets.all(14),
            child: Text('إنهاء الجلسة تلقائياً إذا ما كانت نشطة لمدة',
                style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          for (final e in options.entries)
            RadioListTile<int>(
              value: e.key,
              groupValue: _idleDays,
              title: Text(e.value),
              onChanged: (v) => Navigator.pop(c, v),
            ),
        ]),
      ),
    );
    if (picked == null || picked == _idleDays) return;
    final r = await _app.sync!.api.setSessionIdleDays(picked);
    if (!mounted) return;
    if (!r.ok) {
      _app.toast(r.error ?? 'تعذّر الحفظ.', isError: true);
      return;
    }
    setState(() => _idleDays = picked);
    _app.toast('تم الحفظ ✅');
    await _load();
  }

  // ------------------------------------------------------------ واجهة

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DawadiyaColors.navy,
      body: WaterBackground(
        child: SafeArea(
          child: Column(children: [
            DawadiyaHeader(
              title: 'الأجهزة',
              subtitle: 'الجوالات المسجّل دخولها بحسابك',
              onBack: () => Navigator.of(context).pop(),
            ),
            Expanded(child: WideCenter(child: _body())),
          ]),
        ),
      ),
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator(color: Colors.white));
    if (_error != null) {
      return ListView(padding: const EdgeInsets.all(14), children: [
        GlassCard(child: Text(_error!, style: const TextStyle(color: DawadiyaColors.danger))),
      ]);
    }
    final current = _sessions.where((x) => x['current'] == true).toList();
    final others = _sessions.where((x) => x['current'] != true).toList();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          _section('هذا الجوال'),
          GlassCard(
            child: Column(children: [
              if (current.isNotEmpty) _deviceRow(current.first, isCurrent: true),
              if (others.isNotEmpty) ...[
                const Divider(height: 18),
                InkWell(
                  onTap: _revokeOthers,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 6),
                    child: Row(children: [
                      Icon(Icons.front_hand_outlined, color: DawadiyaColors.danger),
                      SizedBox(width: 10),
                      Text('إنهاء جميع الجلسات الأخرى',
                          style: TextStyle(color: DawadiyaColors.danger, fontWeight: FontWeight.bold)),
                    ]),
                  ),
                ),
              ],
            ]),
          ),
          if (others.isNotEmpty) ...[
            _note('لتسجيل الخروج من كل الأجهزة ما عدا هذا الجوال.'),
            _section('الجلسات النشطة (${others.length})'),
            GlassCard(
              child: Column(children: [
                for (var i = 0; i < others.length; i++) ...[
                  if (i > 0) const Divider(height: 18),
                  _deviceRow(others[i]),
                ],
              ]),
            ),
          ],
          if (_failures.isNotEmpty) ..._failureGroups(),
          if (_app.isOwner) ...[
            _section('إنهاء تلقائي'),
            GlassCard(
              child: InkWell(
                onTap: _pickIdle,
                child: Row(children: [
                  const Icon(Icons.timer_outlined, color: DawadiyaColors.blue),
                  const SizedBox(width: 10),
                  const Expanded(child: Text('إنهاء الجلسة إذا ما كانت نشطة لمدة')),
                  Text(
                    {0: 'أبداً', 7: 'أسبوع', 30: 'شهر', 90: '3 شهور', 365: 'سنة'}[_idleDays] ?? '$_idleDays يوم',
                    style: const TextStyle(color: DawadiyaColors.blue, fontWeight: FontWeight.bold),
                  ),
                ]),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _section(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
        child: Text(t, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
      );

  Widget _note(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
        child: Text(t, style: const TextStyle(color: Color(0xFFB9C8EE), fontSize: 12.5)),
      );

  Widget _deviceRow(Map<String, dynamic> x, {bool isCurrent = false}) {
    final online = isCurrent || x['online'] == true;
    final showWho = _app.isOwner || _app.role == UserRoleType.admin;
    final sub = _subtitle(x);
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      CircleAvatar(
        radius: 22,
        backgroundColor: online ? DawadiyaColors.success : DawadiyaColors.blue,
        child: const Icon(Icons.smartphone, color: Colors.white),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${x['device'] ?? ''}'.trim().isEmpty ? 'جوال' : '${x['device']}',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          if (showWho) Text(_who(x), style: const TextStyle(fontSize: 13)),
          if (sub.isNotEmpty) Text(sub, style: const TextStyle(fontSize: 12.5, color: Colors.black54)),
          Text(
            online ? 'متصل الآن' : 'آخر نشاط: ${_ago(x['lastSeen'])}',
            style: TextStyle(
                fontSize: 12.5,
                color: online ? DawadiyaColors.success : Colors.black54,
                fontWeight: online ? FontWeight.bold : FontWeight.normal),
          ),
        ]),
      ),
      if (!isCurrent)
        IconButton(
          tooltip: 'إنهاء',
          icon: const Icon(Icons.logout, color: DawadiyaColors.danger),
          onPressed: () => _revoke(x),
        ),
    ]);
  }

  /// المحاولات الفاشلة مجمّعة: الحساب + الجهاز ← العدد وآخر وقت
  List<Widget> _failureGroups() {
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final f in _failures) {
      groups.putIfAbsent('${f['kind']}|${f['account']}|${f['device']}', () => []).add(f);
    }
    return [
      _section('محاولات دخول فاشلة (آخر 7 أيام)'),
      GlassCard(
        child: Column(children: [
          for (final e in groups.entries) ...[
            if (e.key != groups.keys.first) const Divider(height: 18),
            InkWell(
              onTap: () => setState(() {
                _openFailures.contains(e.key) ? _openFailures.remove(e.key) : _openFailures.add(e.key);
              }),
              child: Row(children: [
                const Icon(Icons.gpp_maybe, color: DawadiyaColors.warning),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                      '${e.value.first['kind'] == 'admin' ? 'مسؤول' : 'محصّل'}: «${e.value.first['account']}»'
                      '${e.value.first['known'] == false ? ' (حساب غير موجود)' : ''}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      '${e.value.length} ${e.value.length == 1 ? 'محاولة' : 'محاولات'} • '
                      'آخرها ${_ago(e.value.first['at'])}'
                      '${'${e.value.first['device'] ?? ''}'.isEmpty ? '' : ' • ${e.value.first['device']}'}',
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ]),
                ),
                Icon(_openFailures.contains(e.key) ? Icons.expand_less : Icons.expand_more),
              ]),
            ),
            if (_openFailures.contains(e.key))
              for (final f in e.value)
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 34, top: 4),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      formatFullTimestamp(DateTime.parse('${f['at']}').toLocal()),
                      style: const TextStyle(fontSize: 12, color: Colors.black54),
                    ),
                  ),
                ),
          ],
        ]),
      ),
    ];
  }
}

const _countryNames = {
  'SA': 'السعودية',
  'YE': 'اليمن',
  'AE': 'الإمارات',
  'OM': 'عُمان',
  'KW': 'الكويت',
  'QA': 'قطر',
  'BH': 'البحرين',
  'EG': 'مصر',
  'JO': 'الأردن',
  'US': 'أمريكا',
  'GB': 'بريطانيا',
  'DE': 'ألمانيا',
  'FR': 'فرنسا',
  'TR': 'تركيا',
};
