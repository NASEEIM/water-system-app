// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

// طلبات الموافقة وصفحة «الخصوصية والأمان» للمسؤول والمالك

extension _ApprovalsPrivacyPart on _DawadiyaControllerScreenState {
  /// يرجع true إذا كان المنفّذ هو المالك (أو أثناء تنفيذ طلب موافَق عليه).
  /// إذا كان مسؤولاً، يُسجَّل طلب للمالك ويرجع false.
  Future<bool> _ownerGate(String type, String title, Map<String, dynamic> params) async {
    final s = _session;
    if (s == null || s.role != UserRoleType.admin) return false;
    if (s.isOwner || _executingApproval) return true;
    final dup = _store.approvalRequests.any((r) =>
        r['status'] == 'pending' &&
        r['type'] == type &&
        jsonEncode(r['params']) == jsonEncode(params));
    if (dup) {
      _showSnack('يوجد طلب مماثل بانتظار موافقة المالك.', isError: true);
      return false;
    }
    final reqId = 'REQ${DateTime.now().microsecondsSinceEpoch}';
    _store.approvalRequests.insert(0, {
      'id': reqId,
      'type': type,
      'title': title,
      'params': params,
      'requestedBy': _actorLabel(s),
      'date': formatFullTimestamp(DateTime.now()),
      'status': 'pending',
    });
    // مع السيرفر: الطلب يوصل جوال المالك فوراً، وهو يوافق من جواله
    _sync?.send('request_approval',
        {'id': reqId, 'type': type, 'title': title, 'params': params});
    _addLog(
      category: 'admin_ops',
      monthKey: _selectedMonthFilter,
      title: 'طلب موافقة المالك — $title',
      details: '${_actorLabel(s)} طلب: $title.',
      actor: _actorLabel(s),
    );
    await _saveStore();
    _showSnack('هذه العملية تحتاج موافقة المالك، وتم إرسال الطلب.');
    return false;
  }

  Future<void> _openApprovalsPage() {
    return _pushThemedPage('طلبات الموافقة', 'عمليات طلبها المسؤولون', (setLocal) {
      final reqs = _store.approvalRequests;
      if (reqs.isEmpty) {
        return const Center(
            child: Text('لا توجد طلبات',
                style: TextStyle(color: Colors.white, fontSize: 15)));
      }
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          for (final r in reqs)
            GlassCard(
              accent: r['status'] == 'pending'
                  ? DawadiyaColors.warning
                  : r['status'] == 'approved'
                      ? DawadiyaColors.success
                      : DawadiyaColors.danger,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${r['title']}',
                      style: TextStyle(
                          fontWeight: FontWeight.w800, color: DawadiyaColors.text)),
                  Text('${r['requestedBy']} • ${r['date']}',
                      style: const TextStyle(fontSize: 12.5)),
                  if (r['status'] != 'pending')
                    Text(r['status'] == 'approved' ? 'تمت الموافقة ✅' : 'مرفوض ❌',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                  if (r['status'] == 'pending')
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton(
                            onPressed: () async {
                              await _decideApproval(r, true);
                              setLocal(() {});
                            },
                            child: const Text('موافقة وتنفيذ'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: DawadiyaColors.danger,
                              side: const BorderSide(color: DawadiyaColors.danger),
                            ),
                            onPressed: () async {
                              await _decideApproval(r, false);
                              setLocal(() {});
                            },
                            child: const Text('رفض'),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
        ],
      );
    });
  }

