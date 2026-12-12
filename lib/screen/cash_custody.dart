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
                        _showSnack('تم ✅ استلمت ${confirmed!.toStringAsFixed(2)} ر.ي. '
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

  /// المحصّل: المبالغ اللي عنده ولسا ما سلّمها
  Future<void> _openMyCustodyPage() async {
    final sync = _sync;
    if (sync == null || !sync.loggedIn) return;
    List<Map<String, dynamic>>? items;
    String? error;
    var started = false;
    await _pushThemedPage('المبالغ اللي معي', 'استلمتها من العملاء ولسا ما سلّمتها', (setLocal) {
      Future<void> load() async {
        final r = await sync.api.custody(mine: true);
        if (!mounted) return;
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

      if (!started) {
        started = true;
        Future.microtask(load);
      }
      if (error != null) return _custodyMessage(Icons.wifi_off, error!);
      if (items == null) return const Center(child: CircularProgressIndicator());
      final held = items!.where((x) => x['status'] == 'held').toList();
      final rest = items!.where((x) => x['status'] != 'held').toList();
      final total = held.fold<double>(0, (s, x) => s + ((x['amount'] as num?) ?? 0).toDouble());
      return RefreshIndicator(
        onRefresh: load,
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            GlassCard(
              child: Column(children: [
                Text('المجموع اللي معك', style: TextStyle(color: DawadiyaColors.muted)),
                const SizedBox(height: 4),
                Text('${total.toStringAsFixed(2)} ر.ي',
                    style: const TextStyle(
                        fontSize: 26, fontWeight: FontWeight.w900, color: _cashGreen)),
                Text('${held.length} عملية • سلّمها للإدارة، وهم يأكّدون الاستلام من عندهم',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted)),
              ]),
            ),
            const SizedBox(height: 10),
            if (held.isNotEmpty)
              GlassCard(
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
                child: Column(children: [for (final x in held) _custodyRow(x)]),
              ),
            if (rest.isNotEmpty) ...[
              const SizedBox(height: 14),
              const Text('آخر 30 يوم', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              GlassCard(
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
                child: Column(children: [for (final x in rest) _custodyRow(x)]),
              ),
            ],
            if (items!.isEmpty) _custodyMessage(Icons.check_circle_outline, 'ما معك أي مبالغ ✅'),
          ],
        ),
      );
    });
  }

  /// المالك والمسؤول: مبالغ كل محصّل، واستلامها منه، وإلغاء الغلط
  Future<void> _openCustodyAdminPage() async {
    final sync = _sync;
    if (sync == null || !sync.loggedIn) {
      _showSnack('هذي الصفحة تحتاج اتصال بالسيرفر.', isError: true);
      return;
    }
    List<Map<String, dynamic>>? items;
    String? error;
    var started = false;
    var busy = false;
    await _pushThemedPage('مبالغ عند المحصّلين', 'استلمها المحصّلين من العملاء', (setLocal) {
      Future<void> load() async {
        final r = await sync.api.custody();
        if (!mounted) return;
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
        if (err != null) {
          _showSnack(err, isError: true);
        } else {
          _showSnack('تم ✅ استلمت ${total.toStringAsFixed(2)} ر.ي من $name.');
        }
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

      if (!started) {
        started = true;
        Future.microtask(load);
      }
      if (error != null) return _custodyMessage(Icons.wifi_off, error!);
      if (items == null) return const Center(child: CircularProgressIndicator());

      // نجمع المبالغ المعلّقة لكل محصّل
      final groups = <String, List<Map<String, dynamic>>>{};
      for (final x in items!.where((x) => x['status'] == 'held')) {
        groups.putIfAbsent('${x['collectorRole']}|${x['collector']}', () => []).add(x);
      }
      final done = items!.where((x) => x['status'] != 'held').toList();
      final now = DateTime.now().toUtc();
      return RefreshIndicator(
        onRefresh: load,
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            if (busy) const LinearProgressIndicator(),
            if (groups.isEmpty)
              _custodyMessage(Icons.check_circle_outline, 'ما فيه مبالغ عند أي محصّل ✅'),
            for (final g in groups.entries) ...[
              () {
                final list = g.value;
                final first = list.first;
                final total = list.fold<double>(0, (s, x) => s + ((x['amount'] as num?) ?? 0).toDouble());
                final oldest = list
                    .map((x) => DateTime.tryParse('${x['at']}') ?? now)
                    .reduce((a, b) => a.isBefore(b) ? a : b);
                final days = now.difference(oldest.toUtc()).inDays;
                final name = '${first['collectorName']}';
                return GlassCard(
                  padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(children: [
                        const Icon(Icons.badge_outlined, color: DawadiyaColors.blue),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(name,
                              style: TextStyle(
                                  fontWeight: FontWeight.w900, fontSize: 16, color: DawadiyaColors.text)),
                        ),
                        Text('${total.toStringAsFixed(2)} ر.ي',
                            style: const TextStyle(
                                fontWeight: FontWeight.w900, fontSize: 17, color: _cashGreen)),
                      ]),
                      Text(
                        '${list.length} عملية • أقدمها من ${days == 0 ? 'اليوم' : '$days يوم'}'
                        '${days >= 3 ? ' ⚠️ تأخر التسليم' : ''}',
                        style: TextStyle(
                            fontSize: 12.5,
                            color: days >= 3 ? DawadiyaColors.danger : DawadiyaColors.muted),
                      ),
                      const Divider(),
                      for (final x in list)
                        _custodyRow(x,
                            trailing: IconButton(
                              tooltip: 'إلغاء مبلغ غلط',
                              icon: const Icon(Icons.undo, size: 20, color: DawadiyaColors.danger),
                              onPressed: busy ? null : () => cancel(x),
                            )),
                      const SizedBox(height: 6),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: _cashGreen),
                        onPressed: busy
                            ? null
                            : () => handOver('${first['collector']}', '${first['collectorRole']}',
                                name, total, list.length),
                        icon: const Icon(Icons.how_to_reg),
                        label: const Text('استلمت المبلغ كامل منه'),
                      ),
                    ],
                  ),
                );
              }(),
              const SizedBox(height: 10),
            ],
            if (done.isNotEmpty) ...[
              const SizedBox(height: 6),
              const Text('آخر 30 يوم (مستلمة أو ملغاة)',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              GlassCard(
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
                child: Column(children: [
                  for (final x in done)
                    _custodyRow({
                      ...x,
                      'clientName': '${x['clientName']} (${x['collectorName']})',
                    })
                ]),
              ),
            ],
          ],
        ),
      );
    });
  }
}
