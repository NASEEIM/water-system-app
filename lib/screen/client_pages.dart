// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../main.dart';

extension _ClientPagesPart on _DawadiyaControllerScreenState {
  // ---------------- الرئيسية للعميل: ملخص ----------------
  Widget _buildClientDashboard(MeterRecord meter) {
    final months = MeterRecord.sortMonthsChronologically(meter.billedMonths);
    final lastMonth = months.isEmpty ? null : months.last;
    final due = meter.totalUnpaidAmount;
    final unread = meter.unreadNotifications;
    String? lastReadMonth;
    for (final m in months.reversed) {
      if (meter.monthCurrentReadings.containsKey(m)) {
        lastReadMonth = m;
        break;
      }
    }

    Widget stat(IconData icon, String label, String value, Color color,
            {VoidCallback? onTap}) =>
        Expanded(
          child: GlassCard(
            margin: const EdgeInsets.only(bottom: 10),
            onTap: onTap,
            child: Column(
              children: [
                Icon(icon, color: color, size: 28),
                const SizedBox(height: 4),
                Text(label,
                    style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted)),
                FittedBox(
                  child: Text(value,
                      style: TextStyle(
                          fontSize: 19, fontWeight: FontWeight.w900, color: color)),
                ),
              ],
            ),
          ),
        );

