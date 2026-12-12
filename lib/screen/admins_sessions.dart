// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../main.dart';

extension _AdminsSessionsPart on _DawadiyaControllerScreenState {
  // ---------------- الجلسات ----------------
  /// الجلسات الحقيقية من السيرفر: كل جوال بنوعه، و«إنهاء» يطلّعه فعلاً
  Future<void> _openServerSessionsPage() async {
    final sync = _sync!;
    final myDevice = await DeviceIdentity.id();
    List<Map<String, dynamic>> sessions = [];
    List<Map<String, dynamic>> failures = [];
    String? error;
    var loading = true;

    Future<void> load(void Function(void Function()) setLocal) async {
      final r = await sync.api.sessions();
      setLocal(() {
        loading = false;
        if (r.ok) {
          error = null;
          sessions = [
            for (final x in (r.body['sessions'] as List? ?? const []))
              Map<String, dynamic>.from(x as Map)
          ];
          failures = [
            for (final x in (r.body['failures'] as List? ?? const []))
              Map<String, dynamic>.from(x as Map)
          ];
        } else {
          error = r.isNetworkError ? 'ما فيه اتصال بالسيرفر.' : r.error;
        }
      });
    }

    String when(Object? iso) {
      final d = DateTime.tryParse('${iso ?? ''}');
      return d == null ? '' : formatFullTimestamp(d.toLocal());
    }

    String who(Map<String, dynamic> x) => switch (x['role']) {
          'owner' => 'المالك',
          'admin' => 'المسؤول: ${x['displayName'] ?? x['username']}',
          _ => 'موظف: ${x['displayName'] ?? x['username']}',
        };

    var started = false;
    await _pushThemedPage('الجلسات', 'الجوالات المسجّل دخولها الآن', (setLocal) {
      if (!started) {
        started = true;
        load(setLocal);
      }
      if (loading) return const Center(child: CircularProgressIndicator(color: Colors.white));

      Future<void> revoke(Map<String, dynamic> x) async {
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('إنهاء الجلسة'),
            content: Text('بيطلع ${who(x)} من ${x['device'] ?? 'الجوال'} فوراً.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
              FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: DawadiyaColors.danger),
                  onPressed: () => Navigator.pop(c, true),
                  child: const Text('إنهاء')),
            ],
          ),
        );
        if (ok != true) return;
        final r = await sync.api.revokeSession('${x['id']}');
        if (!r.ok) {
          _showSnack(r.error, isError: true);
          return;
        }
        _addSecurityEvent(
            eventType: 'إنهاء جلسة', description: 'أنهى جلسة ${who(x)} على ${x['device'] ?? ''}.');
        await load(setLocal);
        _showSnack('تم إنهاء الجلسة ✅');
      }

      Future<void> revokeOthers() async {
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('إنهاء كل الجلسات الثانية'),
            content: const Text('كل الجوالات الثانية المسجّلة بحسابك بتطلع فوراً، ويبقى هذا الجوال بس.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
              FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: DawadiyaColors.danger),
                  onPressed: () => Navigator.pop(c, true),
                  child: const Text('إنهاء الكل')),
            ],
          ),
        );
        if (ok != true) return;
        final r = await sync.api.revokeOtherSessions();
        if (!r.ok) {
          _showSnack(r.error, isError: true);
          return;
        }
        _addSecurityEvent(
            eventType: 'إنهاء الجلسات الثانية', description: 'أنهى ${r.body['revoked']} جلسة ثانية لحسابه.');
        await load(setLocal);
        _showSnack('تم ✅ طلعت ${r.body['revoked']} جلسة.');
      }

      final mine = sessions.where((x) => x['current'] != true &&
          x['role'] == sync.role && x['username'] == sync.username).length;

      return RefreshIndicator(
        onRefresh: () => load(setLocal),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
          children: [
            if (error != null)
              GlassCard(child: Text(error!, style: const TextStyle(color: DawadiyaColors.danger))),
            if (mine > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: DawadiyaColors.danger, minimumSize: const Size.fromHeight(46)),
                  onPressed: revokeOthers,
                  icon: const Icon(Icons.phonelink_erase),
                  label: Text('إنهاء كل الجلسات الثانية لحسابي ($mine)'),
                ),
              ),
            for (final x in sessions)
              GlassCard(
                accent: x['current'] == true ? DawadiyaColors.success : DawadiyaColors.blue,
                child: Row(
                  children: [
                    const Icon(Icons.smartphone, color: DawadiyaColors.blue, size: 30),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(who(x),
                              style: TextStyle(fontWeight: FontWeight.w800, color: DawadiyaColors.text)),
                          Text(
                            '${'${x['device'] ?? ''}'.isEmpty ? 'جوال غير معروف (نسخة قديمة)' : x['device']}'
                            '${x['current'] == true ? ' — هذا الجوال' : x['deviceId'] == myDevice && '${x['deviceId']}'.isNotEmpty ? ' — نفس جوالك' : ''}',
                            style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: x['current'] == true ? DawadiyaColors.success : DawadiyaColors.blue),
                          ),
                          Text('دخول: ${when(x['createdAt'])}', style: const TextStyle(fontSize: 12.5)),
                          Text('آخر نشاط: ${when(x['lastSeen'])}', style: const TextStyle(fontSize: 12.5)),
                        ],
                      ),
                    ),
                    if (x['current'] != true)
                      TextButton(
                        onPressed: () => revoke(x),
                        child: const Text('إنهاء', style: TextStyle(color: DawadiyaColors.danger)),
                      ),
                  ],
                ),
              ),
            if (failures.isNotEmpty) ...[
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 14, 4, 6),
                child: Text('محاولات دخول فاشلة (آخر 7 أيام)',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
              ),
              for (final f in failures)
                GlassCard(
                  accent: DawadiyaColors.warning,
                  child: Row(
                    children: [
                      const Icon(Icons.gpp_maybe, color: DawadiyaColors.warning, size: 26),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                                '${f['kind'] == 'staff' ? 'موظف' : 'مسؤول'}: «${f['account']}»'
                                '${f['known'] == true ? '' : ' (اسم غير موجود)'}',
                                style: TextStyle(fontWeight: FontWeight.w700, color: DawadiyaColors.text)),
                            Text(
                                '${'${f['device'] ?? ''}'.isEmpty ? 'جوال غير معروف' : f['device']} • ${when(f['at'])}',
                                style: const TextStyle(fontSize: 12.5)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      );
    });
  }

  Future<void> _openSessionsPage() {
    if (_sync?.loggedIn == true) return _openServerSessionsPage();
    return _pushThemedPage('الجلسات', 'الأجهزة المسجّل دخولها الآن', (setLocal) {
      final s = _session!;
      final now = DateTime.now();
      final active = _store.adminSessions.where((r) {
        if (!r.isActive) return false;
        final ends = DateTime.tryParse(r.endsAt);
        if (ends != null && now.isAfter(ends)) return false;
        final acc = r.account.isEmpty ? _store.adminUsername : r.account;
        return s.isOwner || acc == s.username;
      }).toList();
      String who(AdminLoginSession r) {
        final acc = r.account.isEmpty ? _store.adminUsername : r.account;
        if (acc == _store.adminUsername) return 'المالك';
        for (final a in _store.adminAccounts) {
          if (a.username == acc) return 'المسؤول: ${a.name}';
        }
        return acc;
      }

      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          if (active.length > 1)
            GlassCard(
              color: DawadiyaColors.tint(const Color(0xFFFFF3E0)),
              child: const Text(
                '⚠️ يوجد أكثر من جلسة مفتوحة. الجلسة الأقدم تنتهي تلقائياً بعد 24 ساعة من دخول الأحدث، ويمكنك إنهاؤها الآن.',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          for (final r in active)
            GlassCard(
              accent: r.sessionId == s.sessionId
                  ? DawadiyaColors.success
                  : DawadiyaColors.warning,
              child: Row(
                children: [
                  const Icon(Icons.smartphone, color: DawadiyaColors.blue, size: 30),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            '${who(r)}${r.sessionId == s.sessionId ? ' — هذا الجهاز' : ''}',
                            style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: DawadiyaColors.text)),
                        Text('دخول: ${r.loginTime}',
                            style: const TextStyle(fontSize: 12.5)),
                        if (r.endsAt.isNotEmpty)
                          Text(
                              'تنتهي: ${formatFullTimestamp(DateTime.parse(r.endsAt))}',
                              style: const TextStyle(
                                  fontSize: 12.5, color: DawadiyaColors.warning)),
                      ],
                    ),
                  ),
                  if (r.sessionId != s.sessionId)
                    TextButton(
                      onPressed: () async {
                        r.isActive = false;
                        _addSecurityEvent(
                          eventType: 'إنهاء جلسة',
                          description: 'تم إنهاء جلسة ${who(r)} يدوياً.',
                        );
                        await _saveStore(persistOnly: true);
                        setLocal(() {});
                      },
                      style: TextButton.styleFrom(
                          foregroundColor: DawadiyaColors.danger),
                      child: const Text('إنهاء'),
                    ),
                ],
              ),
            ),
        ],
      );
    });
  }

  // ---------------- إدارة المسؤولين (للمالك) ----------------
  Future<void> _openAdminsManagementPage({bool addOnly = false}) {
    final nameCtrl = TextEditingController();
    final userCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    return _pushThemedPage('إدارة المسؤولين', 'المالك فقط', (setLocal) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('إضافة مسؤول',
                    style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 16,
                        color: DawadiyaColors.text)),
                const SizedBox(height: 10),
                TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                        labelText: 'اسم المسؤول', border: OutlineInputBorder())),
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
                        labelText: 'كلمة المرور',
                        helperText: '8 أحرف على الأقل مع حروف وأرقام',
                        border: OutlineInputBorder())),
                const SizedBox(height: 8),
                TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                        labelText: 'رقم الجوال', border: OutlineInputBorder())),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () async {
                    final err = _validateAdminInput(
                        nameCtrl.text, userCtrl.text, passCtrl.text, null, false);
                    if (err != null) {
                      _showSnack(err, isError: true);
                      return;
                    }
                    final a = AdminAccount(
                      id: 'ADM${DateTime.now().microsecondsSinceEpoch}',
                      name: nameCtrl.text.trim(),
                      username: userCtrl.text.trim(),
                      password: PasswordSecurityUtil.hashPassword(passCtrl.text.trim()),
                      phone: phoneCtrl.text.trim(),
                    );
                    _store.adminAccounts.add(a);
                    _addLog(
                      category: 'admin_ops',
                      monthKey: _selectedMonthFilter,
                      title: 'إضافة مسؤول — ${a.name}',
                      details: 'أضاف المالك المسؤول ${a.name} (${a.username}).',
                      actor: 'المالك',
                    );
                    await _saveStore();
                    for (final c in [nameCtrl, userCtrl, passCtrl, phoneCtrl]) {
                      c.clear();
                    }
                    setLocal(() {});
                    _showSnack('تمت إضافة المسؤول.');
                    if (addOnly && mounted) Navigator.of(context).pop();
                  },
                  icon: const Icon(Icons.person_add),
                  label: const Text('إضافة مسؤول'),
                ),
              ],
            ),
          ),
          if (!addOnly)
          for (final a in _store.adminAccounts.where((x) => !x.isDismissed))
            GlassCard(
              accent: a.isActive ? DawadiyaColors.success : DawadiyaColors.danger,
              onTap: () async {
                await _editAdminDialog(a);
                setLocal(() {});
              },
              child: Row(
                children: [
                  CircleAvatar(
                    backgroundColor: DawadiyaColors.ice,
                    child: Icon(
                        a.isActive ? Icons.admin_panel_settings : Icons.block,
                        color: DawadiyaColors.blue),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(a.name,
                            style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: DawadiyaColors.text)),
                        Text(a.username, style: const TextStyle(fontSize: 13)),
                      ],
                    ),
                  ),
                  Text(a.isActive ? 'نشط' : 'موقوف',
                      style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: a.isActive
                              ? DawadiyaColors.success
                              : DawadiyaColors.danger)),
                ],
              ),
            ),
          if (!addOnly)
          _dismissedSection(
            'المسؤولون المُقالون',
            [
              for (final a in _store.adminAccounts.where((x) => x.isDismissed))
                (kind: 'admin', username: a.username, name: a.name,
                 at: a.dismissedAt, by: a.dismissedBy)
            ],
            canRestore: _session?.isOwner ?? false,
            onChanged: () => setLocal(() {}),
          ),
        ],
      );
    });
  }

  /// أرشيف «المُقالون»: مقفول، ينفتح بضغطة. فيه إرجاع لمن له الصلاحية،
  /// وحذف نهائي للمالك بس (العمليات تبقى في السجل باسمه)
  Widget _dismissedSection(
    String title,
    List<({String kind, String username, String name, String at, String by})> items, {
    required bool canRestore,
    required VoidCallback onChanged,
    bool Function(String kind)? canRestoreKind,
  }) {
    if (items.isEmpty) return const SizedBox.shrink();
    final isOwner = _session?.isOwner ?? false;
    return GlassCard(
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          leading: const Icon(Icons.inventory_2_outlined),
          title: Text('$title (${items.length})',
              style: TextStyle(fontWeight: FontWeight.w800, color: DawadiyaColors.text)),
          children: [
            for (final it in items)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(it.kind == 'admin' ? Icons.admin_panel_settings : Icons.person,
                    color: DawadiyaColors.muted),
                title: Text(it.name, style: TextStyle(color: DawadiyaColors.text)),
                subtitle: Text(
                    '${it.kind == 'admin' ? 'مسؤول' : 'موظف'} • ${it.username} • أُقيل ${it.at}'
                    '${it.by.isEmpty ? '' : ' — ${it.by}'}',
                    style: const TextStyle(fontSize: 12)),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (canRestoreKind?.call(it.kind) ?? canRestore)
                      IconButton(
                        tooltip: 'إرجاع',
                        onPressed: () async {
                          if (await _setDismissed(it.kind, it.username, it.name, false)) {
                            _showSnack('رجع ${it.name} للعمل.');
                            onChanged();
                          }
                        },
                        icon: const Icon(Icons.undo, color: DawadiyaColors.blue),
                      ),
                    if (isOwner)
                      IconButton(
                        tooltip: 'حذف نهائي',
                        onPressed: () async {
                          if (await _purgeAccount(it.kind, it.username, it.name)) onChanged();
                        },
                        icon: const Icon(Icons.delete_forever, color: DawadiyaColors.danger),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// حذف نهائي لمسؤول أو موظف مُقال (للمالك بس، بالنت)
  Future<bool> _purgeAccount(String kind, String username, String name) async {
    final who = kind == 'admin' ? 'المسؤول' : 'الموظف';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.delete_forever, color: DawadiyaColors.danger, size: 36),
        title: Text('حذف نهائي لـ $name؟'),
        content: Text('$who ينشال من القائمة وما يقدر يرجع، واسم المستخدم «$username» يتحرر. '
            'عملياته السابقة تبقى في سجل العمليات باسمه.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: DawadiyaColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف نهائي'),
          ),
        ],
      ),
    );
    if (ok != true) return false;
    if (_needsNet('الحذف النهائي')) return false;
    final sync = _sync;
    if (sync != null && sync.loggedIn) {
      final err = await sync.sendNow(kind == 'admin' ? 'delete_admin' : 'delete_staff', {'username': username});
      if (err != null) {
        _showSnack(err, isError: true);
        return false;
      }
      await sync.pull(full: true);
    } else {
      if (kind == 'admin') {
        _store.adminAccounts.removeWhere((a) => a.username == username);
      } else {
        _store.staffAccounts.removeWhere((a) => a.username == username);
      }
    }
    _addLog(
      category: 'admin_ops',
      monthKey: _selectedMonthFilter,
      title: 'حذف نهائي — $name',
      details: 'حذف $who $name ($username) نهائياً.',
      actor: _session == null ? '' : _actorLabel(_session!),
    );
    await _saveStore(persistOnly: true);
    if (mounted) setState(() {});
    _showSnack('انحذف $name نهائياً.');
    return true;
  }

  /// صفحة «الفريق»: المسؤولين والموظفين النشطين، والمُقالين، في مكان واحد.
  /// المسؤول يشوف الموظفين بس.
  Future<void> _openTeamPage() {
    final isOwner = _session?.isOwner ?? false;
    Widget card({
      required bool admin,
      required String name,
      required String sub,
      required bool active,
      required Future<void> Function() onTap,
    }) =>
        GlassCard(
          accent: active ? DawadiyaColors.success : DawadiyaColors.danger,
          onTap: onTap,
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: DawadiyaColors.ice,
                child: Icon(
                    admin
                        ? (active ? Icons.admin_panel_settings : Icons.block)
                        : (active ? Icons.person : Icons.person_off),
                    color: DawadiyaColors.blue),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: TextStyle(fontWeight: FontWeight.w800, color: DawadiyaColors.text)),
                    Text(sub, style: const TextStyle(fontSize: 13)),
                  ],
                ),
              ),
              Text(active ? 'نشط' : 'موقوف',
                  style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: active ? DawadiyaColors.success : DawadiyaColors.danger)),
            ],
          ),
        );
    Widget header(String t, IconData icon) => Padding(
          padding: const EdgeInsets.fromLTRB(6, 14, 6, 6),
          child: Row(children: [
            Icon(icon, color: Colors.white, size: 20),
            const SizedBox(width: 6),
            Text(t, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15.5)),
          ]),
        );
    return _pushThemedPage('الفريق', isOwner ? 'المسؤولين والموظفين' : 'الموظفين', (setLocal) {
      final admins = _store.adminAccounts.where((x) => !x.isDismissed).toList();
      final staff = _store.staffAccounts.where((x) => !x.isDismissed).toList();
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () async {
                    await _openStaffManagementPage(addOnly: true);
                    setLocal(() {});
                  },
                  icon: const Icon(Icons.person_add),
                  label: const Text('موظف جديد'),
                ),
              ),
              if (isOwner) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () async {
                      await _openAdminsManagementPage(addOnly: true);
                      setLocal(() {});
                    },
                    icon: const Icon(Icons.add_moderator),
                    label: const Text('مسؤول جديد'),
                  ),
                ),
              ],
            ],
          ),
          if (isOwner) ...[
            header('المسؤولون النشطون (${admins.length})', Icons.admin_panel_settings),
            if (admins.isEmpty)
              const Padding(
                padding: EdgeInsets.all(8),
                child: Text('ما فيه مسؤولين.', style: TextStyle(color: Colors.white70)),
              ),
            for (final a in admins)
              card(
                admin: true,
                name: a.name,
                sub: a.username,
                active: a.isActive,
                onTap: () async {
                  await _editAdminDialog(a);
                  setLocal(() {});
                },
              ),
          ],
          header('الموظفون النشطون (${staff.length})', Icons.groups),
          if (staff.isEmpty)
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text('ما فيه موظفين.', style: TextStyle(color: Colors.white70)),
            ),
          for (final st in staff)
            card(
              admin: false,
              name: st.name,
              sub: '${st.username} • رقم ${st.employeeNumber.isEmpty ? '-' : st.employeeNumber}',
              active: st.isActive,
              onTap: () async {
                await _editStaffDialog(st);
                setLocal(() {});
              },
            ),
          const SizedBox(height: 8),
          _dismissedSection(
            'المُقالون',
            [
              if (isOwner)
                for (final a in _store.adminAccounts.where((x) => x.isDismissed))
                  (kind: 'admin', username: a.username, name: a.name, at: a.dismissedAt, by: a.dismissedBy),
              for (final st in _store.staffAccounts.where((x) => x.isDismissed))
                (kind: 'staff', username: st.username, name: st.name, at: st.dismissedAt, by: st.dismissedBy),
            ],
            canRestore: false,
            canRestoreKind: (k) => k == 'admin' ? isOwner : _session?.role == UserRoleType.admin,
            onChanged: () => setLocal(() {}),
          ),
        ],
      );
    });
  }

  /// إقالة أو إرجاع موظف/مسؤول (عبر السيرفر حتى ينطبق على كل الجوالات)
  Future<bool> _setDismissed(String kind, String username, String name, bool dismiss) async {
    final sync = _sync;
    if (sync != null && sync.loggedIn) {
      final err = await sync.sendNow(dismiss ? 'dismiss_account' : 'restore_account',
          {'kind': kind, 'username': username});
      if (err != null) {
        _showSnack(err, isError: true);
        return false;
      }
      await sync.pull(full: true);
    } else {
      final now = formatFullTimestamp(DateTime.now());
      final by = _session == null ? '' : _actorLabel(_session!);
      if (kind == 'admin') {
        for (final a in _store.adminAccounts) {
          if (a.username == username) {
            a.dismissedAt = dismiss ? now : '';
            a.dismissedBy = dismiss ? by : '';
            a.isActive = !dismiss;
          }
        }
      } else {
        for (final st in _store.staffAccounts) {
          if (st.username == username) {
            st.dismissedAt = dismiss ? now : '';
            st.dismissedBy = dismiss ? by : '';
            st.isActive = !dismiss;
          }
        }
      }
    }
    _addLog(
      category: 'admin_ops',
      monthKey: _selectedMonthFilter,
      title: '${dismiss ? 'إقالة' : 'إرجاع'} ${kind == 'admin' ? 'مسؤول' : 'موظف'} — $name',
      details: '${dismiss ? 'أُقيل' : 'رجع للعمل'}: $name ($username).',
      actor: _session == null ? '' : _actorLabel(_session!),
    );
    await _saveStore(persistOnly: true);
    if (mounted) setState(() {});
    return true;
  }

  String? _validateAdminInput(String name, String user, String pass,
      AdminAccount? editing, bool passOptional) {
    if (name.trim().isEmpty) return 'اسم المسؤول مطلوب.';
    if (!isValidAdminUsername(user)) return 'اسم المستخدم غير صالح.';
    final u = user.trim().toLowerCase();
    if (u == _store.adminUsername.trim().toLowerCase() ||
        _store.adminAccounts
            .any((a) => a != editing && a.username.trim().toLowerCase() == u) ||
        _store.staffAccounts.any((a) => a.username.trim().toLowerCase() == u)) {
      return 'اسم المستخدم مستخدم مسبقاً.';
    }
    if (!(passOptional && pass.trim().isEmpty) && !isStrongPassword(pass.trim())) {
      return 'كلمة المرور ضعيفة: 8 أحرف على الأقل مع حروف وأرقام.';
    }
    return null;
  }

  Future<void> _editAdminDialog(AdminAccount a) async {
    final nameCtrl = TextEditingController(text: a.name);
    final userCtrl = TextEditingController(text: a.username);
    final passCtrl = TextEditingController();
    final phoneCtrl = TextEditingController(text: a.phone);
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('تعديل ${a.name}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                      labelText: 'الاسم', border: OutlineInputBorder())),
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
                      labelText: 'كلمة مرور جديدة (اختياري)',
                      border: OutlineInputBorder())),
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
                      icon: Icon(a.isActive ? Icons.pause_circle : Icons.play_circle),
                      label: Text(a.isActive ? 'إيقاف' : 'تفعيل'),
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
              child: const Text('حفظ')),
        ],
      ),
    );
    if (action == null) return;
    void endSessions() {
      for (final r in _store.adminSessions) {
        if (r.account == a.username) r.isActive = false;
      }
    }

    if (action == 'toggle') {
      a.isActive = !a.isActive;
      if (!a.isActive) endSessions();
      _addLog(
        category: 'admin_ops',
        monthKey: _selectedMonthFilter,
        title: '${a.isActive ? 'تفعيل' : 'إيقاف'} مسؤول — ${a.name}',
        details: 'المالك ${a.isActive ? 'فعّل' : 'أوقف'} حساب المسؤول ${a.name} (${a.username}).',
        actor: 'المالك',
      );
    } else if (action == 'delete') {
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('إقالة المسؤول'),
          content: Text('ينتقل ${a.name} لأرشيف «المُقالون» ويطلع من التطبيق فوراً. '
              'عملياته تبقى في السجل، وتقدر ترجّعه.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('إلغاء')),
            FilledButton(
                style: FilledButton.styleFrom(backgroundColor: DawadiyaColors.danger),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('إقالة')),
          ],
        ),
      );
      if (ok != true) return;
      endSessions();
      if (await _setDismissed('admin', a.username, a.name, true)) {
        _showSnack('تمت إقالة ${a.name}.');
      }
      return;
    } else {
      final err = _validateAdminInput(
          nameCtrl.text, userCtrl.text, passCtrl.text, a, true);
      if (err != null) {
        _showSnack(err, isError: true);
        return;
      }
      final oldUser = a.username;
      a.name = nameCtrl.text.trim();
      a.username = userCtrl.text.trim();
      a.phone = phoneCtrl.text.trim();
      final passChanged = passCtrl.text.trim().isNotEmpty;
      if (passChanged) {
        a.password = PasswordSecurityUtil.hashPassword(passCtrl.text.trim());
      }
      if (passChanged || oldUser != a.username) {
        for (final r in _store.adminSessions) {
          if (r.account == oldUser) r.isActive = false;
        }
      }
      _addLog(
        category: 'admin_ops',
        monthKey: _selectedMonthFilter,
        title: 'تعديل بيانات مسؤول — ${a.name}',
        details: 'عدّل المالك بيانات المسؤول ${a.name}'
            '${oldUser != a.username ? ' | اسم المستخدم: $oldUser ← ${a.username}' : ''}'
            '${passChanged ? ' | تم تغيير كلمة المرور' : ''}.',
        actor: 'المالك',
      );
    }
    await _saveStore();
    if (mounted) setState(() {});
    _showSnack('تم الحفظ.');
  }
}
