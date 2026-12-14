// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../main.dart';

/// المبالغ اللي يستلمها المحصّل من العملاء (العُهدة): الدين ينقص فوراً،
/// والمبلغ يبقى «عند المحصّل» لين يسلّمه للإدارة.
extension _CashCustodyPart on _DawadiyaControllerScreenState {
  static const _cashGreen = Color(0xFF2E7D32);

  /// يقبل الأرقام العربية والإنجليزية والفاصلة
  double? _parseCashAmount(String t) {
    const ar = '٠١٢٣٤٥٦٧٨٩';
    final b = StringBuffer();
    for (final ch in t.trim().split('')) {
      final i = ar.indexOf(ch);
      b.write(i >= 0 ? '$i' : ch);
    }
    return double.tryParse(b.toString().replaceAll('٫', '.').replaceAll(',', '').replaceAll(' ', ''));
  }

  String _custodyWhen(Object? iso) {
    final d = DateTime.tryParse('${iso ?? ''}');
    return d == null ? '' : formatFullTimestamp(d.toLocal());
  }

  /// يسجّل مبلغ استلمه المحصّل (بدون نت ينحفظ وينرسل بعدين). يرجع رسالة خطأ أو null
  Future<String?> _collectCashFor(MeterRecord meter, double amount, {String note = ''}) async {
    final sync = _sync;
    if (sync == null || !sync.loggedIn) return 'استلام المبالغ يحتاج حساب مربوط بالسيرفر.';
    final body = {
      'meterId': meter.id,
      'amount': amount,
      if (note.isNotEmpty) 'note': note,
    };
    if (_isOfflineSession || !sync.online) {
      sync.send('collect_cash', body, meterId: meter.id);
      _showSnack('انحفظ استلام ${amount.toStringAsFixed(2)} ر.ي، وبينرسل أول ما يرجع النت.');
      return null;
    }
    final r = await sync.sendNowResult('collect_cash', body);
    if (r.error != null) return r.error;
    final held = (r.body['heldTotal'] as num?)?.toDouble() ?? 0;
    final toWallet = (r.body['toWallet'] as num?)?.toDouble() ?? 0;
    _showSnack('تم ✅ استلمت ${amount.toStringAsFixed(2)} ر.ي'
        '${toWallet > 0 ? ' (منها ${toWallet.toStringAsFixed(2)} زيادة راحت لمحفظة العميل)' : ''}. '
        'اللي معك الحين: ${held.toStringAsFixed(2)} ر.ي');
    if (mounted) setState(() {});
    return null;
  }

  /// كم استلم المحصّل من هذا العداد اليوم (null بدون نت)
  Future<double?> _collectedTodayFor(MeterRecord meter) async {
    final sync = _sync;
    if (sync == null || !sync.loggedIn || !sync.online) return null;
    final r = await sync.api.custody(mine: true, meterId: meter.id);
    if (!r.ok) return null;
    final now = DateTime.now();
    var sum = 0.0;
    for (final x in (r.body['items'] as List? ?? const [])) {
      if (x is! Map || x['status'] == 'cancelled') continue;
      final at = DateTime.tryParse('${x['at']}')?.toLocal();
      if (at == null || at.year != now.year || at.month != now.month || at.day != now.day) continue;
      sum += ((x['amount'] as num?) ?? 0).toDouble();
    }
    return sum;
  }

