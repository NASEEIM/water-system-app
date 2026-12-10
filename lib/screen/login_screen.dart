// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../main.dart';

extension _LoginScreenPart on _DawadiyaControllerScreenState {
  // "تذكرني": يحفظ اسم العميل ورقم العداد فقط (كلمة المرور لا تُحفظ أبداً)
  Future<void> _loadRememberedLogin() async {
    final prefs = await SharedPreferences.getInstance();
    final name = prefs.getString(_kRememberName);
    final meter = prefs.getString(_kRememberMeter);
    if (!mounted) return;
    if (name != null && meter != null) {
      setState(() {
        _rememberMe = true;
        _clientNameCtrl.text = name;
        _meterNumCtrl.text = meter;
      });
    }
  }

  Future<void> _persistRememberedLogin(String name, String meter) async {
    final prefs = await SharedPreferences.getInstance();
    if (_rememberMe) {
      await prefs.setString(_kRememberName, name);
      await prefs.setString(_kRememberMeter, meter);
    } else {
      await prefs.remove(_kRememberName);
      await prefs.remove(_kRememberMeter);
    }
  }

  Widget _buildLoginScaffold() {
    final isLocked = _store.securityLock.isLocked;
    const fieldStyle = TextStyle(color: Colors.white, fontSize: 16);
    return Scaffold(
      backgroundColor: DawadiyaColors.navy,
      body: WaterBackground(
        child: SafeArea(
          child: Column(
            children: [
              // شريط ثابت للأزرار العلوية حتى لا يتداخل مع الشعار عند التمرير
              Container(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                decoration: BoxDecoration(
                  color: DawadiyaColors.navy,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.25),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    GlassChipButton(
                      label: 'دخول الموظف',
                      icon: Icons.person,
                      onPressed: isLocked ? null : _openEmployeeSwipeLogin,
                    ),
                    const Spacer(),
                    GlassChipButton(
                      label: 'دخول المسؤول',
                      icon: Icons.verified_user,
                      onPressed: isLocked ? null : _openAdminLoginSheet,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 18, 24, 24),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Center(child: DawadiyaLogo(size: 110)),
                          const SizedBox(height: 26),
                          if (isLocked)
                            Container(
                              padding: const EdgeInsets.all(12),
                              margin: const EdgeInsets.only(bottom: 14),
                              decoration: BoxDecoration(
                                color: DawadiyaColors.dangerBg,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Text(
                                'تم إيقاف محاولات الدخول مؤقتاً. الوقت المتبقي: ${_formatDuration(_store.securityLock.remainingLock)}',
                                style: TextStyle(
                                  color: DawadiyaColors.dangerText,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          TextField(
                            controller: _clientNameCtrl,
                            enabled: !isLocked,
                            style: fieldStyle,
                            textInputAction: TextInputAction.next,
                            decoration: pillField('اسم العميل', Icons.person),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: _meterNumCtrl,
                            keyboardType: TextInputType.number,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            enabled: !isLocked,
                            style: fieldStyle,
                            textInputAction: TextInputAction.next,
                            decoration: pillField('رقم العداد', Icons.speed),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: _passCtrl,
                            enabled: !isLocked,
                            obscureText: true,
                            style: fieldStyle,
                            onSubmitted: (_) =>
                                isLocked ? null : _handleCustomerLogin(),
                            decoration: pillField('كلمة المرور', Icons.lock),
                          ),
                          const SizedBox(height: 6),
                          Theme(
                            data: Theme.of(context).copyWith(
                              unselectedWidgetColor: Colors.white70,
                            ),
                            child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Checkbox(
                                      value: _rememberMe,
                                      side: const BorderSide(
                                          color: Colors.white70),
                                      onChanged: isLocked
                                          ? null
                                          : (v) => setState(
                                              () => _rememberMe = v ?? false),
                                    ),
                                    const Text('تذكرني',
                                        style: TextStyle(color: Colors.white)),
                                  ],
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Checkbox(
                                      value: _changePassAfterAuth,
                                      side: const BorderSide(
                                          color: Colors.white70),
                                      onChanged: isLocked
                                          ? null
                                          : (v) => setState(() =>
                                              _changePassAfterAuth = v ?? false),
                                    ),
                                    const Text('تغيير كلمة المرور بعد الدخول',
                                        style: TextStyle(
                                            color: Colors.white, fontSize: 13)),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                          PrimaryPillButton(
                            label: 'تسجيل الدخول',
                            icon: Icons.login,
                            onPressed: isLocked ? null : _handleCustomerLogin,
                          ),
                          if (_bioAccounts.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: const BorderSide(color: Colors.white70),
                                shape: const StadiumBorder(),
                                minimumSize: const Size.fromHeight(46),
                              ),
                              onPressed: isLocked ? null : _loginWithBiometric,
                              icon: const Icon(Icons.fingerprint),
                              label: const Text('الدخول بالبصمة'),
                            ),
                          ],
                          const SizedBox(height: 6),
                          TextButton(
                            onPressed:
                                isLocked ? null : _openForgotPasswordEmailDialog,
                            child: const Text(
                              'نسيت كلمة المرور؟',
                              style: TextStyle(
                                  color: Color(0xFFBBDEFB),
                                  fontWeight: FontWeight.w600),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Center(
                            child: GlassChipButton(
                              label: 'الدعم الفني وواتساب',
                              icon: Icons.support_agent,
                              onPressed: _openSupportDialog,
                            ),
                          ),
                          // ما يطلع شي والاتصال طبيعي، والتنبيه بس لو ما فيه اتصال
                          if (_serverMode && _netChecked && _sync?.online != true) ...[
                            const SizedBox(height: 8),
                            Center(
                              child: InkWell(
                                onTap: () async {
                                  await _sync?.testConnection();
                                  if (mounted) setState(() {});
                                },
                                child: const Padding(
                                  padding: EdgeInsets.all(4),
                                  child: Text('⚠️ ما فيه اتصال بالإنترنت الحين — اضغط لإعادة المحاولة',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(color: Color(0xFFFFCC80), fontSize: 12.5)),
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 22),
                          const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.verified_user_outlined,
                                  color: Colors.white70, size: 18),
                              SizedBox(width: 6),
                              Text('بياناتك آمنة معنا',
                                  style: TextStyle(color: Colors.white70)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openSupportDialog() {
    final cfg = _store.supportConfig;
    MeterRecord? matchedByPhone;
    if (_session?.role == UserRoleType.client &&
        _session?.clientMeter != null &&
        _session!.clientMeter!.phone.trim().isNotEmpty) {
      matchedByPhone = _session!.clientMeter;
    } else if (_store.meters.isNotEmpty) {
      for (final m in _store.meters) {
        if (!m.isArchived && m.phone.trim().isNotEmpty) {
          matchedByPhone = m;
          break;
        }
      }
    }

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.support_agent, color: Color(0xFF0E6BA8)),
            SizedBox(width: 8),
            Text('الدعم الفني وواتساب الداودية'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              cfg.whatsappNumber.trim().isNotEmpty
                  ? 'رقم واتساب التطبيق: ${cfg.whatsappNumber}'
                  : (cfg.supportPhone.trim().isEmpty
                      ? 'رقم الدعم الفني / واتساب: لم يتم إرفاق رقم بعد.'
                      : 'رقم الدعم الفني: ${cfg.supportPhone}'),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              matchedByPhone != null
                  ? 'التعرف التلقائي عبر رقم الجوال: تم التعرف على العميل (${matchedByPhone.clientName} — عداد ${matchedByPhone.meterNumber}) برقم الجوال (${matchedByPhone.phone}).'
                  : 'التعرف التلقائي عبر رقم الجوال: سيتعرف واتساب التطبيق على العميل تلقائياً بمجرد إرفاق رقم جواله في ملفه الشخصي.',
              style: TextStyle(fontSize: 12.5, color: DawadiyaColors.text),
            ),
            const SizedBox(height: 10),
            Text(
              'حالة الرد الذكي / الذكاء الاصطناعي للاستعلام عن الفواتير: ${cfg.aiEnabled ? 'مفعّل' : 'جاهز للربط لاحقاً'}',
              style: TextStyle(fontSize: 12.5, color: DawadiyaColors.muted),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إغلاق'),
          ),
        ],
      ),
    );
  }
}
