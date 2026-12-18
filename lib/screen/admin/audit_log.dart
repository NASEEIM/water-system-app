// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

/// قسم في سجل الرقابة: أيقونة ولون وأنواع العمليات اللي تحته
class _AuditCat {
  final String label;
  final IconData icon;
  final Color color;
  final List<String> types;
  final bool ownerOnly;
  const _AuditCat(this.label, this.icon, this.color, this.types, {this.ownerOnly = false});
}

const _auditCats = <_AuditCat>[
  _AuditCat('إضافة عدادات', Icons.add_circle_outline_rounded, Color(0xFF1E88E5), ['create_meter']),
  _AuditCat('تعديل معلومات العملاء', Icons.manage_accounts_outlined, Color(0xFF5E35B1),
      ['patch_meter', 'reset_client_password']),
  _AuditCat('القراءات والفواتير', Icons.speed_rounded, Color(0xFF00897B),
      ['record_reading', 'mark_skipped', 'set_month_fees', 'set_unit_price', 'set_invoice_start']),
  _AuditCat('السداد', Icons.payments_outlined, Color(0xFF2E7D32),
      ['pay', 'cancel_month_payments', 'cancel_cash', 'hand_over_cash']),
  _AuditCat('الشحن والمحافظ', Icons.account_balance_wallet_outlined, Color(0xFF00838F),
      ['submit_deposit', 'confirm_deposit', 'reject_deposit']),
  _AuditCat('الصيانة', Icons.build_circle_outlined, Color(0xFFEF6C00),
      ['save_expense', 'delete_expense', 'upload_expense_image']),
  _AuditCat('الأرشفة والحذف', Icons.archive_outlined, Color(0xFF6D4C41),
      ['archive_meter', 'restore_meter', 'delete_meter', 'replace_meter', 'wipe_test_data']),
  _AuditCat('التنبيهات والبلاغات', Icons.campaign_outlined, Color(0xFFD81B60),
      ['save_announcement', 'end_announcement', 'create_report', 'update_report', 'broadcast']),
  _AuditCat('الأمان', Icons.shield_outlined, Color(0xFFC62828), [
    'login_failed', 'change_password', 'set_pin', 'set_recovery_code', 'recover_password',
    'recover_failed', 'revoke_session', 'revoke_other_sessions', 'dismiss_account', 'restore_account',
    'session_idle', 'email_verified', 'email_removed', 'email_unsubscribed',
  ]),
  _AuditCat('الموظفين', Icons.badge_outlined, Color(0xFF3949AB), ['save_staff', 'delete_staff']),
  _AuditCat('المسؤولين', Icons.admin_panel_settings_outlined, Color(0xFF0A2A66),
      ['save_admin', 'delete_admin', 'request_approval', 'decide_approval', 'patch_settings'],
      ownerOnly: true),
  _AuditCat('نسخ التطبيق', Icons.system_update_rounded, Color(0xFF546E7A), [
    'upload_release', 'publish_release', 'unpublish_release', 'archive_release', 'unarchive_release',
    'delete_release', 'upload_windows', 'publish_windows', 'unpublish_windows', 'archive_windows',
    'unarchive_windows', 'delete_windows', 'seed_demo',
  ], ownerOnly: true),
];

_AuditCat? _auditCatOf(String type) {
  for (final c in _auditCats) {
    if (c.types.contains(type)) return c;
  }
  return null;
}

/// عمليات متتالية من نفس النوع والشخص والعداد خلال 3 دقائق تنضم في سطر واحد
List<({Map<String, dynamic> e, int count})> _mergeAuditDuplicates(List<Map<String, dynamic>> list) {
  final out = <({Map<String, dynamic> e, int count})>[];
  for (final e in list) {
    if (out.isNotEmpty) {
      final last = out.last;
      final a = DateTime.tryParse('${last.e['atIso']}');
      final b = DateTime.tryParse('${e['atIso']}');
      final same = last.e['type'] == e['type'] &&
          last.e['actor'] == e['actor'] &&
          last.e['meterId'] == e['meterId'] &&
          a != null &&
          b != null &&
          a.difference(b).inMinutes.abs() <= 3 &&
          // القراءات والسداد كل وحدة لها مبلغها: ما ندمجها
          !const {'record_reading', 'pay', 'confirm_deposit', 'submit_deposit'}.contains(e['type']);
      if (same) {
        out[out.length - 1] = (e: last.e, count: last.count + 1);
        continue;
      }
    }
    out.add((e: e, count: 1));
  }
  return out;
}