  Future<void> _decideApproval(Map<String, dynamic> r, bool approve) async {
    final s = _session;
    if (s == null || !s.isOwner) return;
    // مع السيرفر: السيرفر ينفذ العملية نفسها بعد الموافقة
    final sync = _sync;
    if (sync != null && sync.loggedIn) {
      final err = await sync.sendNow('decide_approval', {'id': r['id'], 'approve': approve});
      if (err != null) {
        _showSnack(err, isError: true);
        await sync.pull();
        return;
      }
      await sync.pull(full: true);
      _addLog(
        category: 'admin_ops',
        monthKey: _selectedMonthFilter,
        title: '${approve ? 'موافقة' : 'رفض'} المالك — ${r['title']}',
        details: 'طلب ${r['requestedBy']}.',
        actor: 'المالك',
      );
      await _saveStore(persistOnly: true);
      if (mounted) setState(() {});
      _showSnack(approve ? 'تمت الموافقة والتنفيذ ✅' : 'تم رفض الطلب.');
      return;
    }
    if (approve) {
      final p = Map<String, dynamic>.from(r['params'] as Map);
      MeterRecord? meterById(String? id) {
        for (final m in _store.meters) {
          if (m.id == id) return m;
        }
        return null;
      }

      _executingApproval = true;
      try {
        switch (r['type']) {
          case 'archive_meter':
            final m = meterById(p['meterId']?.toString());
            if (m != null) await _archiveMeter(s, m, '${p['month']}');
            break;
          case 'cancel_month_payments':
            final m = meterById(p['meterId']?.toString());
            if (m != null) await _cancelMonthPayments(s, m, '${p['month']}');
            break;
          case 'unit_price':
            await _applyUnitPrice((p['price'] as num).toDouble());
            break;
          case 'delete_staff':
            final st = _store.staffAccounts
                .where((a) => a.username == p['username'])
                .toList();
            if (st.isNotEmpty) {
              _store.staffAccounts.remove(st.first);
              _addLog(
                category: 'admin_ops',
                monthKey: _selectedMonthFilter,
                title: 'حذف موظف نهائياً — ${st.first.name}',
                details: 'بموافقة المالك على طلب ${r['requestedBy']}.',
                actor: 'المالك',
              );
            }
            break;
          case 'restore_backup':
            final parsed = jsonDecode('${p['json']}') as Map<String, dynamic>;
            _store = DawadiyaStore.fromJson(parsed);
            _addSecurityEvent(
              eventType: 'استعادة نسخة احتياطية',
              description: 'بموافقة المالك على طلب ${r['requestedBy']}.',
            );
            break;
        }
      } finally {
        _executingApproval = false;
      }
    }
    r['status'] = approve ? 'approved' : 'rejected';
    r['decidedAt'] = formatFullTimestamp(DateTime.now());
    _addLog(
      category: 'admin_ops',
      monthKey: _selectedMonthFilter,
      title: '${approve ? 'موافقة' : 'رفض'} المالك — ${r['title']}',
      details: 'طلب ${r['requestedBy']}.',
      actor: 'المالك',
    );
    await _saveStore();
    if (mounted) setState(() {});
    _showSnack(approve ? 'تمت الموافقة والتنفيذ.' : 'تم رفض الطلب.');
  }