    return Column(
      children: [
        DawadiyaHeader(
          title: 'الرئيسية',
          subtitle: kProjectName,
          trailing: Stack(
            clipBehavior: Clip.none,
            children: [
              IconButton(
                tooltip: 'الإشعارات',
                onPressed: () => _openClientNotifications(meter),
                icon: const Icon(Icons.notifications, color: Colors.white, size: 28),
              ),
              if (unread > 0)
                Positioned(
                  right: 4,
                  top: 4,
                  child: CircleAvatar(
                    radius: 9,
                    backgroundColor: DawadiyaColors.danger,
                    child: Text('$unread',
                        style: const TextStyle(fontSize: 11, color: Colors.white)),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 110),
            children: [
              _clientHeroCard(meter),
              Row(
                children: [
                  stat(
                    due > 0 ? Icons.error_outline : Icons.check_circle,
                    'المستحق عليك',
                    '${due.toStringAsFixed(2)} ر.ي',
                    due > 0 ? DawadiyaColors.danger : DawadiyaColors.success,
                    onTap: () => setState(() => _clientTab = 1),
                  ),
                  const SizedBox(width: 10),
                  stat(
                    Icons.account_balance_wallet,
                    'رصيد محفظتي',
                    '${meter.walletBalance.toStringAsFixed(2)} ر.ي',
                    DawadiyaColors.blue,
                    onTap: () => _openWalletPage(meter),
                  ),
                ],
              ),
              if (lastMonth != null)
                GlassCard(
                  onTap: () => _openOfficialInvoiceDialog(meter, lastMonth),
                  child: Row(
                    children: [
                      const Icon(Icons.receipt_long,
                          color: DawadiyaColors.blue, size: 30),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('آخر فاتورة: $lastMonth',
                                style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: DawadiyaColors.text)),
                            Text(
                              'المبلغ ${meter.amountForMonth(lastMonth).toStringAsFixed(2)} ر.ي • '
                              'المتبقي ${meter.remainingForMonth(lastMonth).toStringAsFixed(2)}',
                              style: const TextStyle(fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_left, color: DawadiyaColors.blue),
                    ],
                  ),
                ),
              if (lastReadMonth != null)
                GlassCard(
                  child: Row(
                    children: [
                      const Icon(Icons.speed, color: DawadiyaColors.blue, size: 30),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('آخر قراءة: $lastReadMonth',
                                style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: DawadiyaColors.text)),
                            Text(
                              'القراءة ${meter.monthCurrentReadings[lastReadMonth]!.toStringAsFixed(0)} • '
                              'الاستهلاك ${meter.consumptionForMonth(lastReadMonth, meter.monthCurrentReadings[lastReadMonth]!).toStringAsFixed(0)} م³',
                              style: const TextStyle(fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              if (meter.notifications.isNotEmpty) ...[
                const Padding(
                  padding: EdgeInsets.fromLTRB(4, 6, 4, 8),
                  child: Text('آخر الإشعارات',
                      style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 16)),
                ),
                for (final n in meter.notifications.take(3)) _notificationCard(n),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _notificationCard(Map<String, dynamic> n) {
    final unread = n['read'] != true;
    return GlassCard(
      color: unread ? DawadiyaColors.tint(const Color(0xFFE3F2FD)) : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(unread ? Icons.notifications_active : Icons.notifications_none,
              color: DawadiyaColors.blue),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${n['title'] ?? ''}',
                    style: TextStyle(
                        fontWeight: FontWeight.w800, color: DawadiyaColors.text)),
                Text('${n['body'] ?? ''}', style: const TextStyle(fontSize: 13)),
                Text('${n['date'] ?? ''}',
                    style: TextStyle(fontSize: 11.5, color: DawadiyaColors.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openClientNotifications(MeterRecord meter) async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: DawadiyaColors.panel,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (ctx, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.all(14),
          children: [
            const Center(
              child: Text('الإشعارات',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            ),
            const SizedBox(height: 10),
            if (meter.notifications.isEmpty)
              const Padding(
                padding: EdgeInsets.all(20),
                child: Center(child: Text('لا توجد إشعارات')),
              ),
            for (final n in meter.notifications) _notificationCard(n),
          ],
        ),
      ),
    );
    if (meter.unreadNotifications > 0) {
      setState(meter.markNotificationsRead);
      // تنرسل «مقروءة» للسيرفر، عشان ما ترجع جديدة بعد الدخول مرة ثانية
      await _saveStore();
    }
  }

  // صفحة داخلية بنفس الهوية (معلوماتي، محفظتي)
  Future<void> _pushThemedPage(String title, String subtitle,
      Widget Function(StateSetter setLocal) builder) {
    return Navigator.of(context).push(MaterialPageRoute(
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => Scaffold(
          backgroundColor: DawadiyaColors.navy,
          body: WaterBackground(
            child: SafeArea(
              child: Column(
                children: [
                  DawadiyaHeader(
                    title: title,
                    subtitle: subtitle,
                    onBack: () => Navigator.of(ctx).pop(),
                  ),
                  Expanded(child: builder(setLocal)),
                ],
              ),
            ),
          ),
        ),
      ),
    ));
  }

  // ---------------- معلوماتي الخاصة ----------------
  Future<void> _openMyInfoPage(MeterRecord meter) {
    final phoneCtrl = TextEditingController(text: meter.phone);
    return _pushThemedPage('معلوماتي الخاصة', 'بياناتك وخلفية بطاقتك', (setLocal) {
      Future<void> setBg({String image = '', String preset = ''}) async {
        meter.avatarImagePath = image;
        meter.avatarPreset = preset;
        await _saveStore(persistOnly: true);
        setLocal(() {});
        if (mounted) setState(() {});
      }

      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          _clientHeroCard(meter),
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('خلفية بطاقتي',
                    style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 15.5,
                        color: DawadiyaColors.text)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final path = await _pickImagePath(fromCamera: false);
                          if (path != null && path.isNotEmpty) await setBg(image: path);
                        },
                        icon: const Icon(Icons.photo_library_outlined, size: 18),
                        label: const Text('من الألبوم'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final path = await _pickImagePath(fromCamera: true);
                          if (path != null && path.isNotEmpty) await setBg(image: path);
                        },
                        icon: const Icon(Icons.photo_camera_outlined, size: 18),
                        label: const Text('الكاميرا'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text('أو اختر خلفية صنعانية:',
                    style: TextStyle(fontSize: 13, color: DawadiyaColors.muted)),
                const SizedBox(height: 8),
                SizedBox(
                  height: 86,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final p in kSanaaniPresets)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 8),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => setBg(preset: p.id),
                            child: Container(
                              width: 92,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: meter.avatarPreset == p.id
                                      ? DawadiyaColors.bright
                                      : Colors.transparent,
                                  width: 3,
                                ),
                              ),
                              child: ProfileBackground(
                                presetId: p.id,
                                borderRadius: BorderRadius.circular(11),
                                child: Center(
                                  child: Text('${p.emoji}\n${p.label}',
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.bold)),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (meter.avatarImagePath.isNotEmpty || meter.avatarPreset.isNotEmpty)
                  TextButton.icon(
                    onPressed: () => setBg(),
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: const Text('إزالة الخلفية'),
                  ),
              ],
            ),
          ),
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('بيانات التواصل',
                    style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 15.5,
                        color: DawadiyaColors.text)),
                const SizedBox(height: 10),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'رقم الجوال',
                    helperText: 'رقم جوالك سيظهر في فواتيرك',
                    prefixIcon: Icon(Icons.phone_android),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () async {
                    final newPhone = phoneCtrl.text.trim();
                    final newEmail = meter.email;
                    if (newEmail.isNotEmpty &&
                        !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(newEmail)) {
                      _showSnack('البريد الإلكتروني غير صحيح.', isError: true);
                      return;
                    }
                    if (newPhone.isNotEmpty && newPhone != meter.phone) {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('تنبيه'),
                          content: Text(
                              'رقم جوالك ($newPhone) سيظهر في فواتيرك المطبوعة والمرسلة، '
                              'ويستخدمه المشروع للتواصل معك. هل تريد المتابعة؟'),
                          actions: [
                            TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: const Text('إلغاء')),
                            FilledButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: const Text('موافق')),
                          ],
                        ),
                      );
                      if (ok != true) return;
                    }
                    meter.phone = newPhone;
                    meter.email = newEmail;
                    _addLog(
                      category: 'general',
                      monthKey: _selectedMonthFilter,
                      title: 'تحديث معلومات العميل — ${meter.clientName}',
                      details:
                          'العميل ${meter.clientName} (عداد ${meter.meterNumber}) حدّث بياناته | '
                          'الجوال: ${newPhone.isEmpty ? 'غير مرفق' : newPhone} | '
                          'البريد: ${newEmail.isEmpty ? 'غير مرفق' : newEmail}.',
                      actor: meter.clientName,
                    );
                    await _saveStore();
                    setLocal(() {});
                    _showSnack('تم حفظ معلوماتك.');
                  },
                  icon: const Icon(Icons.save),
                  label: const Text('حفظ'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          GlassCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  const Icon(Icons.alternate_email, color: DawadiyaColors.blue),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('البريد الإلكتروني',
                        style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 15.5,
                            color: DawadiyaColors.text)),
                  ),
                  if (meter.hasVerifiedEmail)
                    const Chip(
                      label: Text('مؤكد ✓'),
                      visualDensity: VisualDensity.compact,
                    ),
                ]),
                const SizedBox(height: 6),
                Text(
                  meter.hasVerifiedEmail
                      ? meter.email
                      : 'أضف بريدك عشان توصلك الإيصالات والإشعارات المهمة، '
                          'وتقدر تستعيد كلمة المرور لو نسيتها.',
                  style: TextStyle(fontSize: 13.5, color: DawadiyaColors.muted),
                ),
                const SizedBox(height: 10),
                FilledButton.tonalIcon(
                  onPressed: () async {
                    await _openEmailSetup(meter);
                    setLocal(() {});
                  },
                  icon: Icon(meter.hasVerifiedEmail ? Icons.edit : Icons.add),
                  label: Text(meter.hasVerifiedEmail ? 'تغيير البريد' : 'إضافة بريد'),
                ),
                if (meter.hasVerifiedEmail)
                  TextButton(
                    onPressed: () async {
                      final err = await _sync?.sendNow('email_remove', {});
                      if (err != null) {
                        _showSnack(err, isError: true);
                        return;
                      }
                      meter.email = '';
                      meter.emailVerified = '';
                      await _saveStore(persistOnly: true);
                      setLocal(() {});
                      _showSnack('انحذف بريدك، وما بتوصلك رسائل عليه.');
                    },
                    child: const Text('حذف البريد وإلغاء الاشتراك'),
                  ),
              ],
            ),
          ),
        ],
      );
    });
  }

  /// إضافة البريد: يوصله كود 6 أرقام، يكتبه وينحفظ البريد مؤكد
  Future<void> _openEmailSetup(MeterRecord meter) async {
    final sync = _sync;
    if (sync == null || !sync.loggedIn) {
      _showSnack('إضافة البريد تحتاج اتصال بالسيرفر.', isError: true);
      return;
    }
    final emailCtrl = TextEditingController(text: meter.email);
    final codeCtrl = TextEditingController();
    var sent = false;
    var busy = false;
    String? err;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          icon: const Icon(Icons.alternate_email, size: 34),
          title: Text(sent ? 'اكتب الكود' : 'إضافة بريد إلكتروني'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: emailCtrl,
                enabled: !sent,
                keyboardType: TextInputType.emailAddress,
                textDirection: TextDirection.ltr,
                decoration: const InputDecoration(
                  labelText: 'البريد',
                  border: OutlineInputBorder(),
                ),
              ),
              if (sent) ...[
                const SizedBox(height: 10),
                Text('أرسلنا كود من 6 أرقام لبريدك (شوف الرسائل غير المرغوبة لو ما لقيته).',
                    style: TextStyle(fontSize: 13, color: DawadiyaColors.muted)),
                const SizedBox(height: 8),
                TextField(
                  controller: codeCtrl,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 22, letterSpacing: 6, fontWeight: FontWeight.bold),
                  decoration: const InputDecoration(counterText: '', border: OutlineInputBorder()),
                ),
              ],
              if (err != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(err!, style: const TextStyle(color: DawadiyaColors.danger)),
                ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      setD(() {
                        busy = true;
                        err = null;
                      });
                      if (!sent) {
                        final e = await sync.sendNow(
                            'email_send_code', {'email': emailCtrl.text.trim()});
                        setD(() {
                          busy = false;
                          if (e == null) {
                            sent = true;
                          } else {
                            err = e;
                          }
                        });
                        return;
                      }
                      final e = await sync.sendNow('email_verify', {'code': codeCtrl.text.trim()});
                      if (e != null) {
                        setD(() {
                          busy = false;
                          err = e;
                        });
                        return;
                      }
                      meter.email = emailCtrl.text.trim().toLowerCase();
                      meter.emailVerified = meter.email;
                      await _saveStore(persistOnly: true);
                      if (ctx.mounted) Navigator.pop(ctx);
                      _showSnack('تم تأكيد بريدك ✅');
                      unawaited(sync.pull());
                    },
              child: Text(sent ? 'تأكيد' : 'أرسل الكود'),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------- محفظتي ----------------
  Future<void> _openWalletPage(MeterRecord meter) {
    return _pushThemedPage('محفظتي', 'الرصيد وشحن المحفظة', (setLocal) {
      final mine = _store.depositSubmissions
          .where((d) => d.clientId == meter.id || d.meterNumber == meter.meterNumber)
          .toList();
      Color stColor(String st) => st == 'مؤكد'
          ? DawadiyaColors.success
          : st == 'مرفوض'
              ? DawadiyaColors.danger
              : DawadiyaColors.warning;
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          GlassCard(
            child: Column(
              children: [
                const Icon(Icons.account_balance_wallet,
                    color: DawadiyaColors.blue, size: 40),
                const SizedBox(height: 4),
                Text('رصيد محفظتي',
                    style: TextStyle(fontSize: 14, color: DawadiyaColors.muted)),
                Text('${meter.walletBalance.toStringAsFixed(2)} ر.ي',
                    style: TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.w900,
                        color: DawadiyaColors.text)),
                const SizedBox(height: 12),
                PrimaryPillButton(
                  label: 'شحن محفظتي',
                  icon: Icons.add_card,
                  onPressed: () async {
                    await _startWalletTopUp(meter);
                    setLocal(() {});
                  },
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 50,
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: DawadiyaColors.deep,
                      side: const BorderSide(color: DawadiyaColors.blue, width: 1.4),
                      shape: const StadiumBorder(),
                    ),
                    onPressed: () async {
                      await _openPayBillsFromWallet(meter);
                      setLocal(() {});
                    },
                    icon: const Icon(Icons.receipt_long),
                    label: Text(
                        'تسديد الفواتير (${meter.totalUnpaidAmount.toStringAsFixed(2)} ر.ي)',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ),
          if (mine.isNotEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 6, 4, 8),
              child: Text('طلبات الشحن',
                  style: TextStyle(
                      color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
            ),
          for (final r in mine)
            GlassCard(
              accent: stColor(r.status),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text('${r.amount.toStringAsFixed(2)} ر.ي — ${r.channel}',
                            style: TextStyle(
                                fontWeight: FontWeight.w800, color: DawadiyaColors.text)),
                      ),
                      Text(r.status,
                          style: TextStyle(
                              color: stColor(r.status), fontWeight: FontWeight.bold)),
                    ],
                  ),
                  Text('رقم العملية: ${r.receiptLabel}', style: const TextStyle(fontSize: 13)),
                  Text(r.timestamp,
                      style: TextStyle(fontSize: 12, color: DawadiyaColors.muted)),
                  if (r.reviewNote.isNotEmpty)
                    Text('ملاحظة المسؤول: ${r.reviewNote}',
                        style: const TextStyle(fontSize: 12.5, color: DawadiyaColors.danger)),
                ],
              ),
            ),
        ],
      );
    });
  }

  /// تسديد الفواتير من رصيد المحفظة: يختار العميل آخر شهر أو أي شهر مستحق
  /// أو الرصيد السابق، أو "تسديد الكل".
  /// زر «سداد» على الفاتورة: من المحفظة، أو تحويل مربوط بالفاتورة، أو نقداً للمحصّل
  Future<void> _openPayInvoiceSheet(MeterRecord meter, String month) async {
    final remaining = meter.remainingFor(month);
    if (remaining <= 0) {
      _showSnack('فاتورة $month مسددة ✅');
      return;
    }
    final collector = meter.collectorNameFor(month).isNotEmpty
        ? meter.collectorNameFor(month)
        : meter.collectorName;
    final collectorPhone = meter.collectorPhoneFor(month).isNotEmpty
        ? meter.collectorPhoneFor(month)
        : meter.collectorPhone;
    Widget option(IconData icon, Color color, String title, String sub, String value,
            {bool enabled = true}) =>
        Builder(
          builder: (ctx) => Card(
            elevation: 0,
            color: DawadiyaColors.tint(Colors.white),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: ListTile(
              enabled: enabled,
              leading: CircleAvatar(
                backgroundColor: color.withOpacity(0.12),
                child: Icon(icon, color: color),
              ),
              title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text(sub, style: const TextStyle(fontSize: 12.5)),
              trailing: const Icon(Icons.chevron_left),
              onTap: () => Navigator.pop(ctx, value),
            ),
          ),
        );
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: DawadiyaColors.panel,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('سداد فاتورة $month',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
              Text('المتبقي: ${remaining.toStringAsFixed(2)} ر.ي',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.bold, color: DawadiyaColors.danger)),
              const SizedBox(height: 10),
              option(
                Icons.account_balance_wallet_outlined,
                DawadiyaColors.blue,
                'من محفظتي',
                meter.walletBalance > 0
                    ? 'رصيدك ${meter.walletBalance.toStringAsFixed(2)} ر.ي — تتسدد فوراً'
                    : 'ما عندك رصيد في المحفظة',
                'wallet',
                enabled: meter.walletBalance > 0,
              ),
              option(
                Icons.account_balance_outlined,
                const Color(0xFF00838F),
                'تحويل (الكريمي / جيب)',
                'حوّل وارفع الإيصال، ولما يعتمده المسؤول تتسدد الفاتورة',
                'transfer',
              ),
              option(
                Icons.payments_outlined,
                DawadiyaColors.success,
                'نقداً للمحصّل',
                collector.isEmpty
                    ? 'ادفع للمحصّل لما يجي يقرأ العداد'
                    : 'المحصّل: $collector${collectorPhone.isEmpty ? '' : ' — $collectorPhone'}',
                'cash',
              ),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case 'wallet':
        await _openPayBillsFromWallet(meter, month: month);
      case 'transfer':
        await _startWalletTopUp(meter, forMonth: month);
      case 'cash':
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            icon: const Icon(Icons.payments_outlined, size: 36, color: DawadiyaColors.success),
            title: const Text('السداد نقداً للمحصّل'),
            content: Text(
              '${collector.isEmpty ? 'ادفع للمحصّل لما يجي يقرأ العداد.' : 'ادفع المبلغ للمحصّل $collector${collectorPhone.isEmpty ? '' : ' (جواله: $collectorPhone)'}.'}\n\n'
              'أول ما يسجّل المبلغ في جواله ينقص دينك فوراً، ويوصلك إشعار فيه المبلغ ورقم العملية. '
              'لا تسلّم فلوس لأحد بدون ما يوصلك هذا الإشعار.',
              style: const TextStyle(height: 1.5),
            ),
            actions: [
              if (collectorPhone.isNotEmpty)
                TextButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: collectorPhone));
                    Navigator.pop(ctx);
                    _showSnack('تم نسخ رقم المحصّل.');
                  },
                  icon: const Icon(Icons.copy, size: 18),
                  label: const Text('نسخ رقمه'),
                ),
              FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('تمام')),
            ],
          ),
        );
    }
  }

  Future<void> _openPayBillsFromWallet(MeterRecord meter, {String? month}) async {
    if (_needsNet('السداد من المحفظة')) return;
    final items = meter.dueItems();
    if (items.isEmpty) {
      _showSnack('لا توجد مستحقات عليك 🎉');
      return;
    }
    if (meter.walletBalance <= 0) {
      final topUp = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.account_balance_wallet_outlined,
              size: 40, color: DawadiyaColors.danger),
          title: const Text('لا يوجد لديك رصيد في محفظتك'),
          content: Text(
              'عليك ${meter.totalUnpaidAmount.toStringAsFixed(2)} ر.ي. اشحن محفظتك بتحويل '
              'المبلغ وإرسال صورة الإيصال، وبعد ما يعتمده المسؤول تقدر تسدد من هنا.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إغلاق')),
            FilledButton.icon(
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.add_card),
              label: const Text('شحن محفظتي'),
            ),
          ],
        ),
      );
      if (topUp == true && mounted) await _startWalletTopUp(meter);
      return;
    }
    final total = meter.totalUnpaidAmount;
    // من زر «سداد» على فاتورة: الشهر محدد، ما نسأل
    final choice = month != null && meter.remainingFor(month) > 0
        ? month
        : await showModalBottomSheet<String>(
      context: context,
      backgroundColor: DawadiyaColors.panel,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints:
              BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.75),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            children: [
              const Text('تسديد الفواتير من محفظتي',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
              Text('رصيد محفظتك: ${meter.walletBalance.toStringAsFixed(2)} ر.ي',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted)),
              const SizedBox(height: 8),
              for (int i = 0; i < items.length; i++)
                ListTile(
                  dense: true,
                  leading: Icon(
                    i == 0 ? Icons.star_rounded : Icons.receipt_outlined,
                    size: 20,
                    color: i == 0 ? DawadiyaColors.warning : DawadiyaColors.blue,
                  ),
                  title: Text(
                    i == 0 && items[i]['key'] != MeterRecord.kOpeningKey
                        ? 'آخر شهر: ${items[i]['label']}'
                        : '${items[i]['label']}',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  trailing: Text(
                    '${(items[i]['remaining'] as double).toStringAsFixed(2)} ر.ي',
                    style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.bold,
                        color: DawadiyaColors.danger),
                  ),
                  onTap: () => Navigator.pop(ctx, items[i]['key'] as String),
                ),
              const Divider(),
              ListTile(
                dense: true,
                leading: const Icon(Icons.done_all,
                    size: 20, color: DawadiyaColors.success),
                title: const Text('تسديد كل المستحقات',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                trailing: Text('${total.toStringAsFixed(2)} ر.ي',
                    style: const TextStyle(
                        fontSize: 13.5, fontWeight: FontWeight.bold)),
                onTap: () => Navigator.pop(ctx, '__all__'),
              ),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;

    final bool all = choice == '__all__';
    final double due = all ? total : meter.remainingFor(choice);
    final double pay = due < meter.walletBalance ? due : meter.walletBalance;
    final label = all
        ? 'كل المستحقات'
        : (choice == MeterRecord.kOpeningKey ? MeterRecord.kOpeningLabel : choice);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تأكيد التسديد'),
        content: Text(
          'سيتم خصم ${pay.toStringAsFixed(2)} ر.ي من محفظتك لتسديد $label.'
          '${pay < due ? '\nرصيدك لا يكفي للمبلغ كاملاً (${due.toStringAsFixed(2)})، وسيبقى ${(due - pay).toStringAsFixed(2)} ر.ي.' : ''}',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('تسديد')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final preferKey = all ? (meter.dueItems().first['key'] as String) : choice;
      final parts = meter.applyPayment(
        pay,
        preferKey: preferKey,
        method: 'المحفظة',
        by: meter.clientName,
        fromWallet: true,
      );
      _sync?.send('pay', {
        'meterId': meter.id,
        'amount': pay,
        if (preferKey != MeterRecord.kOpeningKey) 'month': preferKey,
        'fromWallet': true,
      }, meterId: meter.id);
      final desc = parts
          .map((p) => '${p['label']}: ${(p['amt'] as double).toStringAsFixed(2)}')
          .join(' • ');
      meter.addNotification('تم التسديد من محفظتك ✅',
          'تم خصم ${pay.toStringAsFixed(2)} ر.ي ($desc). المتبقي عليك ${meter.totalUnpaidAmount.toStringAsFixed(2)} ر.ي.');
      _addLog(
        category: 'payment',
        monthKey: all ? _selectedMonthFilter : choice,
        title: 'تسديد من المحفظة — ${meter.clientName}',
        details:
            'العميل ${meter.clientName} (عداد ${meter.meterNumber}) سدّد من محفظته '
            '${pay.toStringAsFixed(2)} ر.ي | $desc.',
        actor: meter.clientName,
      );
      await _saveStore();
      if (mounted) setState(() {});
      _showSnack('تم التسديد. المتبقي عليك ${meter.totalUnpaidAmount.toStringAsFixed(2)} ر.ي');
    } on StateError catch (e) {
      _showSnack(e.message, isError: true);
    }
  }

  /// خطوات الشحن: الطريقة ← المبلغ ورقم العملية والإيصال ← إرسال للمسؤول
  Future<void> _startWalletTopUp(MeterRecord meter, {String forMonth = ''}) async {
    if (_needsNet(forMonth.isEmpty ? 'شحن المحفظة' : 'السداد بتحويل')) return;
    final methods = <Map<String, String>>[
      {'name': 'جيب', 'account': _store.jaibWalletAccount, 'icon': 'wallet'},
      {'name': 'الكريمي', 'account': _store.kuraimiAccount, 'icon': 'bank'},
      {'name': 'تحويل بنكي', 'account': _store.customPaymentAccount, 'icon': 'transfer'},
    ];
    final method = await showModalBottomSheet<Map<String, String>>(
      context: context,
      backgroundColor: DawadiyaColors.panel,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(forMonth.isEmpty ? 'اختر طريقة الشحن' : 'اختر طريقة التحويل لفاتورة $forMonth',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              for (final m in methods)
                ListTile(
                  dense: true,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  leading: CircleAvatar(
                    radius: 17,
                    backgroundColor: DawadiyaColors.ice,
                    child: Icon(
                      m['icon'] == 'wallet'
                          ? Icons.account_balance_wallet_outlined
                          : m['icon'] == 'bank'
                              ? Icons.account_balance_outlined
                              : Icons.swap_horiz,
                      size: 18,
                      color: DawadiyaColors.blue,
                    ),
                  ),
                  title: Text(m['name']!,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                  subtitle: Text(
                      (m['account'] ?? '').isEmpty ? 'رقم الحساب غير مضاف بعد' : 'الحساب: ${m['account']}',
                      style: const TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.chevron_left, size: 20),
                  onTap: () => Navigator.pop(ctx, m),
                ),
            ],
          ),
        ),
      ),
    );
    if (method == null || !mounted) return;

    final amountCtrl = TextEditingController(
        text: forMonth.isEmpty ? '' : meter.remainingFor(forMonth).toStringAsFixed(2));
    final refCtrl = TextEditingController();
    String imagePath = '';
    String? error;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: DawadiyaColors.panel,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
              16, 14, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(forMonth.isEmpty
                        ? 'الشحن عبر ${method['name']}'
                        : 'سداد فاتورة $forMonth عبر ${method['name']}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                if ((method['account'] ?? '').isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('حوّل المبلغ إلى: ${method['account']}',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted)),
                  ),
                const SizedBox(height: 12),
                TextField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(fontSize: 14),
                  decoration: const InputDecoration(
                    labelText: 'المبلغ (ر.ي)',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: refCtrl,
                  style: const TextStyle(fontSize: 14),
                  decoration: const InputDecoration(
                    labelText: 'رقم العملية (إجباري)',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final p = await _pickImagePath(fromCamera: false);
                          if (p != null && p.isNotEmpty) setSheet(() => imagePath = p);
                        },
                        icon: const Icon(Icons.photo_library_outlined, size: 17),
                        label: const Text('صورة الإيصال', style: TextStyle(fontSize: 13)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final p = await _pickImagePath(fromCamera: true);
                        if (p != null && p.isNotEmpty) setSheet(() => imagePath = p);
                      },
                      icon: const Icon(Icons.photo_camera_outlined, size: 17),
                      label: const Text('تصوير', style: TextStyle(fontSize: 13)),
                    ),
                  ],
                ),
                Text(
                  imagePath.isEmpty ? 'صورة الإيصال اختيارية' : '✓ تم إرفاق صورة الإيصال',
                  style: TextStyle(
                      fontSize: 12,
                      color: imagePath.isEmpty ? DawadiyaColors.muted : DawadiyaColors.success),
                ),
                if (error != null) ...[
                  const SizedBox(height: 6),
                  Text(error!,
                      style: const TextStyle(color: DawadiyaColors.danger, fontSize: 13)),
                ],
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () async {
                    final amt = double.tryParse(
                        amountCtrl.text.trim().replaceAll(',', '.'));
                    final ref = refCtrl.text.trim();
                    if (amt == null || amt <= 0) {
                      setSheet(() => error = 'أدخل مبلغاً صحيحاً.');
                      return;
                    }
                    if (ref.length < 3) {
                      setSheet(() => error = 'رقم العملية إجباري.');
                      return;
                    }
                    final dup = _store.depositSubmissions.any((d) =>
                        d.status != 'مرفوض' &&
                        d.receiptLabel.trim().toLowerCase() == ref.toLowerCase());
                    if (dup) {
                      setSheet(() => error = 'رقم العملية هذا مُرسل مسبقاً.');
                      return;
                    }
                    final sub = DepositReceiptSubmission(
                      id: DateTime.now().microsecondsSinceEpoch.toString(),
                      clientId: meter.id,
                      clientName: meter.clientName,
                      meterNumber: meter.meterNumber,
                      phone: meter.phone,
                      channel: method['name']!,
                      amount: double.parse(amt.toStringAsFixed(2)),
                      receiptLabel: ref,
                      receiptImagePath: imagePath,
                      timestamp: formatFullTimestamp(DateTime.now()),
                      forMonth: forMonth,
                    );
                    _store.depositSubmissions.insert(0, sub);
                    _sync?.submitDeposit(sub);
                    _addLog(
                      category: 'general',
                      monthKey: _selectedMonthFilter,
                      title: 'طلب شحن محفظة (${method['name']}) — ${meter.clientName}',
                      details:
                          'العميل ${meter.clientName} (عداد ${meter.meterNumber}) طلب شحن '
                          '${amt.toStringAsFixed(2)} ر.ي عبر ${method['name']} برقم العملية $ref'
                          '${imagePath.isEmpty ? '' : ' مع صورة الإيصال'} — بانتظار اعتماد المسؤول.',
                      actor: meter.clientName,
                    );
                    meter.addNotification(
                        forMonth.isEmpty ? 'تم استلام طلب الشحن' : 'تم استلام طلب السداد',
                        forMonth.isEmpty
                            ? 'طلبك بشحن ${amt.toStringAsFixed(2)} ر.ي قيد المراجعة، وسيصلك إشعار بعد تحقق المسؤول.'
                            : 'تحويلك ${amt.toStringAsFixed(2)} ر.ي لفاتورة $forMonth قيد المراجعة، '
                                'ولما يعتمده المسؤول تتسدد الفاتورة ويوصلك إشعار.');
                    await _saveStore();
                    if (ctx.mounted) Navigator.pop(ctx);
                    _showSnack(forMonth.isEmpty
                        ? 'تم إرسال طلب الشحن للمسؤول.'
                        : 'تم إرسال التحويل للمسؤول، وبتتسدد الفاتورة بعد اعتماده.');
                    if (mounted) setState(() {});
                  },
                  icon: const Icon(Icons.send, size: 18),
                  label: const Text('إرسال للمسؤول'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
