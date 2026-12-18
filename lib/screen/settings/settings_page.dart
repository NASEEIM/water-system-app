// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

/// صفحة الإعدادات (العميل والموظف)
extension _SettingsPagePart on _DawadiyaControllerScreenState {
  // ---------------- الإعدادات ----------------
  Widget _buildSettingsPage(SessionInfo s) {
    final isClient = s.role == UserRoleType.client;
    final name = isClient
        ? (s.clientMeter?.clientName ?? s.displayName)
        : (s.staffAccount?.name ?? s.displayName);
    final sub = isClient
        ? 'رقم العداد: ${s.clientMeter?.meterNumber ?? ''}'
        : 'موظف قراءات';
    final soon = Text('قريباً',
        style: TextStyle(color: DawadiyaColors.muted, fontWeight: FontWeight.bold));
    return Column(
      children: [
        DawadiyaHeader(
            title: isClient ? 'الإعدادات' : 'إعدادات الموظف',
            subtitle: 'إدارة حسابك'),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 110),
            children: [
              // بطاقة الاسم: تفتح «معلوماتي» (العميل)
              GlassCard(
                onTap: isClient && s.clientMeter != null
                    ? () => _openMyInfoPage(s.clientMeter!)
                    : null,
                child: Row(
                  children: [
                    const CircleAvatar(
                      radius: 30,
                      backgroundColor: DawadiyaColors.deep,
                      child: Icon(Icons.person, color: Colors.white, size: 32),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(name,
                              style: TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w900,
                                  color: DawadiyaColors.text)),
                          Text(sub),
                          if (isClient)
                            Text('معلوماتي: الجوال، البريد، خلفية البطاقة',
                                style: TextStyle(fontSize: 12, color: DawadiyaColors.muted)),
                        ],
                      ),
                    ),
                    if (isClient) const Icon(Icons.chevron_left, color: DawadiyaColors.blue),
                  ],
                ),
              ),
              _settingsSection('حسابي'),
              if (isClient && s.clientMeter != null) ...[
                SettingsTile(
                  icon: Icons.account_balance_wallet,
                  title: 'محفظتي',
                  subtitle: 'الرصيد وشحن المحفظة',
                  trailing: Text(
                      '${s.clientMeter!.walletBalance.toStringAsFixed(2)} ر.ي',
                      style: const TextStyle(
                          fontWeight: FontWeight.w900, color: DawadiyaColors.blue)),
                  onTap: () => _openWalletPage(s.clientMeter!),
                ),
              ],
              if (s.role == UserRoleType.staff && s.staffAccount != null)
                SettingsTile(
                  icon: Icons.phone_android,
                  title: 'رقم جوالي',
                  subtitle: s.staffAccount!.phone.isEmpty
                      ? 'لم يُضف — يظهر في الفواتير التي تقرأها'
                      : '${s.staffAccount!.phone} — يظهر في الفواتير التي تقرأها',
                  onTap: () => _editStaffPhone(s.staffAccount!),
                ),
              _settingsSection('الأمان'),
              SettingsTile(
                icon: Icons.lock,
                title: 'الخصوصية والأمان',
                subtitle: isClient
                    ? 'كلمة المرور، رمز التحقق، البصمة، رمز الاستعادة'
                    : 'كلمة المرور، رمز التحقق، البصمة، الجلسات',
                onTap: () => _openAccountSecurityPage(s),
              ),
              _settingsSection('التطبيق'),
              if (isClient && s.clientMeter != null)
                SettingsTile(
                  icon: Icons.notifications,
                  title: 'الإشعارات',
                  subtitle: 'إشعارات المحفظة والفواتير داخل التطبيق',
                  trailing: s.clientMeter!.unreadNotifications > 0
                      ? CircleAvatar(
                          radius: 12,
                          backgroundColor: DawadiyaColors.danger,
                          child: Text('${s.clientMeter!.unreadNotifications}',
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 12)),
                        )
                      : null,
                  onTap: () => _openClientNotifications(s.clientMeter!),
                )
              else
                SettingsTile(
                  icon: Icons.notifications,
                  title: 'الإشعارات',
                  subtitle: 'تنبيهات التطبيق',
                  trailing: soon,
                ),
              if (isMobileDevice)
                SettingsTile(
                  icon: Icons.battery_alert_rounded,
                  title: 'الإشعارات ما توصل؟',
                  subtitle: 'خطوات بسيطة حسب نوع جوالك',
                  onTap: _openNotificationsHelp,
                ),
              SettingsTile(
                icon: Icons.info,
                title: 'معلومات التطبيق',
                subtitle: '$kProjectName • الإصدار ${_appVersionLabel()}',
                trailing: const SizedBox.shrink(),
              ),
              const SizedBox(height: 8),
              SettingsTile(
                icon: Icons.logout,
                title: 'تسجيل الخروج',
                subtitle: 'سيتم تسجيل خروجك من التطبيق',
                danger: true,
                onTap: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('تسجيل الخروج'),
                      content: const Text('هل تريد تسجيل الخروج؟'),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('إلغاء')),
                        FilledButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('خروج')),
                      ],
                    ),
                  );
                  if (ok == true) await _logout();
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _editStaffPhone(StaffAccount st) async {
    final ctrl = TextEditingController(text: st.phone);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('رقم جوالي'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: ctrl,
              keyboardType: TextInputType.phone,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                  labelText: 'رقم الجوال', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            Text(
              'سيظهر رقمك واسمك في خانة "المحصل" بفواتير الأشهر التي تسجّل قراءتها.',
              style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted),
            ),
          ],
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
    st.phone = ctrl.text.trim();
    _addLog(
      category: 'general',
      monthKey: _selectedMonthFilter,
      title: 'تحديث رقم جوال الموظف — ${st.name}',
      details: 'قام الموظف ${st.name} بتحديث رقم جواله إلى ${st.phone.isEmpty ? '(فارغ)' : st.phone}.',
      actor: 'موظف: ${st.name}',
    );
    await _saveStore();
    if (mounted) setState(() {});
    _showSnack('تم حفظ رقم جوالك.');
  }

  /// عنوان صغير يفصل مجموعات الإعدادات
  Widget _settingsSection(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 10, 8, 6),
        child: Text(t,
            style: const TextStyle(
                color: Color(0xFFBBDEFB), fontSize: 13.5, fontWeight: FontWeight.w800)),
      );

  // ------------------------------------------------ رمز التحقق الاختياري
}
