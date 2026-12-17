// الرسائل والمناسبات (المالك والمسؤول):
// 1) رسالة جماعية: تكتبها بنفسك وتختار وين تروح ولمين.
// 2) قوالب رسائل السداد والفواتير (المالك): التعديل يطبق على الرسائل الجاية بس.
// 3) المناسبات (المالك): عبارة تنضاف لرسائل السداد والفواتير من تاريخ لتاريخ.
// صفحة مستقلة على الهيكل الجديد: تقرأ وتكتب عن طريق AppState.

import 'package:dawadiya_core/dawadiya_core.dart';
import 'package:flutter/material.dart';

import '../state/app_state.dart';
import '../platform/platform_utils.dart';
import '../theme/dawadiya_theme.dart';

class MessagesPage extends StatefulWidget {
  const MessagesPage({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MessagesPage()));

  @override
  State<MessagesPage> createState() => _MessagesPageState();
}

class _MessagesPageState extends State<MessagesPage> {
  final _app = AppState.I;
  int _tab = 0;

  // ---- الرسالة الجماعية
  final _title = TextEditingController();
  final _body = TextEditingController();
  bool _toApp = true;
  bool _toPush = true;
  bool _toMail = false;
  String _audience = 'all';
  String? _zone;
  String? _square;
  bool _sending = false;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  DawadiyaStore get _store => _app.store;

  List<String> get _zones {
    final s = <String>{};
    for (final m in _store.meters) {
      if (!m.isArchived && m.zoneName.trim().isNotEmpty) s.add(m.zoneName.trim());
    }
    return s.toList()..sort();
  }

  List<String> _squares(String? zone) {
    final s = <String>{};
    for (final m in _store.meters) {
      if (!m.isArchived && m.zoneName.trim() == (zone ?? '') && m.squareName.trim().isNotEmpty) {
        s.add(m.squareName.trim());
      }
    }
    return s.toList()..sort();
  }

  int get _targetCount => _store.meters.where((m) {
        if (m.isArchived) return false;
        return switch (_audience) {
          'zone' => m.zoneName.trim() == (_zone ?? ''),
          'square' => m.zoneName.trim() == (_zone ?? '') && m.squareName.trim() == (_square ?? ''),
          'arrears' => m.totalUnpaidAmount > 0,
          _ => true,
        };
      }).length;

