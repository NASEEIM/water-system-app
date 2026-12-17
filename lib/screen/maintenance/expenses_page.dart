// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

/// مصروفات الصيانة (الشكل الداكن)
extension _ExpensesPart on _DawadiyaControllerScreenState {
  Future<void> _openMaintenanceExpensesDialog() async {
    if (_session?.role != UserRoleType.admin) return;

    final titleCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    final performerCtrl = TextEditingController();
    final monthsList = _collectKnownMonths();
    final nowIdx = DateTime.now().month - 1;
    String formMonth = (DateTime.now().year == 2026 && nowIdx < kMonths2026.length)
        ? kMonths2026[nowIdx]
        : monthsList.last;
    String filterMonth = 'جميع الشهور';
    String? editingId;
    List<String> formReplacedPartsImages = [];
    List<String> formMaintenanceInvoiceImages = [];
    var showForm = false; // نموذج الإضافة يطلع بزر «إضافة مصروف»

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final filtered = _store.maintenanceExpenses
              .where((e) =>
                  filterMonth == 'جميع الشهور' || e.monthKey == filterMonth)
              .toList();
          double filteredTotal = 0;
          for (final e in filtered) {
            filteredTotal += e.amount;
          }
          double allTotal = 0;
          for (final e in _store.maintenanceExpenses) {
            allTotal += e.amount;
          }

          void resetForm() {
            titleCtrl.clear();
            amountCtrl.clear();
            notesCtrl.clear();
            performerCtrl.clear();
            formReplacedPartsImages = [];
            formMaintenanceInvoiceImages = [];
            editingId = null;
          }

          Future<void> saveExpense() async {
            final title = titleCtrl.text.trim();
            final amount =
                double.tryParse(amountCtrl.text.trim().replaceAll(',', '.'));
            if (title.isEmpty) {
              _showSnack('اكتب ما الذي تمت صيانته.', isError: true);
              return;
            }
            if (amount == null || amount <= 0) {
              _showSnack('أدخل مبلغاً صحيحاً أكبر من صفر.', isError: true);
              return;
            }
            if (editingId == null) {
              final exp = MaintenanceExpense(
                id: 'EXP-${DateTime.now().microsecondsSinceEpoch}',
                itemName: title,
                notes: notesCtrl.text.trim(),
                performedBy: performerCtrl.text.trim(),
                amount: amount,
                monthKey: formMonth,
                createdAt: formatFullTimestamp(DateTime.now()),
                replacedPartsImages: List<String>.from(formReplacedPartsImages),
                maintenanceInvoiceImages:
                    List<String>.from(formMaintenanceInvoiceImages),
              );
              _store.maintenanceExpenses.insert(0, exp);
              _addLog(
                category: 'general',
                monthKey: formMonth,
                title: 'إضافة مصروف صيانة (${exp.id})',
                details:
                    'تمت إضافة صيانة "${exp.itemName}" بمبلغ ${exp.amount.toStringAsFixed(2)} ر.ي لشهر ${exp.monthKey}.',
                actor: 'المسؤول',
              );
              _showSnack('تمت إضافة مصروف الصيانة.');
            } else {
              final idx =
                  _store.maintenanceExpenses.indexWhere((e) => e.id == editingId);
              if (idx >= 0) {
                final e = _store.maintenanceExpenses[idx];
                e.itemName = title;
                e.notes = notesCtrl.text.trim();
                e.performedBy = performerCtrl.text.trim();
                e.amount = amount;
                e.monthKey = formMonth;
                e.replacedPartsImages =
                    List<String>.from(formReplacedPartsImages);
                e.maintenanceInvoiceImages =
                    List<String>.from(formMaintenanceInvoiceImages);
                _addLog(
                  category: 'general',
                  monthKey: formMonth,
                  title: 'تعديل مصروف صيانة (${e.id})',
                  details:
                      'تم تعديل صيانة "${e.itemName}" إلى مبلغ ${e.amount.toStringAsFixed(2)} ر.ي لشهر ${e.monthKey}.',
                  actor: 'المسؤول',
                );
                _showSnack('تم حفظ التعديل.');
              }
            }
            resetForm();
            showForm = false;
            await _saveStore();
            setLocal(() {});
          }

          Future<void> deleteExpense(MaintenanceExpense e) async {
            final ok = await showDialog<bool>(
              context: ctx,
              builder: (c2) => AlertDialog(
                title: const Text('حذف مصروف الصيانة'),
                content: Text(
                    'هل تريد حذف "${e.itemName}" بمبلغ ${e.amount.toStringAsFixed(2)} ر.ي؟'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(c2, false),
                    child: const Text('إلغاء'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(c2, true),
                    child: const Text('حذف'),
                  ),
                ],
              ),
            );
            if (ok != true) return;
            _store.maintenanceExpenses.removeWhere((x) => x.id == e.id);
            if (editingId == e.id) resetForm();
            _addLog(
              category: 'general',
              monthKey: e.monthKey,
              title: 'حذف مصروف صيانة (${e.id})',
              details:
                  'تم حذف صيانة "${e.itemName}" بمبلغ ${e.amount.toStringAsFixed(2)} ر.ي.',
              actor: 'المسؤول',
            );
            await _saveStore();
            setLocal(() {});
          }

          const edge = Color(0x5582B1FF);
          final allMonths = ['جميع الشهور', ...monthsList.reversed];
          Widget statTile(String label, String value, IconData icon, Color c) => Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                        colors: [Color(0xFF16275A), Color(0xFF0E1C45)],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: edge),
                  ),
                  child: Column(children: [
                    Row(children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: c.withOpacity(.18),
                          boxShadow: [BoxShadow(color: c.withOpacity(.35), blurRadius: 12)],
                        ),
                        child: Icon(icon, color: c, size: 20),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: FittedBox(
                          alignment: AlignmentDirectional.centerEnd,
                          fit: BoxFit.scaleDown,
                          child: Text(value,
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 6),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(label,
                          style: const TextStyle(
                              color: Color(0xFFD6E2FF), fontSize: 12.5, fontWeight: FontWeight.w700)),
                    ),
                  ]),
                ),
              );
          Widget thumb(MaintenanceExpense e) {
            final imgs = [...e.maintenanceInvoiceImages, ...e.replacedPartsImages];
            final path = imgs.firstWhere((p) => p.trim().isNotEmpty && File(p).existsSync(),
                orElse: () => '');
            return Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                    colors: [Color(0xFF2B4FC9), Color(0xFF1A2E7A)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight),
                borderRadius: BorderRadius.circular(16),
                boxShadow: const [BoxShadow(color: Color(0x553D7BFF), blurRadius: 14)],
              ),
              clipBehavior: Clip.antiAlias,
              child: path.isEmpty
                  ? const Icon(Icons.build_rounded, color: Color(0xFF8EC5FF), size: 30)
                  : Image.file(File(path),
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) =>
                          const Icon(Icons.build_rounded, color: Color(0xFF8EC5FF), size: 30)),
            );
          }

          Future<void> details(MaintenanceExpense e) async {
            await showModalBottomSheet<void>(
              context: ctx,
              isScrollControlled: true,
              backgroundColor: const Color(0xFF0B1A3A),
              shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
              builder: (c) => SafeArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(e.itemName,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 4),
                      Text('${e.amount.toStringAsFixed(2)} ر.ي • ${e.monthKey}',
                          style: const TextStyle(color: Color(0xFF90CAF9), fontWeight: FontWeight.w800)),
                      if (e.performedBy.isNotEmpty)
                        Text('المنفّذ: ${e.performedBy}',
                            style: const TextStyle(color: Color(0xFFB9C8EE))),
                      Text(e.createdAt, style: const TextStyle(color: Color(0xFFB9C8EE), fontSize: 12)),
                      if (e.notes.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(e.notes, style: const TextStyle(color: Colors.white, height: 1.5)),
                      ],
                      const SizedBox(height: 10),
                      Wrap(spacing: 6, runSpacing: 6, children: [
                        for (var i = 0; i < e.replacedPartsImages.length; i++)
                          ActionChip(
                            avatar: const Icon(Icons.image, size: 15),
                            label: Text('قطعة ${i + 1}'),
                            onPressed: () => _openFullImagePreview(
                                'صورة قطعة مستبدلة (${i + 1}) — ${e.itemName}', e.replacedPartsImages[i]),
                          ),
                        for (var i = 0; i < e.maintenanceInvoiceImages.length; i++)
                          ActionChip(
                            avatar: const Icon(Icons.receipt_long, size: 15),
                            label: Text('فاتورة ${i + 1}'),
                            onPressed: () => _openFullImagePreview(
                                'صورة فاتورة صيانة (${i + 1}) — ${e.itemName}',
                                e.maintenanceInvoiceImages[i]),
                          ),
                      ]),
                      const SizedBox(height: 12),
                      Row(children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () {
                              Navigator.pop(c);
                              setLocal(() {
                                editingId = e.id;
                                showForm = true;
                                titleCtrl.text = e.itemName;
                                amountCtrl.text = e.amount.toString();
                                notesCtrl.text = e.notes;
                                performerCtrl.text = e.performedBy;
                                formReplacedPartsImages = List<String>.from(e.replacedPartsImages);
                                formMaintenanceInvoiceImages =
                                    List<String>.from(e.maintenanceInvoiceImages);
                                formMonth = monthsList.contains(e.monthKey) ? e.monthKey : formMonth;
                              });
                            },
                            icon: const Icon(Icons.edit),
                            label: const Text('تعديل'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFFFF8A80)),
                          onPressed: () {
                            Navigator.pop(c);
                            deleteExpense(e);
                          },
                          icon: const Icon(Icons.delete_outline),
                          label: const Text('حذف'),
                        ),
                      ]),
                    ],
                  ),
                ),
              ),
            );
          }

          Widget card(MaintenanceExpense e) {
            final imgCount = e.replacedPartsImages.length + e.maintenanceInvoiceImages.length;
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(22),
                  onTap: () => details(e),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                          colors: [Color(0xFF1A2C63), Color(0xFF0F1D47)],
                          begin: Alignment.topRight,
                          end: Alignment.bottomLeft),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: edge),
                    ),
                    child: Row(children: [
                      thumb(e),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(e.itemName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15)),
                          const SizedBox(height: 3),
                          Text('${e.amount.toStringAsFixed(2)} ر.ي',
                              style: const TextStyle(
                                  color: Color(0xFF90CAF9), fontWeight: FontWeight.w900, fontSize: 16)),
                          if (imgCount > 0)
                            Container(
                              margin: const EdgeInsets.only(top: 4),
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0x3364B5F6),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: const Color(0xAA64B5F6)),
                              ),
                              child: Text('📷 مرفق صور ($imgCount)',
                                  style: const TextStyle(color: Color(0xFF90CAF9), fontSize: 11.5)),
                            ),
                        ]),
                      ),
                      Container(width: 1, height: 54, color: edge, margin: const EdgeInsets.symmetric(horizontal: 8)),
                      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          const Icon(Icons.calendar_month_outlined, size: 14, color: Color(0xFFB9C8EE)),
                          const SizedBox(width: 3),
                          Text(e.monthKey,
                              style: const TextStyle(color: Color(0xFFD6E2FF), fontSize: 11.5)),
                        ]),
                        if (e.performedBy.isNotEmpty)
                          Row(children: [
                            const Icon(Icons.person_outline, size: 14, color: Color(0xFFB9C8EE)),
                            const SizedBox(width: 3),
                            Text(e.performedBy,
                                style: const TextStyle(color: Color(0xFFD6E2FF), fontSize: 11.5)),
                          ]),
                      ]),
                      const Icon(Icons.chevron_left, color: Color(0xFFB9C8EE)),
                    ]),
                  ),
                ),
              ),
            );
          }

          return Dialog.fullscreen(
            backgroundColor: const Color(0xFF071634),
            child: SafeArea(
              child: Column(children: [
                DawadiyaHeader(
                  title: 'مصروفات الصيانة',
                  subtitle: 'المصروفات وصور القطع والفواتير',
                  onBack: () => Navigator.pop(ctx),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
                    children: [
                      Row(children: [
                        statTile(filterMonth == 'جميع الشهور' ? 'إجمالي الكل' : 'مصروفات $filterMonth',
                            filteredTotal.toStringAsFixed(0), Icons.payments_rounded, const Color(0xFF64B5F6)),
                        const SizedBox(width: 8),
                        statTile('عدد العمليات', '${filtered.length}', Icons.receipt_long_rounded,
                            const Color(0xFFFFA726)),
                        const SizedBox(width: 8),
                        statTile('إجمالي المشروع', allTotal.toStringAsFixed(0), Icons.account_balance_rounded,
                            const Color(0xFFAB8CFF)),
                      ]),
                      const SizedBox(height: 12),
                      // زر الإضافة الكبير
                      DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(30),
                          gradient: const LinearGradient(colors: [Color(0xFF1E88E5), Color(0xFF3D5AFE)]),
                          boxShadow: const [BoxShadow(color: Color(0x663D7BFF), blurRadius: 16)],
                        ),
                        child: TextButton.icon(
                          style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              foregroundColor: Colors.white),
                          onPressed: () => setLocal(() {
                            if (showForm) resetForm();
                            showForm = !showForm;
                          }),
                          icon: Icon(showForm ? Icons.close : Icons.add, size: 26),
                          label: Text(showForm ? 'إخفاء النموذج' : 'إضافة مصروف',
                              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                        ),
                      ),
                      if (showForm) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: DawadiyaColors.tint(Colors.white),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(editingId == null ? 'مصروف جديد' : 'تعديل المصروف',
                                  style: TextStyle(fontWeight: FontWeight.w900, color: DawadiyaColors.text)),
                              const SizedBox(height: 8),
                    TextField(
                      controller: titleCtrl,
                      decoration: const InputDecoration(
                        labelText:
                            'ما الذي تمت صيانته؟ (مثال: مضخة، عداد، خط مياه)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: amountCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'المبلغ (ر.ي)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      value: formMonth,
                      decoration: const InputDecoration(
                        labelText: 'الشهر المحاسبي',
                        border: OutlineInputBorder(),
                      ),
                      items: monthsList
                          .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setLocal(() => formMonth = v);
                      },
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: performerCtrl,
                      decoration: const InputDecoration(
                        labelText: 'اسم من نفّذ الصيانة (اختياري)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: notesCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'ملاحظات / تفاصيل (اختياري)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'صور القطع المستبدلة / الصيانة:',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final p = await _pickImagePath(fromCamera: false);
                              if (p != null && p.isNotEmpty) {
                                setLocal(() => formReplacedPartsImages.add(p));
                              }
                            },
                            icon: const Icon(Icons.hardware_outlined, size: 17),
                            label: const Text('إضافة صورة قطعة'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: () async {
                            final p = await _pickImagePath(fromCamera: true);
                            if (p != null && p.isNotEmpty) {
                              setLocal(() => formReplacedPartsImages.add(p));
                            }
                          },
                          icon: const Icon(Icons.photo_camera_outlined, size: 17),
                          label: const Text('تصوير'),
                        ),
                      ],
                    ),
                    _buildImageStrip(
                      label: 'صور القطع المستبدلة',
                      imagePaths: formReplacedPartsImages,
                      onRemove: (idx) =>
                          setLocal(() => formReplacedPartsImages.removeAt(idx)),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'صور فواتير الصيانة:',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final p = await _pickImagePath(fromCamera: false);
                              if (p != null && p.isNotEmpty) {
                                setLocal(
                                    () => formMaintenanceInvoiceImages.add(p));
                              }
                            },
                            icon: const Icon(Icons.receipt_long_outlined, size: 17),
                            label: const Text('إضافة صورة فاتورة'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: () async {
                            final p = await _pickImagePath(fromCamera: true);
                            if (p != null && p.isNotEmpty) {
                              setLocal(
                                  () => formMaintenanceInvoiceImages.add(p));
                            }
                          },
                          icon: const Icon(Icons.photo_camera_outlined, size: 17),
                          label: const Text('تصوير'),
                        ),
                      ],
                    ),
                    _buildImageStrip(
                      label: 'صور فواتير الصيانة',
                      imagePaths: formMaintenanceInvoiceImages,
                      onRemove: (idx) => setLocal(
                          () => formMaintenanceInvoiceImages.removeAt(idx)),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: saveExpense,
                            icon: Icon(
                                editingId == null ? Icons.add : Icons.save),
                            label: Text(editingId == null
                                ? 'إضافة المصروف'
                                : 'حفظ التعديل'),
                          ),
                        ),
                        if (editingId != null) ...[
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: () => setLocal(resetForm),
                            child: const Text('إلغاء'),
                          ),
                        ],
                      ],
                    ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 40,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            for (final m in allMonths)
                              Padding(
                                padding: const EdgeInsetsDirectional.only(end: 6),
                                child: ChoiceChip(
                                  label: Text(m),
                                  selected: filterMonth == m,
                                  onSelected: (_) => setLocal(() => filterMonth = m),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (filtered.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text('ما فيه مصروفات في هذي الفترة.',
                              textAlign: TextAlign.center, style: TextStyle(color: Colors.white)),
                        )
                      else
                        for (final e in filtered.reversed) card(e),
                      const SizedBox(height: 8),
                      _financeSummaryCard(filterMonth == 'جميع الشهور' ? null : filterMonth),
                      Container(
                        margin: const EdgeInsets.only(top: 10),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0x2264B5F6),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: edge),
                        ),
                        child: const Row(children: [
                          Text('💡', style: TextStyle(fontSize: 22)),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text('تقدر ترفق صور الفاتورة والقطعة المستبدلة مع كل مصروف.',
                                style: TextStyle(color: Color(0xFFD6E2FF), fontSize: 13)),
                          ),
                        ]),
                      ),
                    ],
                  ),
                ),
              ]),
            ),
          );
        },
      ),
    );
  }
}
