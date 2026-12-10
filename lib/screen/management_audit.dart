// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../main.dart';

extension _ManagementAuditPart on _DawadiyaControllerScreenState {
  Widget _buildAdminManagementCard(SessionInfo session) {
    final unitPriceCtrl =
        TextEditingController(text: _store.defaultUnitPrice.toString());
    final kuraimiCtrl = TextEditingController(text: _store.kuraimiAccount);
    final jaibCtrl = TextEditingController(text: _store.jaibWalletAccount);
    final customPayCtrl =
        TextEditingController(text: _store.customPaymentAccount);

    final adminEmailCtrl = TextEditingController(text: _store.adminEmail);
    final adminPassCtrl = TextEditingController();

    final empNameCtrl = TextEditingController();
    final empNumCtrl = TextEditingController();
    final empUserCtrl = TextEditingController();
    final empPassCtrl = TextEditingController();

    final phoneCtrl =
        TextEditingController(text: _store.supportConfig.supportPhone);
    final waCtrl =
        TextEditingController(text: _store.supportConfig.whatsappNumber);
    final providerCtrl =
        TextEditingController(text: _store.supportConfig.aiProvider);
    bool aiEnabled = _store.supportConfig.aiEnabled;

    return StatefulBuilder(
      builder: (ctx, setLocal) => Card(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'قائمة المسؤول — الأسعار وحسابات الدفع للعميل',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: unitPriceCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'سعر الوحدة الواحدة (ر.ي) — يُطبق على العدادات',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: kuraimiCtrl,
                decoration: const InputDecoration(
                  labelText: 'حساب بنك الكريمي (يُعرض للعميل للدفع)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: jaibCtrl,
                decoration: const InputDecoration(
                  labelText: 'حساب محفظة جيب (يُعرض للعميل للدفع)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: customPayCtrl,
                decoration: const InputDecoration(
                  labelText: 'حساب آخر للدفع يوضحه المسؤول ويظهر للعميل',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: () async {
                  final parsed = double.tryParse(unitPriceCtrl.text.trim());
                  if (parsed == null || parsed <= 0) {
                    _showSnack('أدخل سعر وحدات صحيحاً أكبر من صفر.',
                        isError: true);
                    return;
                  }
                  _store.defaultUnitPrice = parsed;
    _sync?.send('set_unit_price', {'price': parsed});
                  for (final m in _store.meters) {
                    m.tariffPerUnit = parsed;
                  }
                  _store.kuraimiAccount = kuraimiCtrl.text.trim();
                  _store.jaibWalletAccount = jaibCtrl.text.trim();
                  _store.customPaymentAccount = customPayCtrl.text.trim();
                  _addLog(
                    category: 'general',
                    monthKey: _revenueSpecificMonth,
                    title: 'تحديث سعر الوحدات وحسابات الدفع — المسؤول',
                    details:
                        'تم تعيين سعر الوحدة: ${parsed.toStringAsFixed(2)} ر.ي وتحديث حسابات الدفع للعملاء.',
                    actor: 'المسؤول',
                  );
                  await _saveStore();
                  _showSnack(
                      'تم حفظ سعر الوحدات وتطبيقه على العدادات وحفظ حسابات الدفع.');
                },
                child: const Text('حفظ وتطبيق السعر وحسابات الدفع'),
              ),
              const Divider(height: 28),
              const Text(
                'إعدادات حساب المسؤول (البريد الإلكتروني وكلمة المرور)',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: adminEmailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'البريد الإلكتروني الخاص بالمسؤول',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: adminPassCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'كلمة المرور الجديدة الخاصة بالمسؤول',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  final newEmail = adminEmailCtrl.text.trim();
                  final newPass = adminPassCtrl.text.trim();
                  if (newEmail.isEmpty && newPass.isEmpty) {
                    _showSnack(
                        'أدخل بريداً إلكترونياً أو كلمة مرور جديدة للمسؤول.',
                        isError: true);
                    return;
                  }
                  if (newEmail.isNotEmpty) {
                    _store.adminEmail = newEmail;
                  }
                  if (newPass.isNotEmpty) {
                    _store.adminPassword =
                        PasswordSecurityUtil.hashPassword(newPass);
                  }
                  adminPassCtrl.clear();
                  _addLog(
                    category: 'password',
                    monthKey: _revenueSpecificMonth,
                    title: 'تحديث بيانات حساب المسؤول',
                    details:
                        'تم تحديث بيانات حساب المسؤول${newEmail.isNotEmpty ? ' (البريد: $newEmail)' : ''}${newPass.isNotEmpty ? ' وكلمة المرور' : ''}.',
                    actor: 'المسؤول',
                  );
                  await _saveStore();
                  _showSnack('تم تحديث بيانات حساب المسؤول وحفظها.');
                },
                icon: const Icon(Icons.admin_panel_settings_outlined),
                label: const Text('حفظ بيانات المسؤول'),
              ),
              const Divider(height: 28),
              Text(
                'إدارة الموظفين (العدد الحالي: ${_store.staffAccounts.length})',
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: empNameCtrl,
                decoration: const InputDecoration(
                  labelText: 'اسم الموظف',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: empNumCtrl,
                decoration: const InputDecoration(
                  labelText: 'رقم الموظف',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: empUserCtrl,
                decoration: const InputDecoration(
                  labelText: 'الاسم المستخدم الخاص بالموظف',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: empPassCtrl,
                decoration: const InputDecoration(
                  labelText: 'كلمة المرور',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: () async {
                  final name = empNameCtrl.text.trim();
                  final empNo = empNumCtrl.text.trim();
                  final u = empUserCtrl.text.trim();
                  final p = empPassCtrl.text.trim();

                  if (name.isEmpty ||
                      empNo.isEmpty ||
                      !isValidMultilingualUsername(u) ||
                      p.isEmpty) {
                    _showSnack(
                      'أدخل اسم الموظف، رقم الموظف، اسم مستخدم صالح (عربي/إنجليزي/أرقام)، وكلمة المرور.',
                      isError: true,
                    );
                    return;
                  }

                  _store.staffAccounts.add(
                    StaffAccount(
                      name: name,
                      employeeNumber: empNo,
                      username: u,
                      password: PasswordSecurityUtil.hashPassword(p),
                      canManageMeters: false,
                      canRecordPayments: true,
                      canViewArchive: true,
                    ),
                  );
                  _addLog(
                    category: 'general',
                    monthKey: _selectedMonthFilter,
                    title: 'إضافة موظف — ${_actorLabel(session)}',
                    details:
                        'تمت إضافة الموظف: $name (رقم الموظف: $empNo | اسم المستخدم: $u) بصلاحية إضافة قراءة جديدة وتسديد فقط.',
                    actor: _actorLabel(session),
                  );
                  empNameCtrl.clear();
                  empNumCtrl.clear();
                  empUserCtrl.clear();
                  empPassCtrl.clear();
                  await _saveStore();
                  setLocal(() {});
                  _showSnack(
                      'تمت إضافة الموظف وحفظ بياناته فوراً في المخزن المحلي.');
                },
                icon: const Icon(Icons.person_add),
                label: const Text('إضافة موظف'),
              ),
              const SizedBox(height: 12),
              if (_store.staffAccounts.isEmpty)
                Text(
                  'لا يوجد موظفون مضافون حالياً.',
                  style: TextStyle(fontSize: 13, color: DawadiyaColors.muted),
                )
              else
                ...List.generate(_store.staffAccounts.length, (idx) {
                  final st = _store.staffAccounts[idx];
                  return Card(
                    color: DawadiyaColors.tint(const Color(0xFFF7FAFD)),
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      title: Text('${st.name} (رقم: ${st.employeeNumber})'),
                      subtitle: Text('اسم المستخدم: ${st.username}'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'تغيير كلمة مرور الموظف',
                            icon: const Icon(Icons.key),
                            onPressed: () async {
                              final newPass = await _promptNewPassword(
                                  '${st.name} (${st.username})');
                              if (newPass != null && newPass.isNotEmpty) {
                                st.password =
                                    PasswordSecurityUtil.hashPassword(newPass);
                                _addLog(
                                  category: 'password',
                                  monthKey: _selectedMonthFilter,
                                  title: 'تغيير كلمة مرور موظف — المسؤول',
                                  details:
                                      'تم تغيير كلمة مرور الموظف (${st.name} / ${st.username}) وتحديثها فوراً.',
                                  actor: 'المسؤول',
                                );
                                await _saveStore();
                                setLocal(() {});
                                _showSnack(
                                    'تم تحديث كلمة مرور الموظف وحفظها فوراً.');
                              }
                            },
                          ),
                          IconButton(
                            tooltip: 'حذف موظف',
                            icon: const Icon(Icons.delete_outline,
                                color: Color(0xFFB3261E)),
                            onPressed: () async {
                              final removed =
                                  _store.staffAccounts.removeAt(idx);
                              _addLog(
                                category: 'general',
                                monthKey: _selectedMonthFilter,
                                title: 'حذف موظف — المسؤول',
                                details:
                                    'تم حذف الموظف (${removed.name} / ${removed.username}) من المخزن المحلي.',
                                actor: 'المسؤول',
                              );
                              await _saveStore();
                              setLocal(() {});
                              _showSnack('تم حذف الموظف.');
                            },
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              const Divider(height: 28),
              const Text(
                'إعدادات الدعم الفني وواتساب التطبيق (خاص بالمسؤول)',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: phoneCtrl,
                decoration: const InputDecoration(
                  labelText: 'رقم الدعم الفني',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: waCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'رقم واتساب الخاص بالتطبيق',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: providerCtrl,
                decoration: const InputDecoration(
                  labelText: 'معيار / مزوّد الرد الذكي (AI / Webhook)',
                  border: OutlineInputBorder(),
                ),
              ),
              SwitchListTile(
                value: aiEnabled,
                onChanged: (v) => setLocal(() => aiEnabled = v),
                contentPadding: EdgeInsets.zero,
                title: const Text(
                    'تفعيل معيار الرد الذكي للاستعلام عن الفواتير عبر الجوال'),
              ),
              OutlinedButton(
                onPressed: () async {
                  _store.supportConfig = SupportAndAiConfig(
                    supportPhone: phoneCtrl.text.trim(),
                    whatsappNumber: waCtrl.text.trim(),
                    aiEnabled: aiEnabled,
                    aiProvider: providerCtrl.text.trim().isEmpty
                        ? 'webhook_ai'
                        : providerCtrl.text.trim(),
                  );
                  await _saveStore();
                  _showSnack('تم حفظ إعدادات الدعم الفني والواتساب.');
                },
                child: const Text('حفظ إعدادات الدعم الفني'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  IconData _auditIcon(AuditLogEntry e) {
    switch (e.category) {
      case 'meter_add':
        return Icons.add_circle_outline;
      case 'meter_archive':
        return Icons.archive_outlined;
      case 'password':
        return Icons.key;
      case 'payment':
        return Icons.payments_outlined;
      case 'wallet_recharge':
        return Icons.account_balance_wallet_outlined;
      case 'meter_edit':
        return Icons.speed;
      case 'meter_replace':
        return Icons.swap_horizontal_circle_outlined;
      case 'admin_ops':
        return Icons.admin_panel_settings_outlined;
      default:
        return Icons.history;
    }
  }

  Widget _buildAuditTab() {
    final monthsList = _collectKnownMonths();
    if (_auditMonthFilter != 'الكل' && !monthsList.contains(_auditMonthFilter)) {
      _auditMonthFilter = 'الكل';
    }
    if (!_auditSections.containsKey(_auditSectionFilter)) {
      _auditSectionFilter = 'الكل';
    }
    final monthScoped = _store.logs
        .where((e) => _auditMonthFilter == 'الكل' || e.monthKey == _auditMonthFilter)
        // دخول وخروج المسؤول لا يظهران في الرقابة (مكانهما الجلسات)
        .where((e) => !(e.title.startsWith('تسجيل دخول المسؤول') ||
            e.title.startsWith('تسجيل خروج المسؤول')))
        // تغيير المسؤول أو المالك لكلمة مروره ما يظهر هنا
        .where((e) => !_isAdminOwnPasswordLog(e))
        // تحركات المالك ما تظهر للمسؤولين
        .where((e) => (_session?.isOwner ?? false) || !_isOwnerTrace(e.actor, e.title))
        .toList();
    final displayed =
        monthScoped.where(_auditSections[_auditSectionFilter]!).toList();
    final added = monthScoped.where((e) => e.category == 'meter_add').length;
    final archived = monthScoped.where((e) => e.category == 'meter_archive').length;
    final passwords = monthScoped.where((e) => e.category == 'password').length;
    final monthLabel =
        _auditMonthFilter == 'الكل' ? 'جميع الشهور' : _auditMonthFilter;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          children: [
            Icon(Icons.policy, color: DawadiyaColors.blue),
            SizedBox(width: 6),
            Text('سجل الرقابة',
                style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    color: DawadiyaColors.text)),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _filterPill(
                icon: Icons.calendar_month,
                label: monthLabel,
                onTap: () async {
                  final v = await _pickFromList('الشهر والسنوات',
                      ['جميع الشهور', ...monthsList], monthLabel);
                  if (v != null) {
                    setState(() =>
                        _auditMonthFilter = v == 'جميع الشهور' ? 'الكل' : v);
                  }
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _filterPill(
                icon: Icons.sell_outlined,
                label: _auditSectionFilter,
                onTap: () async {
                  final v = await _pickFromList(
                      'القسم', _auditSections.keys.toList(), _auditSectionFilter);
                  if (v != null) setState(() => _auditSectionFilter = v);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _revStat(Icons.fact_check, 'عدد العمليات ($monthLabel)',
            '${monthScoped.length}', DawadiyaColors.blue),
        _revStat(Icons.add_circle, 'عدادات مسجّلة', '$added', DawadiyaColors.blue),
        _revStat(Icons.archive, 'عدادات مؤرشفة', '$archived', DawadiyaColors.danger,
            danger: archived > 0),
        _revStat(Icons.key, 'تعديلات كلمات المرور', '$passwords', DawadiyaColors.deep),
        const Divider(height: 22),
        if (displayed.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('لا توجد سجلات مطابقة.')),
          )
        else
          ...displayed.take(300).map(
                (item) => GlassCard(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CircleAvatar(
                        radius: 20,
                        backgroundColor: DawadiyaColors.ice,
                        child: Icon(_auditIcon(item),
                            color: DawadiyaColors.blue, size: 20),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(item.title,
                                style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: DawadiyaColors.text)),
                            Text('${item.actor} • ${item.timestamp}',
                                style: TextStyle(
                                    fontSize: 12, color: DawadiyaColors.muted)),
                            const SizedBox(height: 4),
                            Text(item.details,
                                style: const TextStyle(fontSize: 13)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
      ],
    );
  }
}
