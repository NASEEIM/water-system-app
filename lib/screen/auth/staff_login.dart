// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

/// دخول الموظف/المحصّل
extension _StaffLoginPart on _DawadiyaControllerScreenState {
  Future<void> _openEmployeeSwipeLogin({String prefillUser = '', String prefillPass = ''}) async {
    await _loadStore();
    if (!mounted) return;

    if (_store.securityLock.isLocked) {
      _showSnack(
        'تم حظر جميع محاولات الدخول مؤقتاً. الوقت المتبقي: ${_formatDuration(_store.securityLock.remainingLock)}',
        isError: true,
      );
      return;
    }

    final userCtrl = TextEditingController(text: prefillUser);
    final passCtrl = TextEditingController(text: prefillPass);
    String? errorMsg;
    bool submitting = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final isLockedNow = _store.securityLock.isLocked;
          return Padding(
            padding: EdgeInsets.only(
              left: 18,
              right: 18,
              top: 18,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.badge_outlined, color: Color(0xFF0E6BA8)),
                    SizedBox(width: 8),
                    Text(
                      'دخول الموظف (محصّل)',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: DawadiyaColors.text,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'أدخل اسم المستخدم (عربي أو إنجليزي أو كلاهما مع أرقام ورموز) وكلمة المرور.',
                  style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted),
                ),
                const SizedBox(height: 14),
                if (isLockedNow)
                  Container(
                    padding: const EdgeInsets.all(10),
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: DawadiyaColors.tint(const Color(0xFFFFEDEA)),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFB3261E)),
                    ),
                    child: Text(
                      'تم حظر جميع محاولات الدخول مؤقتاً. الوقت المتبقي: ${_formatDuration(_store.securityLock.remainingLock)}',
                      style: const TextStyle(
                        color: Color(0xFFB3261E),
                        fontWeight: FontWeight.bold,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                TextField(
                  controller: userCtrl,
                  enabled: !isLockedNow,
                  decoration: const InputDecoration(
                    labelText: 'اسم المستخدم',
                    prefixIcon: Icon(Icons.person_outline),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: passCtrl,
                  enabled: !isLockedNow,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'كلمة المرور',
                    prefixIcon: Icon(Icons.lock_outline),
                    border: OutlineInputBorder(),
                  ),
                ),
                if (errorMsg != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    errorMsg!,
                    style: const TextStyle(
                      color: Color(0xFFB3261E),
                      fontWeight: FontWeight.bold,
                      fontSize: 12.5,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: (submitting || isLockedNow)
                      ? null
                      : () async {
                          setLocal(() {
                            submitting = true;
                            errorMsg = null;
                          });
                          await _loadStore();
                          final u = userCtrl.text.trim();
                          final p = passCtrl.text;
                          _lastLoginPassword = p;
                          final sLock = _lockFor('s:$u');
                          if (sLock.isLocked) {
                            setLocal(() {
                              submitting = false;
                              errorMsg = _lockedMsg(sLock);
                            });
                            return;
                          }

                          if (!isValidMultilingualUsername(u) || p.isEmpty) {
                            setLocal(() {
                              submitting = false;
                              errorMsg = 'يرجى إدخال اسم مستخدم صحيح وكلمة المرور.';
                            });
                            return;
                          }
                          if (!await _serverLogin(
                              type: 'staff',
                              password: p,
                              username: u,
                              onError: (m) => setLocal(() {
                                    submitting = false;
                                    errorMsg = m;
                                  }))) {
                            return;
                          }

                          final matchedStaff = await _matchAfterLogin<StaffAccount>(() {
                            for (final st in _store.staffAccounts) {
                              if (st.username.trim() == u &&
                                  PasswordSecurityUtil.verifyPassword(p, st.password)) {
                                return st;
                              }
                            }
                            return null;
                          });

                          if (matchedStaff == null) {
                            await _recordFailedAttempt('موظف: $u', key: 's:$u');
                            setLocal(() {
                              submitting = false;
                              errorMsg = sLock.isLocked
                                  ? _lockedMsg(sLock)
                                  : 'بيانات دخول الموظف غير صحيحة أو غير مسجلة.';
                            });
                            return;
                          }

                          if (!matchedStaff.isActive) {
                            setLocal(() {
                              submitting = false;
                              errorMsg =
                                  'تم إيقاف حساب هذا الموظف مؤقتاً من قبل المسؤول.';
                            });
                            return;
                          }

                          sLock.failedAttempts = 0;
                          sLock.escalationLevel = 0;
                          sLock.lockedUntil = null;
                          if (PasswordSecurityUtil.needsUpgrade(matchedStaff.password)) {
                            matchedStaff.password = PasswordSecurityUtil.hashPassword(p);
                          }
                          _addLog(
                            category: 'staff_ops',
                            monthKey: _selectedMonthFilter,
                            title: 'تسجيل دخول موظف (محصّل)',
                            details:
                                'دخول الموظف: ${matchedStaff.name} (${matchedStaff.username}) بوظيفة محصّل.',
                            actor: 'موظف: ${matchedStaff.name}',
                          );
                          await _saveStore(persistOnly: true);

                          if (ctx.mounted) Navigator.pop(ctx);
                          if (!mounted) return;
                          setState(() {
                            _session = SessionInfo(
                              role: UserRoleType.staff,
                              displayName: matchedStaff!.name.trim().isNotEmpty
                                  ? matchedStaff.name.trim()
                                  : matchedStaff.username.trim(),
                              username: matchedStaff.username.trim(),
                              staffAccount: matchedStaff,
                            );
                            _focusedMeter = null;
                            _lastBackPressAt = null;
                            _navIndex = 0;
                          });
                          _showSnack(
                            'مرحبا ${_session!.displayName} (محصّل) ${utcGreeting()}',
                          );
                          await _enforcePasswordChange();
                        },
                  icon: const Icon(Icons.login),
                  label: const Text('دخول إلى واجهة الموظف'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
