// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

/// الجلسات: الجوالات المسجّل دخولها
extension _SessionsPart on _DawadiyaControllerScreenState {
  // ---------------- الجلسات ----------------
  /// الأجهزة الحقيقية من السيرفر (صفحة مستقلة على الهيكل الجديد)
  Future<void> _openServerSessionsPage() => DevicesPage.open(context);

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
