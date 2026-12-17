// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

/// معلوماتي: الجوال، البريد، خلفية البطاقة
extension _MyInfoPart on _DawadiyaControllerScreenState {
  // ---------------- معلوماتي الخاصة ----------------
  Future<void> _openMyInfoPage(MeterRecord meter) {
    final phoneCtrl = TextEditingController(text: meter.phone);
    return _pushThemedPage('معلوماتي الخاصة', 'بياناتك وخلفية بطاقتك', (setLocal) {
      Future<void> setBg({String image = '', String preset = ''}) async {
        meter.avatarImagePath = image;
        meter.avatarPreset = preset;
        await _saveStore(persistOnly: true);
        setLocal(() {});
        if (mounted) setState(() {});
      }

      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
        children: [
          _clientHeroCard(meter),
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('خلفية بطاقتي',
                    style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 15.5,
                        color: DawadiyaColors.text)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final path = await _pickImagePath(fromCamera: false);
                          if (path != null && path.isNotEmpty) await setBg(image: path);
                        },
                        icon: const Icon(Icons.photo_library_outlined, size: 18),
                        label: const Text('من الألبوم'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final path = await _pickImagePath(fromCamera: true);
                          if (path != null && path.isNotEmpty) await setBg(image: path);
                        },
                        icon: const Icon(Icons.photo_camera_outlined, size: 18),
                        label: const Text('الكاميرا'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text('أو اختر خلفية صنعانية:',
                    style: TextStyle(fontSize: 13, color: DawadiyaColors.muted)),
                const SizedBox(height: 8),
                SizedBox(
                  height: 86,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final p in kSanaaniPresets)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 8),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => setBg(preset: p.id),
                            child: Container(
                              width: 92,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: meter.avatarPreset == p.id
                                      ? DawadiyaColors.bright
                                      : Colors.transparent,
                                  width: 3,
                                ),
                              ),
                              child: ProfileBackground(
                                presetId: p.id,
                                borderRadius: BorderRadius.circular(11),
                                child: Center(
                                  child: Text('${p.emoji}\n${p.label}',
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.bold)),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (meter.avatarImagePath.isNotEmpty || meter.avatarPreset.isNotEmpty)
                  TextButton.icon(
                    onPressed: () => setBg(),
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: const Text('إزالة الخلفية'),
                  ),
              ],
            ),
          ),
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('بيانات التواصل',
                    style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 15.5,
                        color: DawadiyaColors.text)),
                const SizedBox(height: 10),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'رقم الجوال',
                    helperText: 'رقم جوالك سيظهر في فواتيرك',
                    prefixIcon: Icon(Icons.phone_android),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () async {
                    final newPhone = phoneCtrl.text.trim();
                    final newEmail = meter.email;
                    if (newEmail.isNotEmpty &&
                        !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(newEmail)) {
                      _showSnack('البريد الإلكتروني غير صحيح.', isError: true);
                      return;
                    }
                    if (newPhone.isNotEmpty && newPhone != meter.phone) {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('تنبيه'),
                          content: Text(
                              'رقم جوالك ($newPhone) سيظهر في فواتيرك المطبوعة والمرسلة، '
                              'ويستخدمه المشروع للتواصل معك. هل تريد المتابعة؟'),
                          actions: [
                            TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: const Text('إلغاء')),
                            FilledButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: const Text('موافق')),
                          ],
                        ),
                      );
                      if (ok != true) return;
                    }
                    meter.phone = newPhone;
                    meter.email = newEmail;
                    _addLog(
                      category: 'general',
                      monthKey: _selectedMonthFilter,
                      title: 'تحديث معلومات العميل — ${meter.clientName}',
                      details:
                          'العميل ${meter.clientName} (عداد ${meter.meterNumber}) حدّث بياناته | '
                          'الجوال: ${newPhone.isEmpty ? 'غير مرفق' : newPhone} | '
                          'البريد: ${newEmail.isEmpty ? 'غير مرفق' : newEmail}.',
                      actor: meter.clientName,
                    );
                    await _saveStore();
                    setLocal(() {});
                    _showSnack('تم حفظ معلوماتك.');
                  },
                  icon: const Icon(Icons.save),
                  label: const Text('حفظ'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          GlassCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  const Icon(Icons.alternate_email, color: DawadiyaColors.blue),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('البريد الإلكتروني',
                        style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 15.5,
                            color: DawadiyaColors.text)),
                  ),
                  if (meter.hasVerifiedEmail)
                    const Chip(
                      label: Text('مؤكد ✓'),
                      visualDensity: VisualDensity.compact,
                    ),
                ]),
                const SizedBox(height: 6),
                Text(
                  meter.hasVerifiedEmail
                      ? meter.email
                      : 'أضف بريدك عشان توصلك الإيصالات والإشعارات المهمة، '
                          'وتقدر تستعيد كلمة المرور لو نسيتها.',
                  style: TextStyle(fontSize: 13.5, color: DawadiyaColors.muted),
                ),
                const SizedBox(height: 10),
                FilledButton.tonalIcon(
                  onPressed: () async {
                    await _openEmailSetup(meter);
                    setLocal(() {});
                  },
                  icon: Icon(meter.hasVerifiedEmail ? Icons.edit : Icons.add),
                  label: Text(meter.hasVerifiedEmail ? 'تغيير البريد' : 'إضافة بريد'),
                ),
                if (meter.hasVerifiedEmail)
                  TextButton(
                    onPressed: () async {
                      final err = await _sync?.sendNow('email_remove', {});
                      if (err != null) {
                        _showSnack(err, isError: true);
                        return;
                      }
                      meter.email = '';
                      meter.emailVerified = '';
                      await _saveStore(persistOnly: true);
                      setLocal(() {});
                      _showSnack('انحذف بريدك، وما بتوصلك رسائل عليه.');
                    },
                    child: const Text('حذف البريد وإلغاء الاشتراك'),
                  ),
              ],
            ),
          ),
        ],
      );
    });
  }

  /// إضافة البريد: يوصله كود 6 أرقام، يكتبه وينحفظ البريد مؤكد
  Future<void> _openEmailSetup(MeterRecord meter) async {
    final sync = _sync;
    if (sync == null || !sync.loggedIn) {
      _showSnack('إضافة البريد تحتاج اتصال بالسيرفر.', isError: true);
      return;
    }
    final emailCtrl = TextEditingController(text: meter.email);
    final codeCtrl = TextEditingController();
    var sent = false;
    var busy = false;
    String? err;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          icon: const Icon(Icons.alternate_email, size: 34),
          title: Text(sent ? 'اكتب الكود' : 'إضافة بريد إلكتروني'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: emailCtrl,
                enabled: !sent,
                keyboardType: TextInputType.emailAddress,
                textDirection: TextDirection.ltr,
                decoration: const InputDecoration(
                  labelText: 'البريد',
                  border: OutlineInputBorder(),
                ),
              ),
              if (sent) ...[
                const SizedBox(height: 10),
                Text('أرسلنا كود من 6 أرقام لبريدك (شوف الرسائل غير المرغوبة لو ما لقيته).',
                    style: TextStyle(fontSize: 13, color: DawadiyaColors.muted)),
                const SizedBox(height: 8),
                TextField(
                  controller: codeCtrl,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 22, letterSpacing: 6, fontWeight: FontWeight.bold),
                  decoration: const InputDecoration(counterText: '', border: OutlineInputBorder()),
                ),
              ],
              if (err != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(err!, style: const TextStyle(color: DawadiyaColors.danger)),
                ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      setD(() {
                        busy = true;
                        err = null;
                      });
                      if (!sent) {
                        final e = await sync.sendNow(
                            'email_send_code', {'email': emailCtrl.text.trim()});
                        setD(() {
                          busy = false;
                          if (e == null) {
                            sent = true;
                          } else {
                            err = e;
                          }
                        });
                        return;
                      }
                      final e = await sync.sendNow('email_verify', {'code': codeCtrl.text.trim()});
                      if (e != null) {
                        setD(() {
                          busy = false;
                          err = e;
                        });
                        return;
                      }
                      meter.email = emailCtrl.text.trim().toLowerCase();
                      meter.emailVerified = meter.email;
                      await _saveStore(persistOnly: true);
                      if (ctx.mounted) Navigator.pop(ctx);
                      _showSnack('تم تأكيد بريدك ✅');
                      unawaited(sync.pull());
                    },
              child: Text(sent ? 'تأكيد' : 'أرسل الكود'),
            ),
          ],
        ),
      ),
    );
  }
}