String _auditDayLabel(DateTime local) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final d = DateTime(local.year, local.month, local.day);
  final diff = today.difference(d).inDays;
  if (diff == 0) return 'اليوم';
  if (diff == 1) return 'أمس';
  final full = formatFullTimestamp(local);
  final i = full.indexOf(' الساعة');
  return i > 0 ? full.substring(0, i) : full;
}

extension _AuditLogPart on _DawadiyaControllerScreenState {
  bool get _serverAudit => _sync?.loggedIn == true && (_sync?.isAdminRole ?? false);

  /// الفترة بتوقيت الرياض (UTC+3) ← من/إلى بتوقيت UTC
  (DateTime?, DateTime?) _auditRange() {
    final y = _auditYear;
    if (y == null) return (null, null);
    DateTime r(int y, int m, int d) => DateTime.utc(y, m, d).subtract(const Duration(hours: 3));
    final mi = _auditMonth == null ? 0 : kArabicMonthNames.indexOf(_auditMonth!) + 1;
    if (mi <= 0) return (r(y, 1, 1), r(y + 1, 1, 1));
    final d = _auditDay;
    if (d == null) return (r(y, mi, 1), r(y, mi + 1, 1));
    return (r(y, mi, d), r(y, mi, d + 1));
  }

  String _auditPeriodLabel() {
    if (_auditYear == null) return 'كل الفترات';
    if (_auditMonth == null) return 'سنة $_auditYear';
    if (_auditDay == null) return '$_auditMonth $_auditYear';
    return '$_auditDay $_auditMonth $_auditYear';
  }

