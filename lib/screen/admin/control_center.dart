// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

/// مركز التحكم للمسؤول
extension _ControlCenterPart on _DawadiyaControllerScreenState {
  Future<void> _openAdminControlCenterDialog({String? onlySection}) async {
    if (_session?.role != UserRoleType.admin) return;
    final verified = await _verifyAdminIdentityDialog(
      reason: 'الدخول إلى الخصوصية والأمان',
    );
    if (!verified || !mounted) return;

    String activeSection = onlySection ?? _adminActiveModule;
    final dispNameCtrl = TextEditingController(text: _store.adminDisplayName);
    final adminUserCtrl = TextEditingController(text: _store.adminUsername);
    final adminEmailCtrl = TextEditingController(text: _store.adminEmail);
    final adminPassCtrl = TextEditingController();
    final pinCtrl = TextEditingController(); // الرمز مشفّر ولا يُعرض
    bool twoFaEnabled = _store.adminTwoFactorEnabled;

    final staffNameCtrl = TextEditingController();
    final staffEmpNoCtrl = TextEditingController();
    final staffUserCtrl = TextEditingController();
    final staffPassCtrl = TextEditingController();
    final staffPhoneCtrl = TextEditingController();
    bool canManageMeters = false;
    bool canRecordPayments = true;
    bool canViewArchive = true;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Row(
            children: [
              Icon(Icons.shield, color: DawadiyaColors.text),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  onlySection == 'backup'
                      ? 'النسخة الاحتياطية'
                      : onlySection == 'security'
                          ? 'التحقق بخطوتين والجلسات والسجل الأمني'
                          : 'مركز تحكم المسؤول',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 780,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (onlySection == null)
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label: const Text('حساب المسؤول'),
                        selected: activeSection == 'profile',
                        onSelected: (_) => setLocal(() {
                          activeSection = 'profile';
                          _adminActiveModule = 'profile';
                        }),
                      ),
                      ChoiceChip(
                        label: const Text('الأمان والجلسات (2FA)'),
                        selected: activeSection == 'security',
                        onSelected: (_) => setLocal(() {
                          activeSection = 'security';
                          _adminActiveModule = 'security';
                        }),
                      ),
                      ChoiceChip(
                        label: const Text('الموظفون والصلاحيات'),
                        selected: activeSection == 'staff',
                        onSelected: (_) => setLocal(() {
                          activeSection = 'staff';
                          _adminActiveModule = 'staff';
                        }),
                      ),
                      ChoiceChip(
                        label: const Text('النسخ الاحتياطي'),
                        selected: activeSection == 'backup',
                        onSelected: (_) => setLocal(() {
                          activeSection = 'backup';
                          _adminActiveModule = 'backup';
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (activeSection == 'profile' ||
                      activeSection == 'dashboard') ...[
                    TextField(
                      controller: dispNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'الاسم الظاهر للمسؤول',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: adminUserCtrl,
                      decoration: const InputDecoration(
                        labelText: 'اسم مستخدم المسؤول',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: adminEmailCtrl,
                      decoration: const InputDecoration(
                        labelText: 'البريد الإلكتروني للمسؤول',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: adminPassCtrl,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'كلمة مرور جديدة للمسؤول (اختياري)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: () async {
                        final u = adminUserCtrl.text.trim();
                        if (!isValidAdminUsername(u)) {
                          _showSnack('اسم مستخدم المسؤول غير صالح.',
                              isError: true);
                          return;
                        }
                        _store.adminDisplayName =
                            dispNameCtrl.text.trim().isEmpty
                                ? 'المسؤول العام'
                                : dispNameCtrl.text.trim();
                        _store.adminUsername = u;
                        _store.adminEmail = adminEmailCtrl.text.trim();
                        final np = adminPassCtrl.text.trim();
                        if (np.isNotEmpty) {
                          if (!isStrongPassword(np)) {
                            _showSnack(
                              'كلمة المرور يجب أن تكون 8 أحرف على الأقل وتحتوي على حرف ورقم.',
                              isError: true,
                            );
                            return;
                          }
                          _store.adminPassword =
                              PasswordSecurityUtil.hashPassword(np);
                          adminPassCtrl.clear();
                        }
                        _addSecurityEvent(
                          eventType: 'تحديث بيانات المسؤول',
                          description:
                              'تم تحديث بيانات حساب المسؤول وحفظها.',
                        );
                        await _saveStore();
                        setLocal(() {});
                        _showSnack('تم حفظ بيانات حساب المسؤول بنجاح.');
                      },
                      icon: const Icon(Icons.save),
                      label: const Text('حفظ بيانات المسؤول'),
                    ),
                  ] else if (activeSection == 'security') ...[
                    SwitchListTile(
                      value: twoFaEnabled,
                      onChanged: (v) => setLocal(() => twoFaEnabled = v),
                      title: const Text(
                          'تفعيل التحقق بخطوتين (2FA) لحساب المسؤول'),
                    ),
                    TextField(
                      controller: pinCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'رمز التحقق بخطوتين (PIN)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton(
                            onPressed: () async {
                              final pin = pinCtrl.text.trim();
                              if (twoFaEnabled &&
                                  pin.isEmpty &&
                                  _store.adminTwoFactorPin.isEmpty) {
                                _showSnack('اكتب رمز التحقق (PIN) قبل التفعيل.',
                                    isError: true);
                                return;
                              }
                              if (pin.isNotEmpty && pin.length < 4) {
                                _showSnack('رمز التحقق 4 أرقام على الأقل.', isError: true);
                                return;
                              }
                              _store.adminTwoFactorEnabled = twoFaEnabled;
                              if (pinCtrl.text.trim().isNotEmpty) {
                                _store.adminTwoFactorPin =
                                    PasswordSecurityUtil.hashPassword(pinCtrl.text.trim());
                              }
                              _addSecurityEvent(
                                eventType: 'إعدادات التحقق بخطوتين',
                                description:
                                    'تم تحديث حالة 2FA إلى: ${twoFaEnabled ? 'مفعّل' : 'معطّل'}.',
                              );
                              await _saveStore();
                              _showSnack('تم حفظ إعدادات الأمان (2FA).');
                            },
                            child: const Text('حفظ إعدادات 2FA'),
                          ),
                        ),
                        if (_store.securityLock.isLocked ||
                            _store.accountLocks.values.any((l) => l.isLocked)) ...[
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: () async {
                              _store.securityLock.failedAttempts = 0;
                              _store.securityLock.lockedUntil = null;
                              _store.accountLocks.clear();
                              _addSecurityEvent(
                                eventType: 'فك الحظر المؤقت',
                                description:
                                    'قام المسؤول بفك الحظر المؤقت عن تسجيل الدخول.',
                              );
                              await _saveStore();
                              setLocal(() {});
                              _showSnack('تم فك الحظر المؤقت بنجاح.');
                            },
                            child: const Text('فك الحظر الآن'),
                          ),
                        ],
                      ],
                    ),
                    const Divider(height: 18),
                    const Text('الجلسات المسجلة:',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    ..._store.adminSessions
                        .where((r) =>
                            (_session?.isOwner ?? false) ||
                            (r.account.isNotEmpty && r.account != _store.adminUsername))
                        .take(8)
                        .map(
                          (s) => ListTile(
                            dense: true,
                            title: Text(
                                '${s.deviceLabel} (${s.isActive ? 'نشطة' : 'منتهية'})'),
                            subtitle: Text(
                                'دخول: ${s.loginTime} • آخر نشاط: ${s.lastActivity}'),
                            trailing: s.isActive
                                ? TextButton(
                                    onPressed: () async {
                                      s.isActive = false;
                                      await _saveStore();
                                      setLocal(() {});
                                    },
                                    child: const Text('إنهاء'),
                                  )
                                : null,
                          ),
                        ),
                    const Divider(height: 14),
                    const Text('سجل الأحداث الأمنية:',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    ..._store.securityEvents
                        .where((ev) =>
                            (_session?.isOwner ?? false) ||
                            !_isOwnerTrace('', '${ev.eventType} ${ev.description}'))
                        .take(10)
                        .map(
                          (ev) => Text(
                            '• [${ev.eventType}] ${ev.description} (${ev.timestamp})',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                  ] else if (activeSection == 'staff') ...[
                    TextField(
                      controller: staffNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'اسم الموظف',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: staffPhoneCtrl,
                      keyboardType: TextInputType.phone,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'رقم جوال الموظف (يظهر في الفواتير التي يقرأها)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: staffEmpNoCtrl,
                            decoration: const InputDecoration(
                              labelText: 'رقم الموظف',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: staffUserCtrl,
                            decoration: const InputDecoration(
                              labelText: 'اسم المستخدم',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: staffPassCtrl,
                            decoration: const InputDecoration(
                              labelText: 'كلمة المرور',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    CheckboxListTile(
                      value: canRecordPayments,
                      onChanged: (v) =>
                          setLocal(() => canRecordPayments = v ?? true),
                      title: const Text('صلاحية تسجيل القراءات والسداد'),
                    ),
                    CheckboxListTile(
                      value: canManageMeters,
                      onChanged: (v) =>
                          setLocal(() => canManageMeters = v ?? false),
                      title: const Text('صلاحية إدارة العدادات'),
                    ),
                    CheckboxListTile(
                      value: canViewArchive,
                      onChanged: (v) =>
                          setLocal(() => canViewArchive = v ?? true),
                      title: const Text('صلاحية عرض الأرشيف'),
                    ),
                    FilledButton.icon(
                      onPressed: () async {
                        final name = staffNameCtrl.text.trim();
                        final empNo = staffEmpNoCtrl.text.trim();
                        final u = staffUserCtrl.text.trim();
                        final p = staffPassCtrl.text.trim();
                        if (name.isEmpty ||
                            empNo.isEmpty ||
                            !isValidMultilingualUsername(u) ||
                            p.isEmpty) {
                          _showSnack(
                            'أدخل اسم الموظف، رقم الموظف، اسم مستخدم صالح، وكلمة المرور.',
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
                            phone: staffPhoneCtrl.text.trim(),
                            canManageMeters: canManageMeters,
                            canRecordPayments: canRecordPayments,
                            canViewArchive: canViewArchive,
                          ),
                        );
                        staffNameCtrl.clear();
                        staffEmpNoCtrl.clear();
                        staffUserCtrl.clear();
                        staffPassCtrl.clear();
                        staffPhoneCtrl.clear();
                        _addSecurityEvent(
                          eventType: 'إضافة موظف',
                          description:
                              'تمت إضافة الموظف $name ($u) بواسطة المسؤول.',
                        );
                        await _saveStore();
                        setLocal(() {});
                        _showSnack('تمت إضافة الموظف وتعيين صلاحياته.');
                      },
                      icon: const Icon(Icons.person_add),
                      label: const Text('إضافة موظف'),
                    ),
                    const Divider(height: 16),
                    ..._store.staffAccounts.map(
                      (st) => Card(
                        child: ListTile(
                          title: Text(
                              '${st.name} (${st.username}) — ${st.isActive ? 'نشط' : 'موقوف'}'),
                          subtitle: Text(
                            'الرقم: ${st.employeeNumber} • قراءات/سداد: ${st.canRecordPayments ? 'نعم' : 'لا'} • عدادات: ${st.canManageMeters ? 'نعم' : 'لا'} • أرشيف: ${st.canViewArchive ? 'نعم' : 'لا'}',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Switch(
                                value: st.isActive,
                                onChanged: (v) async {
                                  st.isActive = v;
                                  await _saveStore();
                                  setLocal(() {});
                                },
                              ),
                              IconButton(
                                icon: const Icon(Icons.key),
                                onPressed: () async {
                                  final np = await _promptNewPassword(st.name);
                                  if (np != null && np.isNotEmpty) {
                                    st.password =
                                        PasswordSecurityUtil.hashPassword(np);
                                    await _saveStore();
                                    _showSnack('تم تحديث كلمة مرور الموظف.');
                                  }
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ] else if (activeSection == 'backup') ...[
                    const Text(
                      'تصدير نسخة احتياطية مشفرة/منسّقة من بيانات النظام أو استعادتها:',
                      style: TextStyle(fontSize: 13),
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: () async {
                        final protect = await _askBackupPassword(
                            'كلمة حماية النسخة',
                            'اختر كلمة تحمي النسخة من التعديل. ستُطلب عند الاستعادة.');
                        if (protect == null) return;
                        _store.lastBackupAt = DateTime.now();
                        await _saveStore(persistOnly: true);
                        final jsonStr = SignedBackup.create(
                            jsonEncode(_store.toJson()), protect);
                        final restoreCtrl = TextEditingController(text: jsonStr);
                        _addSecurityEvent(
                          eventType: 'تصدير نسخة احتياطية',
                          description:
                              'تم إنشاء نسخة احتياطية كاملة لبيانات النظام (${_store.meters.length} عداد).',
                        );
                        await _saveStore();
                        if (!ctx.mounted) return;
                        await showDialog(
                          context: ctx,
                          builder: (bCtx) => AlertDialog(
                            title: const Text('النسخة الاحتياطية (JSON)'),
                            content: SizedBox(
                              width: 650,
                              child: TextField(
                                controller: restoreCtrl,
                                maxLines: 14,
                                decoration: const InputDecoration(
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(bCtx),
                                child: const Text('إغلاق'),
                              ),
                              FilledButton(
                                onPressed: () async {
                                  try {
                                    final decoded = jsonDecode(restoreCtrl.text)
                                        as Map<String, dynamic>;
                                    Map<String, dynamic> parsed;
                                    if (SignedBackup.isSigned(decoded)) {
                                      final pw = await _askBackupPassword(
                                          'كلمة حماية النسخة',
                                          'أدخل الكلمة التي اخترتها عند إنشاء النسخة.');
                                      if (pw == null) return;
                                      final data = SignedBackup.open(decoded, pw);
                                      if (data == null) {
                                        _showSnack(
                                            'النسخة معدّلة أو كلمة الحماية خاطئة — رُفضت الاستعادة.',
                                            isError: true);
                                        return;
                                      }
                                      parsed = jsonDecode(data) as Map<String, dynamic>;
                                    } else {
                                      // نسخة قديمة بلا توقيع: لا يمكن التأكد من سلامتها
                                      if (!mounted) return;
                                      final ok = await showDialog<bool>(
                                        context: context,
                                        builder: (c) => AlertDialog(
                                          title: const Text('نسخة غير موقّعة'),
                                          content: const Text(
                                              'هذه نسخة قديمة بدون توقيع، ولا يمكن التأكد أنها لم تُعدَّل. هل تريد الاستعادة على مسؤوليتك؟'),
                                          actions: [
                                            TextButton(
                                                onPressed: () => Navigator.pop(c, false),
                                                child: const Text('إلغاء')),
                                            FilledButton(
                                                onPressed: () => Navigator.pop(c, true),
                                                child: const Text('استعادة')),
                                          ],
                                        ),
                                      );
                                      if (ok != true) return;
                                      parsed = decoded;
                                    }
                                    _store = DawadiyaStore.fromJson(parsed);
                                    _store.ensureOwnerAndDefaultAdmin();
                                    _addSecurityEvent(
                                      eventType: 'استعادة نسخة احتياطية',
                                      description:
                                          'تمت استعادة نسخة احتياطية لبيانات النظام.',
                                    );
                                    await _saveStore();
                                    if (bCtx.mounted) Navigator.pop(bCtx);
                                    setLocal(() {});
                                    _showSnack(
                                        'تمت استعادة النسخة الاحتياطية بنجاح.');
                                  } catch (_) {
                                    _showSnack(
                                        'صيغة JSON غير صحيحة للاستعادة.',
                                        isError: true);
                                  }
                                },
                                child: const Text('استعادة من النص'),
                              ),
                            ],
                          ),
                        );
                      },
                      icon: const Icon(Icons.backup),
                      label: const Text('إنشاء / استعادة نسخة احتياطية'),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      ),
    );
  }
}