  Future<void> _send() async {
    final title = _title.text.trim();
    final body = _body.text.trim();
    if (title.isEmpty || body.isEmpty) {
      _app.toast('اكتب عنوان ونص الرسالة.', isError: true);
      return;
    }
    if (!_toApp && !_toPush && !_toMail) {
      _app.toast('اختر وين تروح الرسالة.', isError: true);
      return;
    }
    final where = [if (_toApp) 'التطبيق', if (_toPush) 'الجوال', if (_toMail) 'البريد'].join(' + ');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('إرسال الرسالة'),
        content: Text('بتروح لـ $_targetCount عميل تقريباً عن طريق: $where.\nمتأكد؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('رجوع')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('إرسال')),
        ],
      ),
    );
    if (ok != true) return;
    final sync = _app.sync;
    if (sync == null) return;
    setState(() => _sending = true);
    final r = await sync.sendNowResult('send_broadcast', {
      'title': title,
      'body': body,
      'channels': {'app': _toApp, 'push': _toPush, 'email': _toMail},
      'audience': _audience,
      'zone': _zone ?? '',
      'square': _square ?? '',
    });
    if (!mounted) return;
    setState(() => _sending = false);
    if (r.error != null) {
      _app.toast(r.error!, isError: true);
      return;
    }
    final b = r.body;
    final days = (b['emailDays'] as num?)?.toInt() ?? 0;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.check_circle, color: DawadiyaColors.success, size: 40),
        title: const Text('انرسلت ✅'),
        content: Text([
          'العملاء: ${b['count']}',
          if (_toApp) 'إشعار في التطبيق: ${b['app']}',
          if (_toPush) 'جوالات: ${b['push']}',
          if (_toMail) 'بريد: ${b['email']}${days > 1 ? ' (يتوزع على $days أيام بسبب حد البريد اليومي)' : ''}',
        ].join('\n')),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('تمام'))],
      ),
    );
    _title.clear();
    _body.clear();
    _app.changed();
  }

  // ---- القوالب والمناسبات (حفظ على السيرفر)
  Future<bool> _saveSettings(Map<String, dynamic> fields) async {
    final sync = _app.sync;
    if (sync == null) return false;
    final r = await sync.sendNowResult('patch_settings', {'fields': fields});
    if (r.error != null) {
      _app.toast(r.error!, isError: true);
      return false;
    }
    await _app.save(persistOnly: true);
    _app.changed();
    _app.toast('تم الحفظ ✅');
    return true;
  }

  static const _sample = {
    'الاسم': 'محمد',
    'الشهر': 'يناير 2027',
    'القراءة': '1250',
    'المبلغ': '3,500.00',
    'المتبقي': '1,200.00',
    'إنذار': '',
    'حالة_الحساب': 'المتبقي عليكم: 1,200.00 ر.ي.',
    'المحفظة': ' رصيد محفظتك: 300.00 ر.ي.',
    'ملاحظة': '',
    'الإيصال': 'تحويل كريمي #5521',
    'المحصل': 'أحمد',
    'التوزيع': '',
    'رقم_العملية': 'A1B2C3D4',
  };

  Future<void> _editTemplate(MessageTemplate t) async {
    final custom = _store.messageTemplates[t.key];
    final titleCtrl = TextEditingController(text: custom?['title'] ?? t.title);
    final bodyCtrl = TextEditingController(text: custom?['body'] ?? t.body);
    TextEditingController focused = bodyCtrl;
    final saved = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(builder: (c, setLocal) {
        final preview = DawadiyaStore()
          ..messageTemplates = {t.key: {'title': titleCtrl.text, 'body': bodyCtrl.text}}
          ..occasions = _store.occasions;
        final p = preview.renderMessage(t.key, _sample);
        return Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(c).viewInsets.bottom + 16),
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Text('رسالة: ${t.label}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 10),
              TextField(
                controller: titleCtrl,
                onTap: () => focused = titleCtrl,
                onChanged: (_) => setLocal(() {}),
                decoration: const InputDecoration(labelText: 'العنوان', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: bodyCtrl,
                onTap: () => focused = bodyCtrl,
                onChanged: (_) => setLocal(() {}),
                minLines: 3,
                maxLines: 6,
                decoration: const InputDecoration(labelText: 'النص', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 8),
              const Text('اضغط كلمة عشان تنضاف (تتبدّل تلقائياً):', style: TextStyle(fontSize: 12.5)),
              Wrap(spacing: 6, children: [
                for (final v in t.vars)
                  ActionChip(
                    label: Text('{$v}'),
                    onPressed: () {
                      final ctrl = focused;
                      final sel = ctrl.selection;
                      final at = sel.isValid ? sel.start : ctrl.text.length;
                      ctrl.text = ctrl.text.replaceRange(at, sel.isValid ? sel.end : at, '{$v}');
                      ctrl.selection = TextSelection.collapsed(offset: at + v.length + 2);
                      setLocal(() {});
                    },
                  ),
              ]),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                    color: const Color(0xFFEAF2FB), borderRadius: BorderRadius.circular(12)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('معاينة', style: TextStyle(fontSize: 12, color: Colors.black54)),
                  Text(p.title, style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text(p.body),
                ]),
              ),
              const SizedBox(height: 12),
              Row(children: [
                TextButton(onPressed: () => Navigator.pop(c, 'reset'), child: const Text('الصيغة الأصلية')),
                const Spacer(),
                TextButton(onPressed: () => Navigator.pop(c), child: const Text('إلغاء')),
                FilledButton(onPressed: () => Navigator.pop(c, 'save'), child: const Text('حفظ')),
              ]),
            ]),
          ),
        );
      }),
    );
    if (saved == null) return;
    final next = Map<String, Map<String, String>>.from(_store.messageTemplates);
    if (saved == 'reset' ||
        (titleCtrl.text.trim() == t.title && bodyCtrl.text.trim() == t.body)) {
      next.remove(t.key);
    } else {
      if (titleCtrl.text.trim().isEmpty || bodyCtrl.text.trim().isEmpty) {
        _app.toast('العنوان والنص ما يكونون فاضيين.', isError: true);
        return;
      }
      next[t.key] = {'title': titleCtrl.text.trim(), 'body': bodyCtrl.text.trim()};
    }
    if (await _saveSettings({'messageTemplates': next})) {
      setState(() => _store.messageTemplates = next);
    }
  }

  Future<void> _editOccasion([Map<String, dynamic>? o]) async {
    final name = TextEditingController(text: '${o?['name'] ?? ''}');
    final text = TextEditingController(text: '${o?['text'] ?? ''}');
    DateTime? start = DateTime.tryParse('${o?['start'] ?? ''}');
    DateTime? end = DateTime.tryParse('${o?['end'] ?? ''}');
    String fmt(DateTime? d) => d == null ? 'اختر' : '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    const presets = {
      'رمضان': 'رمضان كريم 🌙 تقبّل الله صيامكم وقيامكم.',
      'عيد الفطر': 'عيدكم مبارك 🎉 وكل عام وأنتم بخير.',
      'عيد الأضحى': 'عيد أضحى مبارك 🐑 أعاده الله علينا وعليكم بالخير.',
      'مناسبة وطنية': 'كل عام والوطن بخير 🎊',
    };
    final res = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(builder: (c, setLocal) {
        return Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(c).viewInsets.bottom + 16),
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Text(o == null ? 'مناسبة جديدة' : 'تعديل المناسبة',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 8),
              Wrap(spacing: 6, children: [
                for (final e in presets.entries)
                  ActionChip(
                    label: Text(e.key),
                    onPressed: () => setLocal(() {
                      name.text = e.key;
                      text.text = e.value;
                    }),
                  ),
              ]),
              const SizedBox(height: 10),
              TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'اسم المناسبة', border: OutlineInputBorder())),
              const SizedBox(height: 10),
              TextField(
                controller: text,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(
                    labelText: 'العبارة (تطلع أول رسالة السداد والفاتورة)', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.event),
                    label: Text('من: ${fmt(start)}'),
                    onPressed: () async {
                      final d = await showDatePicker(
                          context: c,
                          initialDate: start ?? DateTime.now(),
                          firstDate: DateTime(2025),
                          lastDate: DateTime(2035));
                      if (d != null) setLocal(() => start = d);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.event_available),
                    label: Text('إلى: ${fmt(end)}'),
                    onPressed: () async {
                      final d = await showDatePicker(
                          context: c,
                          initialDate: end ?? start ?? DateTime.now(),
                          firstDate: DateTime(2025),
                          lastDate: DateTime(2035));
                      if (d != null) setLocal(() => end = d);
                    },
                  ),
                ),
              ]),
              const SizedBox(height: 12),
              Row(children: [
                if (o != null)
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: DawadiyaColors.danger),
                    onPressed: () => Navigator.pop(c, 'delete'),
                    child: const Text('حذف'),
                  ),
                const Spacer(),
                TextButton(onPressed: () => Navigator.pop(c), child: const Text('إلغاء')),
                FilledButton(onPressed: () => Navigator.pop(c, 'save'), child: const Text('حفظ')),
              ]),
            ]),
          ),
        );
      }),
    );
    if (res == null) return;
    final list = [for (final x in _store.occasions) Map<String, dynamic>.from(x)];
    if (res == 'delete') {
      list.removeWhere((x) => x['id'] == o!['id']);
    } else {
      if (name.text.trim().isEmpty || text.text.trim().isEmpty || start == null || end == null) {
        _app.toast('عبّي الاسم والعبارة والتاريخين.', isError: true);
        return;
      }
      if (end!.isBefore(start!)) {
        _app.toast('تاريخ النهاية قبل البداية.', isError: true);
        return;
      }
      final item = {
        'id': o?['id'] ?? 'OCC-${DateTime.now().millisecondsSinceEpoch}',
        'name': name.text.trim(),
        'text': text.text.trim(),
        'start': fmt(start),
        'end': fmt(end),
      };
      final i = list.indexWhere((x) => x['id'] == item['id']);
      if (i >= 0) {
        list[i] = item;
      } else {
        list.add(item);
      }
      list.sort((a, b) => '${a['start']}'.compareTo('${b['start']}'));
    }
    if (await _saveSettings({'occasions': list})) {
      setState(() => _store.occasions = list);
    }
  }

  // ------------------------------------------------------------ واجهة

  @override
  Widget build(BuildContext context) {
    final owner = _app.isOwner;
    final tabs = ['رسالة جماعية', if (owner) 'القوالب', if (owner) 'المناسبات'];
    if (_tab >= tabs.length) _tab = 0;
    return Scaffold(
      backgroundColor: DawadiyaColors.navy,
      body: WaterBackground(
        child: SafeArea(
          child: Column(children: [
            DawadiyaHeader(
              title: 'الرسائل والمناسبات',
              subtitle: 'رسائل العملاء وتهاني المناسبات',
              onBack: () => Navigator.of(context).pop(),
            ),
            if (tabs.length > 1)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
                child: Wrap(spacing: 8, children: [
                  for (var i = 0; i < tabs.length; i++)
                    ChoiceChip(
                      label: Text(tabs[i]),
                      selected: _tab == i,
                      onSelected: (_) => setState(() => _tab = i),
                    ),
                ]),
              ),
            Expanded(
              child: WideCenter(
                child: switch (tabs[_tab]) {
                  'القوالب' => _templatesTab(),
                  'المناسبات' => _occasionsTab(),
                  _ => _broadcastTab(),
                },
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _broadcastTab() {
    const audiences = {'all': 'الكل', 'zone': 'منطقة', 'square': 'مربع', 'arrears': 'عليهم متأخرات'};
    return ListView(padding: const EdgeInsets.fromLTRB(14, 4, 14, 30), children: [
      GlassCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            controller: _title,
            maxLength: 120,
            decoration: const InputDecoration(labelText: 'العنوان (مثلاً: جمعة مباركة)', counterText: ''),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _body,
            minLines: 3,
            maxLines: 8,
            maxLength: 2000,
            decoration: const InputDecoration(labelText: 'نص الرسالة'),
          ),
        ]),
      ),
      const SizedBox(height: 10),
      GlassCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('وين تروح؟', style: TextStyle(fontWeight: FontWeight.bold)),
          CheckboxListTile(
            value: _toApp,
            onChanged: (v) => setState(() => _toApp = v ?? false),
            title: const Text('إشعار داخل التطبيق'),
            secondary: const Icon(Icons.notifications_active_outlined),
            contentPadding: EdgeInsets.zero,
          ),
          CheckboxListTile(
            value: _toPush,
            onChanged: (v) => setState(() => _toPush = v ?? false),
            title: const Text('تنبيه على الجوال'),
            secondary: const Icon(Icons.phone_android),
            contentPadding: EdgeInsets.zero,
          ),
          CheckboxListTile(
            value: _toMail,
            onChanged: (v) => setState(() => _toMail = v ?? false),
            title: const Text('البريد (للي أكدوا بريدهم)'),
            subtitle: const Text('لو كثير، يتوزع على أيام بسبب حد البريد اليومي'),
            secondary: const Icon(Icons.email_outlined),
            contentPadding: EdgeInsets.zero,
          ),
        ]),
      ),
      const SizedBox(height: 10),
      GlassCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('لمين؟', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, children: [
            for (final e in audiences.entries)
              ChoiceChip(
                label: Text(e.value),
                selected: _audience == e.key,
                onSelected: (_) => setState(() => _audience = e.key),
              ),
          ]),
          if (_audience == 'zone' || _audience == 'square') ...[
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: _zones.contains(_zone) ? _zone : null,
              hint: const Text('المنطقة'),
              items: [for (final z in _zones) DropdownMenuItem(value: z, child: Text(z))],
              onChanged: (v) => setState(() {
                _zone = v;
                _square = null;
              }),
            ),
          ],
          if (_audience == 'square') ...[
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: _squares(_zone).contains(_square) ? _square : null,
              hint: const Text('المربع'),
              items: [for (final s in _squares(_zone)) DropdownMenuItem(value: s, child: Text(s))],
              onChanged: (v) => setState(() => _square = v),
            ),
          ],
          const SizedBox(height: 8),
          Text('العدد تقريباً: $_targetCount عميل', style: const TextStyle(fontSize: 12.5)),
        ]),
      ),
      const SizedBox(height: 14),
      FilledButton.icon(
        onPressed: _sending ? null : _send,
        icon: _sending
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.send),
        label: const Text('إرسال'),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
      ),
    ]);
  }

  Widget _templatesTab() {
    return ListView(padding: const EdgeInsets.fromLTRB(14, 4, 14, 30), children: [
      const Padding(
        padding: EdgeInsets.fromLTRB(4, 0, 4, 8),
        child: Text('التعديل يطبق على الرسائل الجاية بس، والقديمة تبقى زي ما هي.',
            style: TextStyle(color: Color(0xFFB9C8EE), fontSize: 12.5)),
      ),
      for (final t in kMessageTemplates)
        SettingsTile(
          icon: Icons.edit_note,
          title: t.label,
          subtitle: _store.messageTemplates.containsKey(t.key) ? 'معدّلة ✏️' : 'الصيغة الأصلية',
          onTap: () => _editTemplate(t),
        ),
    ]);
  }

  Widget _occasionsTab() {
    final now = DateTime.now();
    final active = _store.activeOccasion(now);
    return ListView(padding: const EdgeInsets.fromLTRB(14, 4, 14, 30), children: [
      const Padding(
        padding: EdgeInsets.fromLTRB(4, 0, 4, 8),
        child: Text('العبارة تطلع أول رسائل السداد والفواتير خلال فترة المناسبة بس.',
            style: TextStyle(color: Color(0xFFB9C8EE), fontSize: 12.5)),
      ),
      for (final o in _store.occasions)
        SettingsTile(
          icon: active != null && active['id'] == o['id'] ? Icons.celebration : Icons.event_note,
          title: '${o['name']}${active != null && active['id'] == o['id'] ? ' (شغّالة الحين)' : ''}',
          subtitle: '${o['start']} ← ${o['end']}\n${o['text']}',
          onTap: () => _editOccasion(o),
        ),
      const SizedBox(height: 10),
      OutlinedButton.icon(
        onPressed: () => _editOccasion(),
        icon: const Icon(Icons.add, color: Colors.white),
        label: const Text('إضافة مناسبة', style: TextStyle(color: Colors.white)),
      ),
    ]);
  }
}
