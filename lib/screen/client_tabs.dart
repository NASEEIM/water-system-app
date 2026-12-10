// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../main.dart';

extension _ClientTabsPart on _DawadiyaControllerScreenState {
  Widget _buildClientMainBody(MeterRecord? meter) {
    if (meter == null) {
      return const Center(child: Text('لا توجد بيانات مرتبطة بهذا العداد.'));
    }
    if (_navIndex == 1) {
      return _buildClientProfileAndWalletTab(meter);
    }
    return _buildClientInvoicesTab(meter);
  }

  Widget _buildClientInvoicesTab(MeterRecord meter) {
    final hasKuraimi = _store.kuraimiAccount.trim().isNotEmpty;
    final hasJaib = _store.jaibWalletAccount.trim().isNotEmpty;
    final hasCustom = _store.customPaymentAccount.trim().isNotEmpty;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'مرحبا ${meter.clientName} ${utcGreeting()}',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: DawadiyaColors.text,
                  ),
                ),
                const Divider(height: 20),
                Text('اسم العميل: ${meter.clientName}'),
                Text('العداد (اسم المستخدم): ${meter.meterUsername}'),
                Text('رقم العداد: ${meter.meterNumber}'),
                Text(
                    'سعر الوحدة المعتمد: ${_store.defaultUnitPrice.toStringAsFixed(2)} ر.ي'),
                Text('القراءة السابقة: ${meter.previousReading}'),
                Text('القراءة الحالية: ${meter.currentReading}'),
                Text('الاستهلاك: ${meter.consumption} م³'),
                Text(
                  'إجمالي الفواتير: ${meter.totalBilledAmount.toStringAsFixed(2)} ر.ي',
                ),
                Text(
                  'المسدد: ${meter.totalPaidAmount.toStringAsFixed(2)} ر.ي',
                ),
                Text(
                  'المتبقي المستحق: ${meter.totalUnpaidAmount.toStringAsFixed(2)} ر.ي',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: meter.totalUnpaidAmount < 0
                        ? const Color(0xFF0E6BA8)
                        : const Color(0xFFB3261E),
                  ),
                ),
                Text(
                  'رصيد المحفظة: ${meter.walletBalance.toStringAsFixed(2)} ر.ي',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1B5E20),
                  ),
                ),
                if (meter.invoiceNote.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('ملاحظة الفاتورة: ${meter.invoiceNote}'),
                ],
                const SizedBox(height: 12),
                const Text(
                  'حسابات الدفع المعتمدة من المسؤول:',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                if (!hasKuraimi && !hasJaib && !hasCustom)
                  Text(
                    'لم يقم المسؤول بإضافة حسابات الدفع بعد.',
                    style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted),
                  )
                else ...[
                  if (hasKuraimi)
                    Text('• حساب بنك الكريمي: ${_store.kuraimiAccount}'),
                  if (hasJaib)
                    Text('• حساب محفظة جيب: ${_store.jaibWalletAccount}'),
                  if (hasCustom)
                    Text('• حساب آخر للدفع: ${_store.customPaymentAccount}'),
                ],
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Expanded(
                      child: Text(
                        'سجل الفواتير والأشهر السابقة:',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => _openMeterMonthsHistoryDialog(meter),
                      icon: const Icon(Icons.calendar_month, size: 18),
                      label: Text(
                        'مراجعة كل الشهور (${MeterRecord.sortMonthsChronologically(meter.billedMonths).length})',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: MeterRecord.sortMonthsChronologically(
                          meter.billedMonths)
                      .map((m) {
                    final paid = meter.isMonthPaid(m);
                    final partial = meter.isMonthPartial(m);
                    final replaceNote = meter.replacementNotes[m];
                    final note = [meter.monthNotes[m], replaceNote]
                        .where((e) => e != null && e.isNotEmpty)
                        .join(' • ');
                    return ActionChip(
                      label: Text(
                        '$m: ${paid ? 'مسدد' : (partial ? 'مسدد جزئياً — المتبقي ${meter.remainingForMonth(m).toStringAsFixed(2)}' : 'غير مسدد')} (${meter.amountForMonth(m).toStringAsFixed(2)} ر.ي)${note != null && note.isNotEmpty ? ' • $note' : ''}',
                      ),
                      backgroundColor: paid
                          ? Colors.green.withOpacity(0.15)
                          : Colors.orange.withOpacity(0.18),
                      onPressed: () => _openOfficialInvoiceDialog(meter, m),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => _openOfficialInvoiceDialog(
                      meter,
                      meter.billedMonths.isNotEmpty
                          ? meter.billedMonths.last
                          : 'ديسمبر 2026',
                    ),
                    icon: const Icon(Icons.receipt_long),
                    label: const Text(
                        'عرض الفاتورة الرسمية القابلة للتعديل والطباعة'),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
                    onPressed: _openAssistant,
                    icon: const Icon(Icons.smart_toy_outlined),
                    label: const Text('اسأل المساعد الذكي 🤖'),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                            foregroundColor: DawadiyaColors.danger,
                            shape: const StadiumBorder()),
                        onPressed: () => _newReportDialog(meter),
                        icon: const Icon(Icons.report_problem_outlined),
                        label: const Text('بلاغ عن مشكلة'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
                        onPressed: _openMyReports,
                        icon: const Icon(Icons.list_alt),
                        label: const Text('بلاغاتي'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                // زر التسديد ظاهر دايماً: لو ما فيه رصيد تطلع رسالة وخيار الشحن
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF2E7D32),
                        shape: const StadiumBorder()),
                    onPressed: () async {
                      await _openPayBillsFromWallet(meter);
                      if (mounted) setState(() {});
                    },
                    icon: const Icon(Icons.payments),
                    label: Text(
                      meter.totalUnpaidAmount > 0
                          ? 'تسديد الفاتورة (${meter.totalUnpaidAmount.toStringAsFixed(2)} ر.ي)'
                          : 'تسديد الفاتورة',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildClientProfileAndWalletTab(MeterRecord meter) {
    final phoneCtrl = TextEditingController(text: meter.phone);
    final emailCtrl = TextEditingController(text: meter.email);
    final newPassCtrl = TextEditingController();
    final rechargeAmtCtrl = TextEditingController();
    final receiptLabelCtrl = TextEditingController();
    String rechargeChannel = 'جيب';
    String attachedDepositImagePath = '';

    final myReceipts = _store.depositSubmissions
        .where(
            (d) => d.clientId == meter.id || d.meterNumber == meter.meterNumber)
        .toList();

    return StatefulBuilder(
      builder: (ctx, setLocal) => ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Card(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'محفظة العميل الخاصة',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: DawadiyaColors.text,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'الرصيد الحالي في المحفظة: ${meter.walletBalance.toStringAsFixed(2)} ر.ي',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF1B5E20),
                    ),
                  ),
                  Text(
                    'ملاحظة: إضافة/اعتماد الرصيد في المحفظة يتم فقط من قِبل المسؤول بعد التحقق.',
                    style: TextStyle(fontSize: 12, color: DawadiyaColors.muted),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'إضافة مبلغ للمحفظة عبر:',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  const SizedBox(height: 6),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment<String>(value: 'جيب', label: Text('جيب')),
                      ButtonSegment<String>(
                        value: 'الكريمي',
                        label: Text('الكريمي'),
                      ),
                      ButtonSegment<String>(
                        value: 'تحويل بنكي',
                        label: Text('تحويل بنكي'),
                      ),
                    ],
                    selected: {rechargeChannel},
                    onSelectionChanged: (sel) {
                      setLocal(() => rechargeChannel = sel.first);
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: rechargeAmtCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'المبلغ المراد إضافته للمحفظة',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: receiptLabelCtrl,
                    decoration: InputDecoration(
                      labelText: rechargeChannel == 'تحويل بنكي'
                          ? 'إرفاق / وصف صورة الإيداع البنكي (مثال: إيصال_إيداع_01.jpg)'
                          : 'رقم العملية / مرجع الإيداع (اختياري)',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final path = await _pickImagePath(fromCamera: false);
                            if (path != null && path.isNotEmpty) {
                              setLocal(() {
                                attachedDepositImagePath = path;
                                if (receiptLabelCtrl.text.trim().isEmpty) {
                                  receiptLabelCtrl.text =
                                      path.split('/').last.split('\\').last;
                                }
                              });
                            }
                          },
                          icon: const Icon(Icons.photo_library_outlined, size: 18),
                          label: const Text('اختيار صورة الإيداع'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final path = await _pickImagePath(fromCamera: true);
                          if (path != null && path.isNotEmpty) {
                            setLocal(() {
                              attachedDepositImagePath = path;
                              if (receiptLabelCtrl.text.trim().isEmpty) {
                                receiptLabelCtrl.text =
                                    path.split('/').last.split('\\').last;
                              }
                            });
                          }
                        },
                        icon: const Icon(Icons.photo_camera_outlined, size: 18),
                        label: const Text('تصوير'),
                      ),
                    ],
                  ),
                  _buildImageStrip(
                    label: 'صورة الإيداع',
                    imagePaths: attachedDepositImagePath.isEmpty
                        ? const []
                        : [attachedDepositImagePath],
                    onRemove: (_) =>
                        setLocal(() => attachedDepositImagePath = ''),
                  ),
                  const SizedBox(height: 6),
                  FilledButton.icon(
                    onPressed: () async {
                      final amt = double.tryParse(rechargeAmtCtrl.text.trim());
                      if (amt == null || amt <= 0) {
                        _showSnack('يرجى إدخال مبلغ صحيح أكبر من صفر.',
                            isError: true);
                        return;
                      }
                      final label = receiptLabelCtrl.text.trim().isEmpty
                          ? (attachedDepositImagePath.isNotEmpty
                              ? attachedDepositImagePath
                                  .split('/')
                                  .last
                                  .split('\\')
                                  .last
                              : (rechargeChannel == 'تحويل بنكي'
                                  ? 'صورة_إيداع_بنكي_${DateTime.now().millisecondsSinceEpoch}.jpg'
                                  : 'إشعار_$rechargeChannel'))
                          : receiptLabelCtrl.text.trim();

                      final sub = DepositReceiptSubmission(
                        id: DateTime.now().microsecondsSinceEpoch.toString(),
                        clientId: meter.id,
                        clientName: meter.clientName,
                        meterNumber: meter.meterNumber,
                        phone: meter.phone,
                        channel: rechargeChannel,
                        amount: double.parse(amt.toStringAsFixed(2)),
                        receiptLabel: label,
                        receiptImagePath: attachedDepositImagePath,
                        timestamp: formatFullTimestamp(DateTime.now()),
                        status: 'قيد المراجعة',
                      );
                      _store.depositSubmissions.insert(0, sub);
                    _sync?.submitDeposit(sub);
                      _addLog(
                        category: 'general',
                        monthKey: _selectedMonthFilter,
                        title:
                            'طلب شحن محفظة ($rechargeChannel) — ${meter.clientName}',
                        details:
                            'العميل ${meter.clientName} (عداد ${meter.meterNumber}) أرسل طلب إضافة ${amt.toStringAsFixed(2)} ر.ي عبر $rechargeChannel (المرفق: $label) بانتظار اعتماد المسؤول.',
                        actor: meter.clientName,
                      );
                      rechargeAmtCtrl.clear();
                      receiptLabelCtrl.clear();
                      attachedDepositImagePath = '';
                      await _saveStore();
                      setLocal(() {});
                      _showSnack(
                        'تم إرسال طلب الشحن وصورة/إشعار الإيداع إلى قائمة المسؤول للاعتماد.',
                      );
                    },
                    icon: const Icon(Icons.upload_file),
                    label: Text(
                      rechargeChannel == 'تحويل بنكي'
                          ? 'رفع صورة الإيداع وإرسال للمسؤول'
                          : 'إرسال طلب الشحن للمسؤول',
                    ),
                  ),
                  if (myReceipts.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'طلبات الإيداع والشحن الخاصة بك:',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    ...myReceipts.map(
                      (r) => Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '• ${r.channel}: ${r.amount.toStringAsFixed(2)} ر.ي | المرفق: ${r.receiptLabel} | الحالة: ${r.status}',
                                style: const TextStyle(fontSize: 12.5),
                              ),
                            ),
                            if (r.receiptImagePath.isNotEmpty)
                              TextButton(
                                onPressed: () => _openFullImagePreview(
                                    'صورة الإيداع — ${r.receiptLabel}',
                                    r.receiptImagePath),
                                child: const Text('عرض الصورة'),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'الملف الشخصي للعميل',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: DawadiyaColors.text,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText:
                          'رقم الجوال (للتعرف عليه عند التواصل مع واتساب التطبيق)',
                      prefixIcon: Icon(Icons.phone_android),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText:
                          'البريد الإلكتروني (لتعديل كلمة المرور عند نسيانها)',
                      prefixIcon: Icon(Icons.email_outlined),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: newPassCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText:
                          'كلمة مرور جديدة (اختياري لتعديل كلمة المرور)',
                      prefixIcon: Icon(Icons.lock_reset),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () async {
                      meter.phone = phoneCtrl.text.trim();
                      meter.email = emailCtrl.text.trim();
                      final np = newPassCtrl.text.trim();
                      if (np.isNotEmpty) {
                        meter.password = PasswordSecurityUtil.hashPassword(np);
                        meter.passwordChanged = true;
                        _sync?.send('change_password', {'newPassword': np},
                            meterId: meter.id);
                      }
                      newPassCtrl.clear();
                      _addLog(
                        category: 'general',
                        monthKey: _selectedMonthFilter,
                        title:
                            'تحديث الملف الشخصي للعميل — ${meter.clientName}',
                        details:
                            'تم تحديث بيانات العميل (${meter.clientName} — عداد ${meter.meterNumber}) | الجوال: ${meter.phone.isEmpty ? 'غير مرفق' : meter.phone} | البريد: ${meter.email.isEmpty ? 'غير مرفق' : meter.email}.',
                        actor: meter.clientName,
                      );
                      await _saveStore();
                      _showSnack('تم حفظ بيانات الملف الشخصي بنجاح.');
                    },
                    icon: const Icon(Icons.save),
                    label: const Text('حفظ بيانات الملف الشخصي'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
