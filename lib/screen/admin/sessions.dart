// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

/// الجلسات: الجوالات المسجّل دخولها
extension _SessionsPart on _DawadiyaControllerScreenState {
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
}
