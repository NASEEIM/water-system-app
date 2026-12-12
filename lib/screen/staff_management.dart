// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../main.dart';

extension _StaffManagementPart on _DawadiyaControllerScreenState {
  // ---------------- الموظفين ----------------
  Future<void> _openStaffManagementPage({bool addOnly = false}) {
    final nameCtrl = TextEditingController();
    final userCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final empCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    return _pushThemedPage('الموظفين', 'إضافة موظف وتعديل البيانات', (setLocal) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('إضافة موظف',
                    style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 16,
                        color: DawadiyaColors.text)),
                const SizedBox(height: 10),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                      labelText: 'اسم الموظف', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: userCtrl,
                  decoration: const InputDecoration(
                      labelText: 'اسم المستخدم', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: passCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                      labelText: 'كلمة المرور',
                      helperText: '8 أحرف على الأقل مع حروف وأرقام',
                      border: OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: empCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                      labelText: 'رقم الموظف', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                      labelText: 'رقم الجوال (يظهر في الفواتير التي يقرأها)',
                      border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () async {
                    final err = _validateStaffInput(
                        name: nameCtrl.text,
                        username: userCtrl.text,
                        password: passCtrl.text,
                        empNo: empCtrl.text);
                    if (err != null) {
                      _showSnack(err, isError: true);
                      return;
                    }
                    final st = StaffAccount(
                      name: nameCtrl.text.trim(),
                      employeeNumber: empCtrl.text.trim(),
                      username: userCtrl.text.trim(),
                      password: PasswordSecurityUtil.hashPassword(passCtrl.text.trim()),
                      phone: phoneCtrl.text.trim(),
                    );
                    _store.staffAccounts.add(st);
                    _addLog(
                      category: 'admin_ops',
                      monthKey: _selectedMonthFilter,
                      title: 'إضافة موظف — ${st.name}',
                      details: 'تمت إضافة الموظف ${st.name} (اسم المستخدم: ${st.username}، رقم: ${st.employeeNumber}).',
                      actor: 'المسؤول',
                    );
                    await _saveStore();
                    for (final c in [nameCtrl, userCtrl, passCtrl, empCtrl, phoneCtrl]) {
                      c.clear();
                    }
                    setLocal(() {});
                    if (mounted) setState(() {});
                    _showSnack('تمت إضافة الموظف.');
                    if (addOnly && mounted) Navigator.of(context).pop();
                  },
                  icon: const Icon(Icons.person_add),
                  label: const Text('إضافة موظف'),
                ),
              ],
            ),
          ),
          if (!addOnly)
          SettingsTile(
            icon: Icons.manage_accounts,
            title: 'تعديل بيانات الموظفين',
            subtitle: '${_store.staffAccounts.where((x) => !x.isDismissed).length} موظف'
                '${_store.staffAccounts.any((x) => x.isDismissed) ? ' • المُقالون: ${_store.staffAccounts.where((x) => x.isDismissed).length}' : ''}',
            onTap: () async {
              await _openStaffEditList();
              setLocal(() {});
            },
          ),
        ],
      );
    });
  }

  String? _validateStaffInput({
    required String name,
    required String username,
    required String password,
    required String empNo,
    StaffAccount? editing,
    bool passwordOptional = false,
  }) {
    if (name.trim().isEmpty) return 'اسم الموظف مطلوب.';
    if (!isValidMultilingualUsername(username)) {
      return 'اسم المستخدم غير صالح (بدون مسافات، حتى 64 حرفاً).';
    }
    final u = username.trim().toLowerCase();
    final taken = _store.staffAccounts.any(
            (a) => a != editing && a.username.trim().toLowerCase() == u) ||
        _store.adminUsername.trim().toLowerCase() == u;
    if (taken) return 'اسم المستخدم مستخدم مسبقاً.';
    if (!(passwordOptional && password.trim().isEmpty) &&
        !isStrongPassword(password.trim())) {
      return 'كلمة المرور ضعيفة: 8 أحرف على الأقل مع حروف وأرقام.';
    }
    if (empNo.trim().isNotEmpty &&
        _store.staffAccounts.any(
            (a) => a != editing && a.employeeNumber.trim() == empNo.trim())) {
      return 'رقم الموظف مستخدم مسبقاً.';
    }
    return null;
  }

  Future<void> _openStaffEditList() {
    return _pushThemedPage('تعديل بيانات الموظفين', 'اضغط على الموظف للتعديل', (setLocal) {
      if (_store.staffAccounts.isEmpty) {
        return const Center(
            child: Text('لا يوجد موظفون بعد',
                style: TextStyle(color: Colors.white, fontSize: 15)));
      }
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          for (final st in _store.staffAccounts.where((x) => !x.isDismissed))
            GlassCard(
              accent: st.isActive ? DawadiyaColors.success : DawadiyaColors.danger,
              onTap: () async {
                await _editStaffDialog(st);
                setLocal(() {});
              },
              child: Row(
                children: [
                  CircleAvatar(
                    backgroundColor: DawadiyaColors.ice,
                    child: Icon(st.isActive ? Icons.person : Icons.person_off,
                        color: DawadiyaColors.blue),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(st.name,
                            style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: DawadiyaColors.text)),
                        Text('${st.username} • رقم ${st.employeeNumber.isEmpty ? '-' : st.employeeNumber}',
                            style: const TextStyle(fontSize: 13)),
                      ],
                    ),
                  ),
                  Text(st.isActive ? 'نشط' : 'موقوف',
                      style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: st.isActive
                              ? DawadiyaColors.success
                              : DawadiyaColors.danger)),
                ],
              ),
            ),
          _dismissedSection(
            'الموظفون المُقالون',
            [
              for (final st in _store.staffAccounts.where((x) => x.isDismissed))
                (kind: 'staff', username: st.username, name: st.name,
                 at: st.dismissedAt, by: st.dismissedBy)
            ],
            canRestore: _session?.role == UserRoleType.admin,
            onChanged: () => setLocal(() {}),
          ),
        ],
      );
    });
  }

  Future<void> _editStaffDialog(StaffAccount st) async {
    final nameCtrl = TextEditingController(text: st.name);
    final userCtrl = TextEditingController(text: st.username);
    final passCtrl = TextEditingController();
    final empCtrl = TextEditingController(text: st.employeeNumber);
    final phoneCtrl = TextEditingController(text: st.phone);
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('تعديل بيانات ${st.name}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                      labelText: 'اسم الموظف', border: OutlineInputBorder())),
              const SizedBox(height: 8),
              TextField(
                  controller: userCtrl,
                  decoration: const InputDecoration(
                      labelText: 'اسم المستخدم', border: OutlineInputBorder())),
              const SizedBox(height: 8),
              TextField(
                  controller: passCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                      labelText: 'كلمة مرور جديدة (اتركها فارغة لعدم التغيير)',
                      border: OutlineInputBorder())),
              const SizedBox(height: 8),
              TextField(
                  controller: empCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                      labelText: 'رقم الموظف', border: OutlineInputBorder())),
              const SizedBox(height: 8),
              TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                      labelText: 'رقم الجوال', border: OutlineInputBorder())),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.pop(ctx, 'toggle'),
                      icon: Icon(st.isActive ? Icons.pause_circle : Icons.play_circle),
                      label: Text(st.isActive ? 'إيقاف الحساب' : 'تفعيل الحساب'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: DawadiyaColors.danger,
                        side: const BorderSide(color: DawadiyaColors.danger),
                      ),
                      onPressed: () => Navigator.pop(ctx, 'delete'),
                      icon: const Icon(Icons.person_remove),
                      label: const Text('إقالة'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, 'save'),
              child: const Text('حفظ التعديلات')),
        ],
      ),
    );
    if (action == null) return;
    if (action == 'toggle') {
      st.isActive = !st.isActive;
      _addLog(
        category: 'admin_ops',
        monthKey: _selectedMonthFilter,
        title: '${st.isActive ? 'تفعيل' : 'إيقاف'} حساب موظف — ${st.name}',
        details: 'تم ${st.isActive ? 'تفعيل' : 'إيقاف'} حساب الموظف ${st.name} (${st.username}).',
        actor: 'المسؤول',
      );
      await _saveStore();
      if (mounted) setState(() {});
      _showSnack(st.isActive ? 'تم تفعيل الحساب.' : 'تم إيقاف الحساب.');
      return;
    }
    if (action == 'delete') {
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('إقالة الموظف'),
          content: Text('ينتقل ${st.name} لأرشيف «المُقالون» ويطلع من التطبيق فوراً. '
              'اسمه يبقى في فواتير الأشهر اللي قرأها وفي السجل، وتقدر ترجّعه.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(
                style: FilledButton.styleFrom(backgroundColor: DawadiyaColors.danger),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('إقالة')),
          ],
        ),
      );
      if (ok != true) return;
      if (await _setDismissed('staff', st.username, st.name, true)) {
        _showSnack('تمت إقالة ${st.name}.');
      }
      return;
    }
    // حفظ
    final err = _validateStaffInput(
      name: nameCtrl.text,
      username: userCtrl.text,
      password: passCtrl.text,
      empNo: empCtrl.text,
      editing: st,
      passwordOptional: true,
    );
    if (err != null) {
      _showSnack(err, isError: true);
      return;
    }
    final oldUser = st.username;
    st.name = nameCtrl.text.trim();
    st.username = userCtrl.text.trim();
    st.employeeNumber = empCtrl.text.trim();
    st.phone = phoneCtrl.text.trim();
    final passChanged = passCtrl.text.trim().isNotEmpty;
    if (passChanged) {
      st.password = PasswordSecurityUtil.hashPassword(passCtrl.text.trim());
    }
    _addLog(
      category: 'admin_ops',
      monthKey: _selectedMonthFilter,
      title: 'تعديل بيانات موظف — ${st.name}',
      details: 'تم تعديل بيانات الموظف ${st.name}'
          '${oldUser != st.username ? ' | اسم المستخدم: $oldUser ← ${st.username}' : ''}'
          '${passChanged ? ' | تم تغيير كلمة المرور' : ''}.',
      actor: 'المسؤول',
    );
    await _saveStore();
    if (mounted) setState(() {});
    _showSnack('تم حفظ بيانات الموظف.');
  }

  Widget _darkModeTile() {
    return SettingsTile(
      icon: Icons.dark_mode,
      title: 'الوضع الليلي',
      subtitle: 'ألوان داكنة مريحة للعين',
      trailing: Switch(
        value: DawadiyaTheme.isDark,
        onChanged: (v) async {
          DawadiyaTheme.dark.value = v;
          final prefs = await SharedPreferences.getInstance();
          await prefs.setBool(kDarkModePrefKey, v);
          if (mounted) setState(() {});
        },
      ),
    );
  }

  String get _currentMonthLabel {
    final now = DateTime.now();
    return '${kArabicMonthNames[now.month - 1]} ${now.year}';
  }

  MeterRecord _newImportedMeter({
    required String name,
    required String meterNumber,
    String accountNumber = '',
    String zone = '',
    String square = '',
    String phone = '',
    double lastReading = 0,
    double openingBalance = 0,
    String password = '',
    required String defaultPasswordHash,
  }) {
    final custom = password.trim().length >= 4;
    return MeterRecord(
      id: '${DateTime.now().microsecondsSinceEpoch}$meterNumber',
      clientName: name,
      meterUsername: meterNumber,
      meterNumber: meterNumber,
      accountNumber: accountNumber,
      zoneName: zone,
      squareName: square,
      phone: phone,
      // الكلمة المؤقتة تُشفَّر مرة واحدة لكل عملية (أسرع مع آلاف العدادات)،
      // والعميل يغيّرها أول دخول
      password: custom
          ? PasswordSecurityUtil.hashPassword(password.trim())
          : defaultPasswordHash,
      previousReading: lastReading,
      currentReading: lastReading,
      tariffPerUnit: _store.defaultUnitPrice,
      billedMonths: [],
      createdMonth: _currentMonthLabel,
      openingBalance: openingBalance,
    );
  }
}