  // ---------------- الخصوصية والأمان ----------------
  Future<void> _openPrivacySecurityPage() {
    return _pushThemedPage('الخصوصية والأمان', 'حماية حساب المسؤول والبيانات', (setLocal) {
      final owner = _session?.isOwner ?? false;
      if (!owner) {
        return ListView(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
          children: [
            SettingsTile(
              icon: Icons.lock,
              title: 'كلمة المرور',
              subtitle: 'تتطلب كلمة المرور الحالية',
              onTap: () => _openChangeOwnPasswordDialog(_session!),
            ),
            _pinTile(_session!, setLocal),
            _biometricTile(setLocal),
            SettingsTile(
              icon: Icons.devices,
              title: 'الأجهزة',
              subtitle: 'الجوالات المسجّل دخولها بحسابك الآن',
              onTap: _openSessionsPage,
            ),
          ],
        );
      }
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          _pinTile(_session!, setLocal),
          SettingsTile(
            icon: Icons.devices,
            title: 'الأجهزة',
            subtitle: 'الجوالات المسجّل دخولها الآن',
            onTap: _openSessionsPage,
          ),
          SettingsTile(
            icon: Icons.person_pin,
            title: 'اسم المستخدم',
            subtitle: _store.adminUsername,
            onTap: () async {
              await _changeAdminUsername();
              setLocal(() {});
            },
          ),
          SettingsTile(
            icon: Icons.lock,
            title: 'كلمة المرور',
            subtitle: 'تتطلب كلمة المرور الحالية',
            onTap: () => _openChangeOwnPasswordDialog(_session!),
          ),
          SettingsTile(
            icon: Icons.key_outlined,
            title: 'رمز الاستعادة',
            subtitle: _store.ownerRecoveryCode.isNotEmpty
                ? 'مفعّل ✅ — تقدر تغيّره'
                : 'غير مفعّل — يحميك لو نسيت كلمة المرور',
            onTap: () async {
              await _promptRecoveryCode();
              setLocal(() {});
            },
          ),
          _biometricTile(setLocal),
          SettingsTile(
            icon: Icons.email_outlined,
            title: 'البريد الإلكتروني',
            subtitle: _store.adminEmail.isEmpty ? 'غير مضاف' : _store.adminEmail,
            onTap: () async {
              await _changeAdminEmail();
              setLocal(() {});
            },
          ),
          SettingsTile(
            icon: Icons.verified_user,
            title: 'التحقق بخطوتين والسجل الأمني',
            subtitle: 'رمز PIN، فك الحظر، السجل الأمني',
            onTap: () => _openAdminControlCenterDialog(onlySection: 'security'),
          ),
          SettingsTile(
            icon: Icons.backup,
            title: 'النسخة الاحتياطية',
            subtitle: 'إنشاء نسخة أو استعادتها',
            onTap: () => _openAdminControlCenterDialog(onlySection: 'backup'),
          ),
        ],
      );
    });
  }

  Future<bool> _confirmAdminPassword(String title) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          decoration: const InputDecoration(
              labelText: 'كلمة المرور الحالية', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('متابعة')),
        ],
      ),
    );
    if (ok != true) return false;
    if (!PasswordSecurityUtil.verifyPassword(ctrl.text, _store.adminPassword)) {
      _showSnack('كلمة المرور الحالية غير صحيحة.', isError: true);
      return false;
    }
    return true;
  }

  Future<void> _changeAdminUsername() async {
    if (!await _confirmAdminPassword('تغيير اسم المستخدم')) return;
    if (!mounted) return;
    final ctrl = TextEditingController(text: _store.adminUsername);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('اسم المستخدم الجديد'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حفظ')),
        ],
      ),
    );
    if (ok != true) return;
    final u = ctrl.text.trim();
    if (!isValidAdminUsername(u)) {
      _showSnack('اسم المستخدم غير صالح.', isError: true);
      return;
    }
    if (_store.staffAccounts.any((a) => a.username.trim().toLowerCase() == u.toLowerCase())) {
      _showSnack('اسم المستخدم مستخدم لموظف.', isError: true);
      return;
    }
    final old = _store.adminUsername;
    _store.adminUsername = u;
    _addSecurityEvent(
      eventType: 'تغيير اسم المستخدم',
      description: 'تم تغيير اسم مستخدم المسؤول من $old إلى $u.',
    );
    await _saveStore();
    if (mounted) setState(() {});
    _showSnack('تم تغيير اسم المستخدم.');
  }

  Future<void> _changeAdminEmail() async {
    if (!await _confirmAdminPassword('تغيير البريد الإلكتروني')) return;
    if (!mounted) return;
    final ctrl = TextEditingController(text: _store.adminEmail);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('البريد الإلكتروني'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حفظ')),
        ],
      ),
    );
    if (ok != true) return;
    final e = ctrl.text.trim();
    if (e.isNotEmpty && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e)) {
      _showSnack('البريد الإلكتروني غير صحيح.', isError: true);
      return;
    }
    _store.adminEmail = e;
    _addSecurityEvent(
      eventType: 'تغيير البريد',
      description: 'تم تحديث البريد الإلكتروني للمسؤول.',
    );
    await _saveStore();
    _showSnack('تم حفظ البريد الإلكتروني.');
  }
}