  /// المحصّل يسجّل مبلغ استلمه من العميل
  Future<void> _openCollectCashDialog(SessionInfo session, MeterRecord meter) async {
    final sync = _sync;
    if (sync == null || !sync.loggedIn) {
      _showSnack('استلام المبالغ يحتاج حساب مربوط بالسيرفر.', isError: true);
      return;
    }
    final amountCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    String? error;
    var busy = false;
    double? confirmed;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final amount = _parseCashAmount(amountCtrl.text);
          return AlertDialog(
            icon: const Icon(Icons.payments_outlined, size: 36, color: _cashGreen),
            title: const Text('استلام مبلغ من العميل'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('${meter.clientName} — عداد ${meter.meterNumber}',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 10),
                  if (confirmed == null) ...[
                    TextField(
                      controller: amountCtrl,
                      autofocus: true,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setLocal(() => error = null),
                      decoration: const InputDecoration(
                        labelText: 'المبلغ اللي استلمته (ر.ي)',
                        prefixIcon: Icon(Icons.payments_outlined),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: noteCtrl,
                      maxLength: 200,
                      decoration: const InputDecoration(
                        labelText: 'ملاحظة (اختياري)',
                        counterText: '',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ] else
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: DawadiyaColors.tint(const Color(0xFFE8F5E9)),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        'متأكد إنك استلمت ${confirmed!.toStringAsFixed(2)} ر.ي من ${meter.clientName}؟\n\n'
                        '• المبلغ بينقص من دين العميل فوراً، ويوصله إشعار.\n'
                        '${confirmed! > meter.totalUnpaidAmount + 0.009 ? '• عليه ${meter.totalUnpaidAmount.toStringAsFixed(2)} بس، والزيادة ${(confirmed! - meter.totalUnpaidAmount).toStringAsFixed(2)} تروح لمحفظته.\n' : ''}'
                        '• المبلغ بيبقى عندك (عُهدة) لين تسلّمه للإدارة.\n'
                        '• بعد الحفظ ما تقدر تعدّله، التصحيح من الإدارة بس.',
                        style: const TextStyle(fontSize: 13.5, height: 1.5),
                      ),
                    ),
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Text(error!, style: const TextStyle(color: DawadiyaColors.danger)),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: busy
                    ? null
                    : () => confirmed == null
                        ? Navigator.pop(ctx)
                        : setLocal(() => confirmed = null),
                child: Text(confirmed == null ? 'إلغاء' : 'رجوع'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: _cashGreen),
                onPressed: busy
                    ? null
                    : () async {
                        if (confirmed == null) {
                          if (amount == null || amount <= 0 || amount > 2000000) {
                            setLocal(() => error = 'اكتب المبلغ صح.');
                            return;
                          }
                          setLocal(() => confirmed = amount);
                          return;
                        }
                        final body = {
                          'meterId': meter.id,
                          'amount': confirmed,
                          if (noteCtrl.text.trim().isNotEmpty) 'note': noteCtrl.text.trim(),
                        };
                        // بدون نت: تنحفظ وتنرسل لما يرجع النت (رقم العملية يمنع التكرار)
                        if (_isOfflineSession || !sync.online) {
                          sync.send('collect_cash', body, meterId: meter.id);
                          if (ctx.mounted) Navigator.pop(ctx);
                          _showSnack('انحفظ استلام ${confirmed!.toStringAsFixed(2)} ر.ي، '
                              'وبينرسل للسيرفر أول ما يرجع النت.');
                          return;
                        }
                        setLocal(() => busy = true);
                        final r = await sync.sendNowResult('collect_cash', body);
                        if (!ctx.mounted) return;
                        if (r.error != null) {
                          setLocal(() {
                            busy = false;
                            error = r.error;
                          });
                          return;
                        }
                        Navigator.pop(ctx);
                        final held = (r.body['heldTotal'] as num?)?.toDouble() ?? 0;
                        final toWallet = (r.body['toWallet'] as num?)?.toDouble() ?? 0;
                        _showSnack('تم ✅ استلمت ${confirmed!.toStringAsFixed(2)} ر.ي'
                            '${toWallet > 0 ? ' (منها ${toWallet.toStringAsFixed(2)} زيادة راحت لمحفظة العميل)' : ''}. '
                            'اللي عندك الحين: ${held.toStringAsFixed(2)} ر.ي');
                        if (mounted) setState(() {});
                      },
                child: Text(confirmed == null ? 'التالي' : (busy ? 'جاري الحفظ...' : 'تأكيد الاستلام')),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _custodyRow(Map<String, dynamic> x, {Widget? trailing}) {
    final status = '${x['status']}';
    final color = status == 'held'
        ? DawadiyaColors.warning
        : status == 'handed'
            ? _cashGreen
            : DawadiyaColors.danger;
    final label = status == 'held'
        ? 'عند المحصّل'
        : status == 'handed'
            ? 'انسلّم للإدارة'
            : 'انلغى';
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: Icon(Icons.payments_outlined, color: color),
      title: Text('${x['clientName']} — عداد ${x['meterNumber']}',
          maxLines: 1, overflow: TextOverflow.ellipsis,
          style: TextStyle(fontWeight: FontWeight.bold, color: DawadiyaColors.text)),
      subtitle: Text(
        '${_custodyWhen(x['at'])} • $label'
        '${((x['toWallet'] as num?) ?? 0) > 0 ? '\n💰 منها ${((x['toWallet'] as num?) ?? 0).toStringAsFixed(2)} زيادة لمحفظة العميل' : ''}'
        '${'${x['note'] ?? ''}'.isEmpty ? '' : '\n${x['note']}'}',
        style: TextStyle(fontSize: 12, color: DawadiyaColors.muted),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('${((x['amount'] as num?) ?? 0).toStringAsFixed(2)} ر.ي',
              style: TextStyle(fontWeight: FontWeight.w900, color: color)),
          if (trailing != null) trailing,
        ],
      ),
    );
  }

  Widget _custodyMessage(IconData icon, String text) => Padding(
        padding: const EdgeInsets.all(30),
        child: Column(children: [
          Icon(icon, size: 48, color: Colors.white70),
          const SizedBox(height: 10),
          Text(text,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 15)),
        ]),
      );

  /// تقرير المحصّلين لشهر: كم قرأ، وكم ما قدر يقرأ (مسافر/مقفول)، وكم استلم وكم عنده.
  /// المحصّل يشوف نفسه، والمسؤول والمالك يشوفون الكل.
  Future<void> _openCollectorReport({required bool mine}) async {
    final sync = _sync;
    if (sync == null || !sync.loggedIn) {
      _showSnack('التقرير يحتاج اتصال بالسيرفر.', isError: true);
      return;
    }
    final now = DateTime.now();
    final months = [
      for (var k = 0; k < 6; k++)
        () {
          final d = DateTime(now.year, now.month - k, 1);
          return '${kArabicMonthNames[d.month - 1]} ${d.year}';
        }()
    ];
    var month = months.first;
    var loaded = '';
    List<Map<String, dynamic>>? rows;
    String? error;
    final total = _store.meters.where((m) => !m.isArchived).length;
    await _pushThemedPage(mine ? 'تقريري' : 'تقارير المحصّلين',
        mine ? 'قراءاتي وتحصيلي في الشهر' : 'القراءات والتحصيل لكل محصّل', (setLocal) {
      if (loaded != month) {
        loaded = month;
        rows = null;
        error = null;
        final want = month;
        Future.microtask(() async {
          final r = await sync.api.collectorReport(want);
          if (!mounted || want != loaded) return;
          setLocal(() {
            if (r.ok) {
              rows = [
                for (final x in (r.body['collectors'] as List? ?? const []))
                  Map<String, dynamic>.from(x as Map)
              ];
            } else {
              error = r.isNetworkError ? 'ما فيه اتصال بالنت.' : r.error;
            }
          });
        });
      }
      final read = _store.meters
          .where((m) => !m.isArchived && m.monthCurrentReadings.containsKey(month))
          .length;
      final skipped = _store.meters
          .where((m) =>
              !m.isArchived &&
              !m.monthCurrentReadings.containsKey(month) &&
              m.monthSkips.containsKey(month))
          .length;
      Widget stat(String label, String value, Color color, IconData icon) => Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
              decoration: BoxDecoration(
                color: DawadiyaColors.tint(Colors.white),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(children: [
                Icon(icon, color: color, size: 22),
                const SizedBox(height: 4),
                Text(value,
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17, color: color)),
                Text(label,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: DawadiyaColors.muted)),
              ]),
            ),
          );
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 40),
        children: [
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final mo in months)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 6),
                    child: ChoiceChip(
                      label: Text(mo),
                      selected: mo == month,
                      onSelected: (_) => setLocal(() => month = mo),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (!mine)
            Row(children: [
              stat('انقرأ', '$read / $total', _cashGreen, Icons.check_circle_outline),
              const SizedBox(width: 6),
              stat('مسافر / مقفول', '$skipped', const Color(0xFF6D4C41),
                  Icons.door_front_door_outlined),
              const SizedBox(width: 6),
              stat('باقي', '${total - read - skipped}', DawadiyaColors.warning,
                  Icons.hourglass_bottom),
            ]),
          const SizedBox(height: 10),
          if (error != null)
            _custodyMessage(Icons.wifi_off, error!)
          else if (rows == null)
            const Padding(
              padding: EdgeInsets.all(30),
              child: Center(child: CircularProgressIndicator(color: Colors.white)),
            )
          else if (rows!.isEmpty)
            _custodyMessage(Icons.inbox_outlined, 'ما فيه قراءات ولا تحصيل في $month.')
          else
            for (final x in rows!)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: DawadiyaColors.tint(Colors.white),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      const Icon(Icons.badge_outlined, color: kDawadiyaBlue),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text('${x['name']}',
                            style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 16,
                                color: DawadiyaColors.text)),
                      ),
                    ]),
                    const SizedBox(height: 10),
                    Row(children: [
                      stat('قراءات', '${x['readings']}', kDawadiyaBlue, Icons.speed),
                      const SizedBox(width: 6),
                      stat('ما انقرأ', '${x['skipped']}', const Color(0xFF6D4C41),
                          Icons.door_front_door_outlined),
                      const SizedBox(width: 6),
                      stat('استلم (${x['cashOps']})',
                          ((x['cash'] as num?) ?? 0).toStringAsFixed(0), _cashGreen,
                          Icons.payments_outlined),
                      const SizedBox(width: 6),
                      stat('عنده للحين', ((x['held'] as num?) ?? 0).toStringAsFixed(0),
                          DawadiyaColors.warning, Icons.account_balance_wallet_outlined),
                    ]),
                  ],
                ),
              ),
        ],
      );
    });
  }

  /// المحصّل: سجل تحصيله هو (نفس الصفحة بدون أزرار الإدارة)
  Future<void> _openMyCustodyPage() => _openCollectionsLog(mine: true);

  /// المالك والمسؤول: سجل التحصيل لكل المحصّلين
  Future<void> _openCustodyAdminPage() => _openCollectionsLog(mine: false);

  // آخر فلاتر اختارها (تبقى لين يقفل التطبيق)
  static int? _colYear;
  static int? _colMonth; // null = كل الشهور
  static String? _colCollector; // اسم المستخدم، null = الكل
  static String _colStatus = 'all';

  /// سجل التحصيل: فلترة بالمحصّل والسنة والشهر والحالة والبحث،
  /// وملخص لكل محصّل (العمليات، الإجمالي، انسلّم، باقي عنده)
  Future<void> _openCollectionsLog({required bool mine}) async {
    final sync = _sync;
    if (sync == null || !sync.loggedIn) {
      _showSnack('سجل التحصيل يحتاج اتصال بالسيرفر.', isError: true);
      return;
    }
    final now = DateTime.now();
    _colYear ??= now.year;
    if (mine) _colCollector = null;
    List<Map<String, dynamic>>? items;
    String? error;
    var loadedKey = '';
    var busy = false;
    var search = '';
    final searchCtrl = TextEditingController();
    await _pushThemedPage(mine ? 'سجل تحصيلي' : 'سجل التحصيل',
        mine ? 'اللي استلمته من العملاء' : 'اللي استلمه المحصّلين من العملاء', (setLocal) {
      final year = _colYear!;
      final month = _colMonth;
      final from = DateTime(year, month ?? 1, 1);
      final to = month == null ? DateTime(year + 1, 1, 1) : DateTime(year, month + 1, 1);
      final key = '$mine|$year|$month|${_colCollector ?? ''}';

      Future<void> load() async {
        final want = key;
        final r = await sync.api.custody(
            mine: mine, collector: mine ? '' : (_colCollector ?? ''), from: from, to: to);
        if (!mounted || want != loadedKey) return;
        setLocal(() {
          if (r.ok) {
            items = [
              for (final x in (r.body['items'] as List? ?? const []))
                Map<String, dynamic>.from(x as Map)
            ];
            error = null;
          } else {
            error = r.isNetworkError ? 'ما فيه اتصال بالنت. شغّل النت وارجع.' : r.error;
          }
        });
      }

      if (loadedKey != key) {
        loadedKey = key;
        items = null;
        error = null;
        Future.microtask(load);
      }

      Future<void> handOver(String collector, String role, String name, double total, int n) async {
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('استلام المبالغ من المحصّل'),
            content: Text(
                'استلمت من $name مبلغ ${total.toStringAsFixed(2)} ر.ي ($n عملية) كامل؟\n\n'
                'بعد التأكيد تنقفل هذي المبالغ وتنحسب مستلمة للإدارة.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: _cashGreen),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('نعم، استلمتها'),
              ),
            ],
          ),
        );
        if (ok != true) return;
        setLocal(() => busy = true);
        final err = await sync.sendNow(
            'hand_over_cash', {'collector': collector, 'collectorRole': role});
        setLocal(() => busy = false);
        _showSnack(err ?? 'تم ✅ استلمت ${total.toStringAsFixed(2)} ر.ي من $name.', isError: err != null);
        await load();
      }

      Future<void> cancel(Map<String, dynamic> x) async {
        final reasonCtrl = TextEditingController();
        final reason = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('إلغاء مبلغ غلط'),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('${x['clientName']} — ${((x['amount'] as num?) ?? 0).toStringAsFixed(2)} ر.ي\n'
                  'الإلغاء يرجّع المبلغ دين على العميل، ويوصله إشعار بالتصحيح.'),
              const SizedBox(height: 10),
              TextField(
                controller: reasonCtrl,
                maxLength: 200,
                decoration: const InputDecoration(
                    labelText: 'سبب الإلغاء', border: OutlineInputBorder()),
              ),
            ]),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('رجوع')),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: DawadiyaColors.danger),
                onPressed: () {
                  if (reasonCtrl.text.trim().isEmpty) return;
                  Navigator.pop(ctx, reasonCtrl.text.trim());
                },
                child: const Text('إلغاء المبلغ'),
              ),
            ],
          ),
        );
        if (reason == null) return;
        setLocal(() => busy = true);
        final err = await sync.sendNow('cancel_cash', {'custodyId': x['id'], 'reason': reason});
        setLocal(() => busy = false);
        _showSnack(err ?? 'انلغى المبلغ ✅', isError: err != null);
        await load();
      }

      // ---------------- الفلاتر
      final years = [for (var y = now.year; y >= 2026; y--) y];
      if (!years.contains(year)) years.add(year);
      final collectors = <String, String>{
        for (final st in _store.staffAccounts) st.username: st.name,
        for (final x in items ?? const <Map<String, dynamic>>[])
          '${x['collector']}': '${x['collectorName']}',
      };
      Widget pill(IconData icon, String label, VoidCallback onTap) => Expanded(
            child: _filterPill(icon: icon, label: label, onTap: onTap),
          );
      final filters = Column(children: [
        Row(children: [
          pill(Icons.calendar_today, '$year', () async {
            final v = await _pickFromList('السنة', [for (final y in years) '$y'], '$year');
            if (v != null) setLocal(() => _colYear = int.parse(v));
          }),
          const SizedBox(width: 8),
          pill(Icons.date_range, month == null ? 'كل الشهور' : kArabicMonthNames[month - 1], () async {
            final v = await _pickFromList('الشهر', ['كل الشهور', ...kArabicMonthNames],
                month == null ? 'كل الشهور' : kArabicMonthNames[month - 1]);
            if (v != null) {
              setLocal(() => _colMonth = v == 'كل الشهور' ? null : kArabicMonthNames.indexOf(v) + 1);
            }
          }),
        ]),
        if (!mine) ...[
          const SizedBox(height: 8),
          Row(children: [
            pill(Icons.badge_outlined,
                _colCollector == null ? 'كل المحصّلين' : (collectors[_colCollector] ?? _colCollector!),
                () async {
              final names = {for (final e in collectors.entries) e.value: e.key};
              final v = await _pickFromList('المحصّل', ['كل المحصّلين', ...names.keys],
                  _colCollector == null ? 'كل المحصّلين' : (collectors[_colCollector] ?? ''));
              if (v != null) setLocal(() => _colCollector = v == 'كل المحصّلين' ? null : names[v]);
            }),
          ]),
        ],
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final st in const [
              ('all', 'الكل'),
              ('held', 'عند المحصّل'),
              ('handed', 'انسلّم'),
              ('cancelled', 'انلغى'),
            ])
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: ChoiceChip(
                  label: Text(st.$2),
                  selected: _colStatus == st.$1,
                  onSelected: (_) => setLocal(() => _colStatus = st.$1),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: searchCtrl,
          onChanged: (v) => setLocal(() => search = v.trim()),
          decoration: InputDecoration(
            hintText: 'بحث باسم العميل أو رقم العداد',
            prefixIcon: const Icon(Icons.search),
            isDense: true,
            filled: true,
            fillColor: DawadiyaColors.tint(Colors.white),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(30)),
          ),
        ),
      ]);

      if (error != null) {
        return ListView(padding: const EdgeInsets.all(14), children: [
          filters,
          _custodyMessage(Icons.wifi_off, error!),
        ]);
      }
      if (items == null) {
        return ListView(padding: const EdgeInsets.all(14), children: [
          filters,
          const Padding(
            padding: EdgeInsets.all(40),
            child: Center(child: CircularProgressIndicator()),
          ),
        ]);
      }

      // ---------------- الملخص لكل محصّل (من الفترة كاملة، قبل فلتر الحالة والبحث)
      final sums = <String, ({String name, String role, String user, int n, double total, double handed, double held, int heldN})>{};
      for (final x in items!) {
        if (x['status'] == 'cancelled') continue;
        final k = '${x['collectorRole']}|${x['collector']}';
        final a = ((x['amount'] as num?) ?? 0).toDouble();
        final o = sums[k] ??
            (name: '${x['collectorName']}', role: '${x['collectorRole']}', user: '${x['collector']}',
             n: 0, total: 0.0, handed: 0.0, held: 0.0, heldN: 0);
        sums[k] = (
          name: o.name, role: o.role, user: o.user,
          n: o.n + 1,
          total: o.total + a,
          handed: o.handed + (x['status'] == 'handed' ? a : 0),
          held: o.held + (x['status'] == 'held' ? a : 0),
          heldN: o.heldN + (x['status'] == 'held' ? 1 : 0),
        );
      }
      final rows = sums.values.toList()..sort((a, b) => b.total.compareTo(a.total));
      String m(double v) => v.toStringAsFixed(2);
      final tot = rows.fold<double>(0, (s, r) => s + r.total);
      final totH = rows.fold<double>(0, (s, r) => s + r.handed);
      final totHeld = rows.fold<double>(0, (s, r) => s + r.held);
      final totN = rows.fold<int>(0, (s, r) => s + r.n);
      TableRow trow(List<String> c, {bool bold = false, VoidCallback? onTap}) => TableRow(children: [
            for (final t in c)
              InkWell(
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 3),
                  child: Text(t,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: bold ? FontWeight.w900 : FontWeight.w600,
                          color: DawadiyaColors.text)),
                ),
              ),
          ]);
      final summary = GlassCard(
        padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('الملخص — ${month == null ? '$year' : '${kArabicMonthNames[month - 1]} $year'}',
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: DawadiyaColors.text)),
          const SizedBox(height: 6),
          Table(
            border: TableBorder.symmetric(
                inside: BorderSide(color: DawadiyaColors.muted.withOpacity(0.25))),
            columnWidths: const {0: FlexColumnWidth(1.5)},
            children: [
              trow(['المحصّل', 'العمليات', 'الإجمالي', 'انسلّم', 'باقي عنده'], bold: true),
              for (final r in rows)
                trow([r.name, '${r.n}', m(r.total), m(r.handed), m(r.held)],
                    onTap: mine ? null : () => setLocal(() => _colCollector = r.user)),
              if (rows.length > 1)
                trow(['المجموع', '$totN', m(tot), m(totH), m(totHeld)], bold: true),
            ],
          ),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.all(10),
              child: Text('ما فيه تحصيل في هذي الفترة',
                  textAlign: TextAlign.center, style: TextStyle(color: DawadiyaColors.muted)),
            ),
          if (!mine && rows.length > 1 && _colCollector == null)
            Text('اضغط على اسم المحصّل عشان تشوف عملياته بس',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11.5, color: DawadiyaColors.muted)),
        ]),
      );

      // ---------------- القائمة (بعد فلتر الحالة والبحث)
      final q = search.toLowerCase();
      final list = items!.where((x) {
        if (_colStatus != 'all' && x['status'] != _colStatus) return false;
        if (q.isEmpty) return true;
        return '${x['clientName']}'.toLowerCase().contains(q) || '${x['meterNumber']}'.contains(q);
      }).toList();
      final pick = rows.where((r) => r.user == _colCollector).toList();
      final selected = _colCollector == null || pick.isEmpty ? null : pick.first;

      return RefreshIndicator(
        onRefresh: load,
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            filters,
            const SizedBox(height: 10),
            if (busy) const LinearProgressIndicator(),
            summary,
            if (!mine && selected != null && selected.held > 0) ...[
              FilledButton.icon(
                style: FilledButton.styleFrom(
                    backgroundColor: _cashGreen, padding: const EdgeInsets.all(14)),
                onPressed: busy
                    ? null
                    : () => handOver(selected.user, selected.role, selected.name, selected.held,
                        selected.heldN),
                icon: const Icon(Icons.how_to_reg),
                label: Text('استلمت ${m(selected.held)} ر.ي كامل من ${selected.name}'),
              ),
              const SizedBox(height: 10),
            ],
            Text('العمليات (${list.length})',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            if (list.isEmpty)
              _custodyMessage(Icons.inbox_outlined, 'ما فيه عمليات بهذي الفلاتر')
            else
              GlassCard(
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
                child: Column(children: [
                  for (final x in list)
                    _custodyRow(
                      mine ? x : {...x, 'clientName': '${x['clientName']} • ${x['collectorName']}'},
                      trailing: !mine && x['status'] == 'held'
                          ? IconButton(
                              tooltip: 'إلغاء مبلغ غلط',
                              icon: const Icon(Icons.undo, size: 20, color: DawadiyaColors.danger),
                              onPressed: busy ? null : () => cancel(x),
                            )
                          : null,
                    ),
                ]),
              ),
          ],
        ),
      );
    });
  }
}