  Future<void> _saveAuditFilter() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('audit_filter_v1', '${_auditYear ?? ''}|${_auditMonth ?? ''}|${_auditDay ?? ''}');
    } catch (_) {}
  }

  Future<void> _restoreAuditFilter() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final v = prefs.getString('audit_filter_v1');
      if (v == null) return;
      final p = v.split('|');
      if (p.length != 3 || !mounted) return;
      setState(() {
        _auditYear = int.tryParse(p[0]);
        _auditMonth = p[1].isEmpty || _auditYear == null ? null : p[1];
        _auditDay = _auditMonth == null ? null : int.tryParse(p[2]);
      });
    } catch (_) {}
  }

  Future<void> _loadAudit({bool force = false}) async {
    final sync = _sync;
    if (sync == null || !sync.loggedIn) return;
    final key = '${_auditYear ?? ''}|${_auditMonth ?? ''}|${_auditDay ?? ''}';
    if (!force && (key == _auditKey || _auditLoading)) return;
    _auditKey = key;
    _auditLoading = true;
    final (from, to) = _auditRange();
    final r = await sync.api.events(limit: 40, from: from, to: to);
    _auditLoading = false;
    if (!mounted) return;
    setState(() {
      if (r.ok) {
        final counts = (r.body['counts'] as Map?) ?? const {};
        _auditCounts = {for (final e in counts.entries) '${e.key}': (e.value as num).toInt()};
        _auditRecent = [
          for (final e in (r.body['events'] as List?) ?? const []) Map<String, dynamic>.from(e as Map)
        ];
        _auditError = null;
      } else {
        _auditError = r.isNetworkError ? 'سجل الرقابة يحتاج إنترنت.' : (r.error ?? 'تعذّر تحميل السجل.');
        _auditKey = '';
      }
    });
  }

  String _auditMoney(Object? v) {
    final n = (v is num) ? v.toDouble() : double.tryParse('$v') ?? 0;
    return '${n.toStringAsFixed(n == n.roundToDouble() ? 0 : 2)} ر.ي';
  }

  String _auditMeterName(Map<String, dynamic> e) {
    final p = (e['payload'] as Map?) ?? const {};
    if (p['clientName'] != null) return '${p['clientName']} (${p['meterNumber'] ?? ''})';
    final id = e['meterId'];
    if (id == null) return '';
    for (final m in _store.meters) {
      if (m.id == id) return '${m.clientName} (${m.meterNumber})';
    }
    return '';
  }

  /// نص بسيط لكل عملية: عنوان قصير وتفاصيل
  ({String title, String detail}) _auditDescribe(Map<String, dynamic> e) {
    final p = Map<String, dynamic>.from((e['payload'] as Map?) ?? const {});
    final who = _auditMeterName(e);
    String w(String s) => who.isEmpty ? s : '$s — $who';
    switch (e['type']) {
      case 'create_meter':
        return (title: w('عداد جديد'), detail: 'الرصيد السابق: ${_auditMoney(p['openingBalance'] ?? 0)}');
      case 'record_reading':
        final old = p['oldReading'];
        return (
          title: w('قراءة ${p['month'] ?? ''}'),
          detail: 'القراءة ${p['reading']}${old != null ? ' (كانت $old)' : ''} • الفاتورة ${_auditMoney(p['amount'])}'
              '${p['invoiceNumber'] != null ? ' • رقم ${p['invoiceNumber']}' : ''}',
        );
      case 'pay':
        return (
          title: w('سداد ${_auditMoney(p['amount'])}'),
          detail: p['fromWallet'] == true
              ? 'من المحفظة'
              : p['method'] == 'collector'
                  ? 'نقداً مع المحصّل (عُهدة)'
                  : 'طريقة الدفع: ${p['method'] ?? 'نقداً'}',
        );
      case 'cancel_cash':
        return (
          title: w('إلغاء مبلغ محصّل ${_auditMoney(p['amount'])}'),
          detail: 'المحصّل: ${p['collector'] ?? ''} • السبب: ${p['reason'] ?? ''}',
        );
      case 'hand_over_cash':
        return (
          title: 'استلام مبالغ من المحصّل ${p['name'] ?? p['collector'] ?? ''}',
          detail: '${p['count'] ?? 0} عملية • ${_auditMoney(p['amount'])}',
        );
      case 'cancel_month_payments':
        return (title: w('إلغاء سداد ${p['month'] ?? ''}'), detail: 'المبلغ ${_auditMoney(p['amount'])}');
      case 'set_month_fees':
        return (
          title: w('رسوم ${p['month'] ?? ''}'),
          detail: 'اشتراك ${_auditMoney(p['sub'])} • أخرى ${_auditMoney(p['other'])}',
        );
      case 'set_unit_price':
        return (title: 'سعر الوحدة', detail: 'من ${_auditMoney(p['old'])} إلى ${_auditMoney(p['new'])}');
      case 'set_invoice_start':
        return (title: 'بداية ترقيم الفواتير', detail: 'من ${p['old']} إلى ${p['new']}');
      case 'patch_meter':
        final f = (p['fields'] is List) ? (p['fields'] as List).join('، ') : '${p['fields'] ?? ''}';
        return (title: w('تعديل بيانات العميل'), detail: f.isEmpty ? '' : 'الحقول: $f');
      case 'reset_client_password':
        return (title: w('كلمة مرور مؤقتة للعميل'), detail: '');
      case 'submit_deposit':
        return (title: w('طلب شحن ${_auditMoney(p['amount'])}'), detail: 'عبر ${p['channel'] ?? ''}');
      case 'confirm_deposit':
        return (
          title: w('تأكيد شحن ${_auditMoney(p['amount'])}'),
          detail: 'رصيد المحفظة بعده ${_auditMoney(p['walletAfter'])}',
        );
      case 'reject_deposit':
        return (title: w('رفض طلب شحن'), detail: '${p['note'] ?? ''}');
      case 'save_expense':
        return (
          title: p['edit'] == true ? 'تعديل مصروف صيانة' : 'مصروف صيانة جديد',
          detail: '${p['itemName'] ?? ''} • ${_auditMoney(p['amount'])}'
              '${p['oldAmount'] != null ? ' (كان ${_auditMoney(p['oldAmount'])})' : ''}',
        );
      case 'delete_expense':
        return (title: 'حذف مصروف صيانة', detail: '${p['itemName'] ?? ''} • ${_auditMoney(p['amount'])}');
      case 'upload_expense_image':
        return (title: 'صورة فاتورة صيانة', detail: '');
      case 'archive_meter':
        return (title: w('أرشفة عداد'), detail: '');
      case 'restore_meter':
        return (title: w('استرجاع من الأرشيف'), detail: '');
      case 'delete_meter':
        return (title: w('حذف عداد نهائياً'), detail: '');
      case 'replace_meter':
        return (
          title: w('تبديل العداد'),
          detail: 'من ${p['fromMonth'] ?? ''} • قراءة البداية ${p['startReading'] ?? '-'}',
        );
      case 'wipe_test_data':
        return (title: 'مسح بيانات التجربة وتصفير السجل', detail: '${p['meters'] ?? 0} عداد');
      case 'save_announcement':
        return (
          title: '${p['edit'] == true ? 'تعديل' : 'نشر'} تنبيه: ${p['title'] ?? ''}',
          detail: '${p['audience'] ?? ''}${p['startsAt'] != null ? ' • مجدول' : ''}',
        );
      case 'end_announcement':
        return (title: 'إنهاء تنبيه: ${p['title'] ?? ''}', detail: '');
      case 'create_report':
        return (title: w('بلاغ جديد'), detail: '');
      case 'update_report':
        return (title: w('تحديث بلاغ'), detail: 'الحالة: ${p['status'] ?? ''}');
      case 'login_failed':
        return (
          title: 'محاولة دخول فاشلة',
          detail: '${p['account'] ?? ''}${p['device'] != null ? ' • ${p['device']}' : ''}',
        );
      case 'change_password':
        return (title: w('تغيير كلمة المرور'), detail: '');
      case 'set_pin':
        return (title: 'تفعيل رمز التحقق (PIN)', detail: '');
      case 'set_recovery_code':
        return (title: w('رمز الاستعادة'), detail: '');
      case 'recover_password':
        return (title: w('استرجاع كلمة المرور'), detail: '');
      case 'recover_failed':
        return (title: 'محاولة استرجاع فاشلة', detail: '${p['account'] ?? ''}');
      case 'revoke_session':
        return (title: 'إنهاء جلسة', detail: '${p['username'] ?? ''}');
      case 'revoke_other_sessions':
        return (title: 'إنهاء الجلسات الأخرى', detail: '${p['count'] ?? ''} جلسة');
      case 'dismiss_account':
        return (title: 'إيقاف حساب', detail: '${p['name'] ?? p['username'] ?? ''}');
      case 'restore_account':
        return (title: 'إرجاع حساب', detail: '${p['name'] ?? p['username'] ?? ''}');
      case 'save_staff':
        return (
          title: p['new'] == true ? 'موظف جديد' : 'تعديل موظف',
          detail: '${p['username'] ?? ''}${p['isActive'] == false ? ' • موقوف' : ''}',
        );
      case 'delete_staff':
        return (title: 'حذف موظف', detail: '${p['username'] ?? ''}');
      case 'save_admin':
        return (title: 'حساب مسؤول', detail: '${p['username'] ?? ''}');
      case 'delete_admin':
        return (title: 'حذف مسؤول نهائياً', detail: '${p['name'] ?? ''} (${p['username'] ?? ''})');
      case 'request_approval':
        return (title: 'طلب موافقة', detail: '${p['title'] ?? ''}');
      case 'decide_approval':
        return (title: p['approve'] == true ? 'موافقة على طلب' : 'رفض طلب', detail: '');
      case 'patch_settings':
        final f = (p['fields'] is List) ? (p['fields'] as List).join('، ') : '';
        return (title: 'تعديل الإعدادات', detail: f);
      // نسخ التطبيق (جوال وكمبيوتر)
      case 'upload_release':
      case 'upload_windows':
      case 'publish_release':
      case 'publish_windows':
      case 'unpublish_release':
      case 'unpublish_windows':
      case 'archive_release':
      case 'archive_windows':
      case 'unarchive_release':
      case 'unarchive_windows':
      case 'delete_release':
      case 'delete_windows':
        final t = '${e['type']}';
        final pc = t.endsWith('_windows') ? 'الكمبيوتر' : 'الجوال';
        final ver = '${p['versionName'] ?? (p['versionCode'] != null ? '1.0.${p['versionCode']}' : '')}';
        const verbs = {
          'upload': 'وصلت نسخة', 'publish': 'نشر نسخة', 'unpublish': 'إيقاف نشر نسخة',
          'archive': 'أرشفة نسخة', 'unarchive': 'استرجاع نسخة', 'delete': 'حذف نسخة',
        };
        final verb = verbs[t.substring(0, t.lastIndexOf('_'))] ?? t;
        return (
          title: '$verb $pc${ver.isEmpty ? '' : ' $ver'}',
          detail: p['forced'] == true ? 'تحديث إجباري' : (p['forced'] == false ? 'تحديث اختياري' : ''),
        );
      case 'broadcast':
        return (title: 'رسالة جماعية: ${p['title'] ?? ''}', detail: '${p['count'] ?? 0} عميل');
      case 'email_verified':
        return (title: w('توثيق البريد'), detail: '');
      case 'email_removed':
        return (title: w('حذف البريد'), detail: '');
      case 'email_unsubscribed':
        return (title: w('إيقاف رسائل البريد'), detail: '');
      case 'mark_skipped':
        return (title: w('تخطي قراءة ${p['month'] ?? ''}'), detail: '${p['reason'] ?? ''}${p['note'] != null ? ' • ${p['note']}' : ''}');
      case 'seed_demo':
        return (title: 'بيانات تجربة', detail: '${p['count'] ?? 0} عداد');
      case 'session_idle':
        return (title: 'خروج تلقائي لعدم الاستخدام', detail: '${p['days'] ?? ''} يوم');
      default:
        return (title: 'عملية أخرى', detail: '${e['type']}');
    }
  }

  /// سطر عملية مختصر وملوّن، يتوسع بالضغط
  Widget _auditRow(({Map<String, dynamic> e, int count}) item) {
    final e = item.e;
    final cat = _auditCatOf('${e['type']}');
    final color = cat?.color ?? DawadiyaColors.blue;
    final d = _auditDescribe(e);
    final at = DateTime.tryParse('${e['atIso']}')?.toLocal();
    final time = at == null ? '${e['at'] ?? ''}' : formatClock12(at);
    final actor = (_session?.isOwner ?? false) ? '${e['actor']}' : '${e['actor']}'.replaceAll('المالك', 'الإدارة');
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: Color.alphaBlend(color.withOpacity(0.07), DawadiyaColors.tint(Colors.white)),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withOpacity(0.25)),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          dense: true,
          visualDensity: VisualDensity.compact,
          tilePadding: const EdgeInsetsDirectional.only(start: 10, end: 6),
          childrenPadding: const EdgeInsetsDirectional.fromSTEB(14, 0, 14, 10),
          leading: Icon(cat?.icon ?? Icons.history, color: color, size: 22),
          title: Text(
            item.count > 1 ? '${d.title}  ×${item.count}' : d.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: DawadiyaColors.text),
          ),
          subtitle: Text('$time • $actor',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: DawadiyaColors.muted)),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (d.detail.isNotEmpty)
              Text(d.detail, style: TextStyle(fontSize: 13, color: DawadiyaColors.text)),
            const SizedBox(height: 4),
            Text(at == null ? '${e['at'] ?? ''}' : formatFullTimestamp(at),
                style: TextStyle(fontSize: 12, color: DawadiyaColors.muted)),
            if (item.count > 1)
              Text('تكررت ${item.count} مرات خلال دقائق',
                  style: TextStyle(fontSize: 12, color: DawadiyaColors.muted)),
          ],
        ),
      ),
    );
  }

  /// قائمة مقسّمة على الأيام
  List<Widget> _auditGrouped(List<Map<String, dynamic>> events) {
    final out = <Widget>[];
    String? day;
    for (final item in _mergeAuditDuplicates(events)) {
      final at = DateTime.tryParse('${item.e['atIso']}')?.toLocal();
      final label = at == null ? '' : _auditDayLabel(at);
      if (label != day) {
        day = label;
        out.add(Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 6),
          child: Text(label,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: DawadiyaColors.deep)),
        ));
      }
      out.add(_auditRow(item));
    }
    return out;
  }

  Widget _auditPill(String label, IconData icon, VoidCallback? onTap) {
    final enabled = onTap != null;
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: SizedBox(
        height: 40,
        child: _filterPill(icon: icon, label: label, onTap: onTap ?? () {}),
      ),
    );
  }

  Widget _buildServerAuditTab() {
    if (!_auditPrefsLoaded) {
      _auditPrefsLoaded = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await _restoreAuditFilter();
        _loadAudit(force: true);
      });
    } else {
      final key = '${_auditYear ?? ''}|${_auditMonth ?? ''}|${_auditDay ?? ''}';
      if (key != _auditKey && !_auditLoading) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _loadAudit());
      }
    }
    final isOwner = _session?.isOwner ?? false;
    final cats = [for (final c in _auditCats) if (!c.ownerOnly || isOwner) c];
    final counts = _auditCounts ?? const <String, int>{};
    int countOf(_AuditCat c) => c.types.fold(0, (s, t) => s + (counts[t] ?? 0));
    final total = counts.values.fold(0, (a, b) => a + b);
    final now = DateTime.now();
    final years = [for (var y = now.year; y >= 2025; y--) y];

    void setFilter(void Function() f) {
      setState(f);
      _saveAuditFilter();
    }

    return RefreshIndicator(
      onRefresh: () => _loadAudit(force: true),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 110),
        children: [
          Row(
            children: [
              Expanded(
                child: _auditPill(_auditYear?.toString() ?? 'كل السنوات', Icons.event_note_rounded, () async {
                  final v = await _pickFromList('السنة', ['الكل', for (final y in years) '$y'],
                      _auditYear?.toString() ?? 'الكل');
                  if (v == null) return;
                  setFilter(() {
                    _auditYear = int.tryParse(v);
                    if (_auditYear == null) {
                      _auditMonth = null;
                      _auditDay = null;
                    }
                  });
                }),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _auditPill(
                    _auditMonth ?? 'كل الشهور',
                    Icons.calendar_month_rounded,
                    _auditYear == null
                        ? null
                        : () async {
                            final v = await _pickFromList(
                                'الشهر', ['الكل', ...kArabicMonthNames], _auditMonth ?? 'الكل');
                            if (v == null) return;
                            setFilter(() {
                              _auditMonth = v == 'الكل' ? null : v;
                              _auditDay = null;
                            });
                          }),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _auditPill(
                    _auditDay == null ? 'كل الأيام' : 'يوم $_auditDay',
                    Icons.today_rounded,
                    _auditMonth == null
                        ? null
                        : () async {
                            final mi = kArabicMonthNames.indexOf(_auditMonth!) + 1;
                            final days = DateTime(_auditYear!, mi + 1, 0).day;
                            final v = await _pickFromList('اليوم', ['الكل', for (var d = 1; d <= days; d++) '$d'],
                                _auditDay?.toString() ?? 'الكل');
                            if (v == null) return;
                            setFilter(() => _auditDay = int.tryParse(v));
                          }),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // سطر ملخص: وش اللي معروض
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: DawadiyaColors.tint(const Color(0xFFEAF3FE)),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                const Icon(Icons.fact_check_outlined, color: DawadiyaColors.blue, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _auditError ??
                        (_auditCounts == null
                            ? 'جاري التحميل...'
                            : '${_auditPeriodLabel()} • $total عملية'),
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: DawadiyaColors.text),
                  ),
                ),
                if (_auditLoading)
                  const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
              ],
            ),
          ),
          const SizedBox(height: 10),
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 0.98,
            children: [
              for (final c in cats)
                Builder(builder: (_) {
                  final n = countOf(c);
                  return Opacity(
                    opacity: n == 0 ? 0.45 : 1,
                    child: Material(
                      color: DawadiyaColors.tint(Colors.white),
                      borderRadius: BorderRadius.circular(16),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () {
                          if (n == 0) {
                            _showSnack('ما فيه عمليات «${c.label}» في ${_auditPeriodLabel()}.');
                            return;
                          }
                          _openAuditCategory(c);
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              CircleAvatar(
                                radius: 18,
                                backgroundColor: c.color.withOpacity(0.12),
                                child: Icon(c.icon, color: c.color, size: 21),
                              ),
                              const SizedBox(height: 4),
                              Text('$n',
                                  style: TextStyle(
                                      fontSize: 16, fontWeight: FontWeight.w900, color: DawadiyaColors.text)),
                              Text(c.label,
                                  maxLines: 2,
                                  textAlign: TextAlign.center,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 11.5, height: 1.15, color: DawadiyaColors.muted)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Icon(Icons.history_rounded, color: DawadiyaColors.deep, size: 20),
              const SizedBox(width: 6),
              Expanded(
                child: Text('آخر العمليات',
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900, color: DawadiyaColors.text)),
              ),
              TextButton(
                onPressed: total == 0 ? null : () => _openAuditCategory(null),
                child: const Text('عرض الكل'),
              ),
            ],
          ),
          if (_auditRecent.isEmpty && _auditCounts != null)
            Padding(
              padding: const EdgeInsets.all(20),
              child: Center(
                  child: Text('ما فيه عمليات في هذي الفترة.', style: TextStyle(color: DawadiyaColors.muted))),
            )
          else
            ..._auditGrouped(_auditRecent.take(30).toList()),
        ],
      ),
    );
  }

  void _openAuditCategory(_AuditCat? cat) {
    final sync = _sync;
    if (sync == null) return;
    final (from, to) = _auditRange();
    final isOwner = _session?.isOwner ?? false;
    final types = cat?.types ??
        [for (final c in _auditCats) if (!c.ownerOnly || isOwner) ...c.types];
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => _AuditCategoryPage(
        title: cat?.label ?? 'كل العمليات',
        color: cat?.color ?? DawadiyaColors.blue,
        period: _auditPeriodLabel(),
        load: (q) => sync.api.events(limit: 500, from: from, to: to, types: cat == null ? const [] : types, q: q),
        build: (events) => _auditGrouped(events),
      ),
    ));
  }
}

