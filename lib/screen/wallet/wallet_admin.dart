// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

/// المحفظة (جهة الإدارة): طلبات الشحن والإيداع ومراجعتها
extension _WalletAdminPart on _DawadiyaControllerScreenState {
  Future<void> _confirmDepositSubmission(DepositReceiptSubmission sub) async {
    if (_needsNet('تأكيد الشحن')) return;
    if (sub.status != 'قيد المراجعة') {
      _showSnack('تمت معالجة هذا الطلب مسبقاً (${sub.status}).', isError: true);
      return;
    }
    MeterRecord? targetMeter;
    for (final m in _store.meters) {
      if (m.id == sub.clientId || m.meterNumber == sub.meterNumber) {
        targetMeter = m;
        break;
      }
    }
    if (targetMeter != null) {
      targetMeter.creditWallet(sub.amount,
          channel: sub.channel, receipt: sub.receiptLabel);
    }
    _sync?.send('confirm_deposit', {'depositId': sub.id},
        meterId: targetMeter?.id);
    sub.status = 'مؤكد';
    _addLog(
      category: 'wallet_recharge',
      monthKey: _currentMonthLabel,
      title: 'تأكيد طلب شحن محفظة — المسؤول',
      details:
          'أكد المسؤول طلب شحن محفظة العميل ${sub.clientName} (عداد ${sub.meterNumber}) بمبلغ ${sub.amount.toStringAsFixed(2)} ر.ي عبر ${sub.channel} (${sub.receiptLabel}).',
      actor: 'المسؤول',
    );
    await _saveStore();
    _showSnack('تم تأكيد الطلب وإضافة المبلغ إلى محفظة العميل.');
  }

  Future<void> _rejectDepositSubmission(DepositReceiptSubmission sub) async {
    if (_needsNet('رفض الشحن')) return;
    if (sub.status != 'قيد المراجعة') {
      _showSnack('تمت معالجة هذا الطلب مسبقاً (${sub.status}).', isError: true);
      return;
    }
    final reasonCtrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('سبب رفض طلب الشحن'),
        content: TextField(
          controller: reasonCtrl,
          maxLines: 2,
          decoration: const InputDecoration(
            hintText: 'مثال: رقم العملية غير موجود في كشف الحساب',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () {
              if (reasonCtrl.text.trim().length < 3) return;
              Navigator.pop(ctx, reasonCtrl.text.trim());
            },
            child: const Text('رفض الطلب'),
          ),
        ],
      ),
    );
    if (reason == null) return;
    sub.status = 'مرفوض';
    sub.reviewNote = reason;
    _sync?.send('reject_deposit', {'depositId': sub.id, 'note': reason});
    for (final m in _store.meters) {
      if (m.id == sub.clientId || m.meterNumber == sub.meterNumber) {
        m.addNotification(
          'تم رفض طلب الشحن ❌',
          'طلب شحن ${sub.amount.toStringAsFixed(2)} ر.ي عبر ${sub.channel} '
              '(رقم العملية: ${sub.receiptLabel}) لم يُقبل. السبب: $reason',
        );
        break;
      }
    }
    _addLog(
      category: 'wallet_recharge',
      monthKey: _currentMonthLabel,
      title: 'رفض طلب شحن محفظة — المسؤول',
      details:
          'رفض المسؤول طلب شحن محفظة العميل ${sub.clientName} (عداد ${sub.meterNumber}) بمبلغ ${sub.amount.toStringAsFixed(2)} ر.ي عبر ${sub.channel} (${sub.receiptLabel}).',
      actor: 'المسؤول',
    );
    await _saveStore();
    _showSnack('تم رفض طلب شحن المحفظة.');
  }

  /// لون وحرف لكل وسيلة دفع (أيقونات بسيطة من عندنا، بدون شعارات البنوك)
  static ({Color color, IconData icon}) _channelStyle(String channel) {
    final c = channel.trim();
    if (c.contains('كريمي')) return (color: const Color(0xFF2E7D32), icon: Icons.account_balance);
    if (c.contains('جيب')) return (color: const Color(0xFFEF6C00), icon: Icons.phone_android);
    if (c.contains('كاش') || c.contains('موبايل')) {
      return (color: const Color(0xFF6A1B9A), icon: Icons.smartphone);
    }
    if (c.contains('بنك') || c.contains('مصرف')) {
      return (color: const Color(0xFF1565C0), icon: Icons.account_balance);
    }
    if (c.contains('نقد') || c.contains('كاش')) return (color: const Color(0xFF00897B), icon: Icons.payments);
    const palette = [Color(0xFF1565C0), Color(0xFF00838F), Color(0xFF5D4037), Color(0xFFAD1457)];
    return (color: palette[c.hashCode.abs() % palette.length], icon: Icons.account_balance_wallet);
  }

  static ({String label, Color color, IconData icon}) _depositStatusStyle(String status) =>
      switch (status) {
        'مؤكد' => (label: 'معتمد', color: DawadiyaColors.success, icon: Icons.check_circle),
        'مرفوض' => (label: 'مرفوض', color: DawadiyaColors.danger, icon: Icons.cancel),
        _ => (label: 'بانتظار المراجعة', color: DawadiyaColors.warning, icon: Icons.hourglass_top),
      };

  /// تصنيف وسيلة الدفع لأزرار الفلترة: الكريمي / جيب / بنك آخر
  static String _channelGroup(String channel) {
    final c = channel.trim();
    if (c.contains('كريمي')) return 'الكريمي';
    if (c.contains('جيب')) return 'جيب';
    return 'بنك آخر';
  }

  Widget _walletStatusPill(DepositReceiptSubmission d) {
    final st = _depositStatusStyle(d.status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: st.color.withOpacity(0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(st.icon, size: 15, color: st.color),
        const SizedBox(width: 4),
        Text(st.label,
            style: TextStyle(color: st.color, fontWeight: FontWeight.w800, fontSize: 12.5)),
      ]),
    );
  }

  Widget _walletChannelIcon(String channel, {double size = 48}) {
    final ch = _channelStyle(channel);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: ch.color.withOpacity(0.14),
        borderRadius: BorderRadius.circular(size * 0.3),
        border: Border.all(color: ch.color.withOpacity(0.5)),
      ),
      child: Icon(ch.icon, color: ch.color, size: size * 0.54),
    );
  }

  Widget _walletSupportLine() {
    final phone = _store.supportConfig.supportPhone.trim();
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.headset_mic, size: 17, color: Colors.white70),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              phone.isEmpty
                  ? 'تحتاج مساعدة؟ تواصل مع الدعم الفني'
                  : 'تحتاج مساعدة؟ الدعم الفني: $phone',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }

  /// صفحة «طلبات شحن المحافظ» للمسؤول والمالك
  void _openAdminWalletRequestsModal() {
    var status = 'قيد المراجعة';
    var group = 'الكل';
    var query = '';
    final searchCtrl = TextEditingController();
    _pushThemedPage('طلبات شحن المحافظ', 'راجع الإيصالات واعتمدها أو ارفضها', (setLocal) {
      final all = _store.depositSubmissions;
      final byGroup = [
        for (final d in all)
          if (group == 'الكل' || _channelGroup(d.channel) == group) d
      ];
      int count(String s) => byGroup.where((d) => d.status == s).length;
      final q = query.trim();
      final list = [
        for (final d in byGroup.reversed)
          if (d.status == status &&
              (q.isEmpty ||
                  d.clientName.contains(q) ||
                  d.meterNumber.contains(q) ||
                  d.receiptLabel.contains(q)))
            d
      ];
      final shownTotal = list.fold<double>(0, (a, d) => a + d.amount);

      Widget groupChip(String g) {
        final sel = group == g;
        final IconData icon = switch (g) {
          'الكريمي' => Icons.account_balance,
          'جيب' => Icons.phone_android,
          'بنك آخر' => Icons.account_balance_outlined,
          _ => Icons.apps,
        };
        return Padding(
          padding: const EdgeInsetsDirectional.only(end: 8),
          child: GestureDetector(
            onTap: () => setLocal(() => group = g),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(
                color: sel ? Colors.white : Colors.white.withOpacity(0.10),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: sel ? Colors.white : Colors.white24),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 17, color: sel ? DawadiyaColors.blue : Colors.white),
                const SizedBox(width: 6),
                Text(g,
                    style: TextStyle(
                        color: sel ? DawadiyaColors.blue : Colors.white,
                        fontWeight: FontWeight.w800)),
              ]),
            ),
          ),
        );
      }

      Widget statusBox(String s, String label) {
        final sel = status == s;
        final st = _depositStatusStyle(s);
        return Expanded(
          child: GestureDetector(
            onTap: () => setLocal(() => status = s),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
              decoration: BoxDecoration(
                color: sel ? st.color : Colors.white.withOpacity(0.10),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: sel ? st.color : Colors.white24, width: sel ? 2 : 1),
              ),
              child: Column(children: [
                Icon(st.icon, color: Colors.white, size: 20),
                const SizedBox(height: 4),
                Text('${count(s)}',
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w900, fontSize: 20)),
                Text(label,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 12)),
              ]),
            ),
          ),
        );
      }

      Widget card(DepositReceiptSubmission d) {
        final st = _depositStatusStyle(d.status);
        return GlassCard(
          accent: st.color,
          onTap: () async {
            await _openWalletRequestDetails(d);
            setLocal(() {});
          },
          child: Row(
            children: [
              _walletChannelIcon(d.channel),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Expanded(
                        child: Text(d.channel,
                            style: TextStyle(
                                color: _channelStyle(d.channel).color,
                                fontWeight: FontWeight.w800,
                                fontSize: 13)),
                      ),
                      _walletStatusPill(d),
                    ]),
                    const SizedBox(height: 2),
                    Text('${d.amount.toStringAsFixed(2)} ر.ي',
                        style: TextStyle(
                            fontSize: 21, fontWeight: FontWeight.w900, color: DawadiyaColors.text)),
                    Text('${d.clientName} • عداد ${d.meterNumber}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontWeight: FontWeight.w700, color: DawadiyaColors.text)),
                    if (d.receiptLabel.trim().isNotEmpty)
                      Text('رقم الإيصال: ${d.receiptLabel}',
                          style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted)),
                    if (d.forMonth.isNotEmpty)
                      Text('لسداد فاتورة ${d.forMonth} (تتسدد مع الاعتماد)',
                          style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.bold,
                              color: DawadiyaColors.success)),
                    Row(children: [
                      Icon(Icons.schedule, size: 13, color: DawadiyaColors.muted),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(d.timestamp,
                            style: TextStyle(fontSize: 12, color: DawadiyaColors.muted)),
                      ),
                    ]),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.chevron_left, color: DawadiyaColors.muted),
            ],
          ),
        );
      }

      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final g in const ['الكل', 'الكريمي', 'جيب', 'بنك آخر']) groupChip(g),
            ]),
          ),
          const SizedBox(height: 12),
          Row(children: [
            statusBox('قيد المراجعة', 'بانتظار المراجعة'),
            const SizedBox(width: 8),
            statusBox('مؤكد', 'المعتمدة'),
            const SizedBox(width: 8),
            statusBox('مرفوض', 'المرفوضة'),
          ]),
          if (shownTotal > 0) ...[
            const SizedBox(height: 8),
            Text('المجموع المعروض: ${shownTotal.toStringAsFixed(2)} ر.ي',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          ],
          const SizedBox(height: 10),
          TextField(
            controller: searchCtrl,
            onChanged: (v) => setLocal(() => query = v),
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              hintText: 'بحث بالاسم أو رقم العداد أو رقم الإيصال',
              hintStyle: const TextStyle(color: Colors.white60),
              prefixIcon: const Icon(Icons.search, color: Colors.white70),
              filled: true,
              fillColor: Colors.white.withOpacity(0.10),
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            ),
          ),
          const SizedBox(height: 10),
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                status == 'قيد المراجعة' ? 'ما فيه طلبات تنتظر المراجعة 🎉' : 'ما فيه طلبات هنا',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 15),
              ),
            ),
          for (final d in list) card(d),
          _walletSupportLine(),
        ],
      );
    });
  }

  /// تفاصيل طلب شحن: صورة الإيصال كبيرة + اعتماد / رفض
  Future<void> _openWalletRequestDetails(DepositReceiptSubmission d) {
    return _pushThemedPage('تفاصيل طلب الشحن', d.clientName, (setLocal) {
      final pending = d.status == 'قيد المراجعة';
      final img = d.receiptImagePath.trim();
      final hasImg = img.isNotEmpty && File(img).existsSync();

      Widget row(IconData icon, String label, String value) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(children: [
              Icon(icon, size: 18, color: DawadiyaColors.muted),
              const SizedBox(width: 8),
              Text('$label: ', style: TextStyle(color: DawadiyaColors.muted, fontSize: 13.5)),
              Expanded(
                child: Text(value,
                    style: TextStyle(
                        color: DawadiyaColors.text, fontWeight: FontWeight.w700, fontSize: 13.5)),
              ),
            ]),
          );

      Future<void> act(Future<void> Function(DepositReceiptSubmission) f) async {
        await f(d);
        if (!mounted) return;
        setLocal(() {});
        if (d.status != 'قيد المراجعة') Navigator.of(context).maybePop();
      }

      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          GlassCard(
            accent: _depositStatusStyle(d.status).color,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  _walletChannelIcon(d.channel, size: 54),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(d.channel,
                          style: TextStyle(
                              color: _channelStyle(d.channel).color,
                              fontWeight: FontWeight.w800)),
                      Text('${d.amount.toStringAsFixed(2)} ر.ي',
                          style: TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w900,
                              color: DawadiyaColors.text)),
                    ]),
                  ),
                  _walletStatusPill(d),
                ]),
                const Divider(height: 22),
                row(Icons.person, 'العميل', d.clientName),
                row(Icons.speed, 'العداد', d.meterNumber),
                if (d.phone.trim().isNotEmpty) row(Icons.phone, 'الجوال', d.phone),
                if (d.receiptLabel.trim().isNotEmpty)
                  row(Icons.confirmation_number, 'رقم الإيصال', d.receiptLabel),
                if (d.forMonth.isNotEmpty)
                  row(Icons.receipt_long, 'لسداد فاتورة', d.forMonth),
                row(Icons.schedule, 'التاريخ', d.timestamp),
                if (d.status == 'مرفوض' && d.reviewNote.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('سبب الرفض: ${d.reviewNote}',
                        style: const TextStyle(fontSize: 13, color: DawadiyaColors.danger)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Text('صورة الإيصال',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
          const SizedBox(height: 8),
          GestureDetector(
            onTap: hasImg ? () => _openFullImagePreview('إيصال ${d.receiptLabel}', img) : null,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Container(
                height: 320,
                color: Colors.white.withOpacity(0.10),
                child: hasImg
                    ? Image.file(File(img), fit: BoxFit.contain)
                    : const Center(
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.receipt_long, color: Colors.white60, size: 48),
                          SizedBox(height: 6),
                          Text('ما فيه صورة إيصال على هذا الجوال',
                              style: TextStyle(color: Colors.white70)),
                        ]),
                      ),
              ),
            ),
          ),
          if (hasImg)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('اضغط على الصورة لتكبيرها',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white60, fontSize: 12)),
            ),
          if (pending) ...[
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: DawadiyaColors.success,
                      minimumSize: const Size.fromHeight(50)),
                  onPressed: () => act(_confirmDepositSubmission),
                  icon: const Icon(Icons.check_circle_outline),
                  label: const Text('اعتماد'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: DawadiyaColors.danger,
                      minimumSize: const Size.fromHeight(50)),
                  onPressed: () => act(_rejectDepositSubmission),
                  icon: const Icon(Icons.cancel_outlined),
                  label: const Text('رفض'),
                ),
              ),
            ]),
          ],
          _walletSupportLine(),
        ],
      );
    });
  }

  Widget _buildAdminDepositApprovalsCard() {
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'قائمة صور الإيداعات وشحن المحافظ (للمسؤول فقط)',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: DawadiyaColors.text,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: _openAdminWalletRequestsModal,
                  icon: const Icon(Icons.open_in_new, size: 17),
                  label: const Text('نافذة مستقلة'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_store.depositSubmissions.isEmpty)
              Text(
                'لا توجد إيداعات أو طلبات شحن واردة حالياً.',
                style: TextStyle(fontSize: 13, color: DawadiyaColors.muted),
              )
            else
              ..._store.depositSubmissions.map((sub) {
                final isPending = sub.status == 'قيد المراجعة';
                return Card(
                  color: DawadiyaColors.tint(const Color(0xFFF7FAFD)),
                  margin: const EdgeInsets.only(bottom: 8),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'العميل: ${sub.clientName} — عداد رقم ${sub.meterNumber}',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'الوسيلة: ${sub.channel} | المبلغ: ${sub.amount.toStringAsFixed(2)} ر.ي | المرفق: ${sub.receiptLabel}',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                        Text(
                          'الحالة: ${sub.status} • ${sub.timestamp}',
                          style: TextStyle(
                              fontSize: 12, color: DawadiyaColors.muted),
                        ),
                        if (sub.receiptImagePath.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          TextButton.icon(
                            onPressed: () => _openFullImagePreview(
                                'صورة الإيداع — ${sub.receiptLabel}',
                                sub.receiptImagePath),
                            icon: const Icon(Icons.image_outlined, size: 17),
                            label: const Text('معاينة صورة الإيداع'),
                          ),
                        ],
                        if (isPending) ...[
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              FilledButton.icon(
                                onPressed: () => _confirmDepositSubmission(sub),
                                icon: const Icon(Icons.check_circle_outline,
                                    size: 18),
                                label: const Text('تأكيد'),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFFB3261E),
                                  side: const BorderSide(
                                      color: Color(0xFFB3261E)),
                                ),
                                onPressed: () => _rejectDepositSubmission(sub),
                                icon: const Icon(Icons.cancel_outlined,
                                    size: 18),
                                label: const Text('رفض'),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}