/// صفحة قسم: بحث، والعمليات مقسّمة على الأيام
class _AuditCategoryPage extends StatefulWidget {
  final String title;
  final Color color;
  final String period;
  final Future<ApiResponse> Function(String q) load;
  final List<Widget> Function(List<Map<String, dynamic>> events) build;
  const _AuditCategoryPage({
    required this.title,
    required this.color,
    required this.period,
    required this.load,
    required this.build,
  });

  @override
  State<_AuditCategoryPage> createState() => _AuditCategoryPageState();
}

class _AuditCategoryPageState extends State<_AuditCategoryPage> {
  List<Map<String, dynamic>>? _events;
  String? _error;
  String _q = '';
  Timer? _debounce;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _fetch() async {
    final my = ++_seq;
    final r = await widget.load(_q);
    if (!mounted || my != _seq) return;
    setState(() {
      if (r.ok) {
        _events = [
          for (final e in (r.body['events'] as List?) ?? const []) Map<String, dynamic>.from(e as Map)
        ];
        _error = null;
      } else {
        _error = r.isNetworkError ? 'يحتاج إنترنت.' : (r.error ?? 'تعذّر التحميل.');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final events = _events;
    return Scaffold(
      backgroundColor: DawadiyaColors.tint(const Color(0xFFEFF5FC)),
      appBar: AppBar(
        backgroundColor: widget.color,
        foregroundColor: Colors.white,
        title: Text(widget.title, style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: TextField(
              decoration: InputDecoration(
                hintText: 'بحث (اسم، رقم عداد، موظف...)',
                prefixIcon: const Icon(Icons.search_rounded),
                isDense: true,
                filled: true,
                fillColor: DawadiyaColors.tint(Colors.white),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(30), borderSide: BorderSide.none),
              ),
              onChanged: (v) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 450), () {
                  _q = v;
                  _fetch();
                });
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                _error ??
                    (events == null
                        ? 'جاري التحميل...'
                        : '${widget.period} • ${events.length}${events.length >= 500 ? '+ (آخر 500)' : ''} عملية'),
                style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted, fontWeight: FontWeight.w600),
              ),
            ),
          ),
          Expanded(
            child: events == null
                ? (_error == null ? const Center(child: CircularProgressIndicator()) : const SizedBox())
                : events.isEmpty
                    ? const Center(child: Text('ما فيه نتائج.'))
                    : RefreshIndicator(
                        onRefresh: _fetch,
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                          children: widget.build(events),
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}
