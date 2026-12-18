// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

// عناصر واجهة مشتركة: الرسائل، الحوارات، البطاقات

extension _CommonUiPart on _DawadiyaControllerScreenState {
  String _appVersionLabel() => _appVersion.isEmpty ? '…' : _appVersion;

  Future<String?> _pickImagePath({bool fromCamera = false}) async {
    // نسخة الكمبيوتر: الصور تنرفع من تطبيق الجوال (تنحفظ على الجهاز نفسه)
    if (kIsWeb) {
      _showSnack('إرفاق الصور من تطبيق الجوال.', isError: true);
      return null;
    }
    try {
      final XFile? picked = await _imagePicker.pickImage(
        // الكمبيوتر ما فيه كاميرا للعداد: يختار صورة من الملفات
        source: fromCamera && isMobileDevice ? ImageSource.camera : ImageSource.gallery,
        // ضغط الصورة: واضحة للقراءة وخفيفة للرفع للسيرفر
        imageQuality: 75,
        maxWidth: 1600,
        maxHeight: 1600,
      );
      if (picked == null) return null;
      return picked.path;
    } catch (e) {
      _showSnack('تعذر الوصول إلى الصور أو الكاميرا: $e', isError: true);
      return null;
    }
  }

  void _openFullImagePreview(String title, String imagePath) {
    final exists = fileExists(imagePath);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          title,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
        ),
        content: SizedBox(
          width: 520,
          child: exists
              ? InteractiveViewer(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.file(
                      File(imagePath),
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => const Padding(
                        padding: EdgeInsets.all(20),
                        child: Text('تعذر عرض الصورة المحددة.'),
                      ),
                    ),
                  ),
                )
              : const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'ملف الصورة غير متوفر على هذا الجهاز حالياً.',
                    textAlign: TextAlign.center,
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
    );
  }

  Widget _buildImageStrip({
    required String label,
    required List<String> imagePaths,
    required void Function(int index) onRemove,
  }) {
    if (imagePaths.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 6),
        child: Text(
          'لا توجد $label مرفقة بعد.',
          style: TextStyle(fontSize: 12, color: DawadiyaColors.muted),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: List.generate(imagePaths.length, (idx) {
          final path = imagePaths[idx];
          final exists = fileExists(path);
          return Stack(
            children: [
              InkWell(
                onTap: () => _openFullImagePreview('$label (${idx + 1})', path),
                child: Container(
                  width: 78,
                  height: 78,
                  decoration: BoxDecoration(
                    color: DawadiyaColors.tint(const Color(0xFFF0F6FC)),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFF0E6BA8).withOpacity(0.4)),
                  ),
                  child: exists
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(9),
                          child: Image.file(
                            File(path),
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Icon(
                              Icons.broken_image_outlined,
                              color: DawadiyaColors.muted,
                            ),
                          ),
                        )
                      : Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.image_not_supported_outlined,
                                size: 20, color: DawadiyaColors.muted),
                            const SizedBox(height: 2),
                            Text(
                              path.split('/').last.split('\\').last,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 9.5),
                            ),
                          ],
                        ),
                ),
              ),
              Positioned(
                top: 2,
                left: 2,
                child: InkWell(
                  onTap: () => onRemove(idx),
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: const BoxDecoration(
                      color: Color(0xFFB3261E),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.close,
                      size: 13,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          );
        }),
      ),
    );
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor:
            isError ? const Color(0xFFB3261E) : const Color(0xFF0E6BA8),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// سجل يخص المالك (دخول، خروج، عمليات): ما يظهر للمسؤولين
  bool _isOwnerTrace(String actor, String text) {
    final a = actor.trim();
    if (a == 'المالك' || a.startsWith('المالك:') || a.startsWith('المالك ')) return true;
    return text.contains('المالك') &&
        (text.contains('دخول') || text.contains('خروج') || text.contains('جلسة'));
  }

  String _actorLabel(SessionInfo session) {
    if (session.role == UserRoleType.admin) {
      return session.isOwner ? 'المالك' : 'المسؤول: ${session.displayName}';
    }
    return 'موظف: ${session.displayName}';
  }

  AdminLoginSession? _currentAdminSessionRecord() {
    final s = _session;
    if (s == null || s.role != UserRoleType.admin) return null;
    for (final r in _store.adminSessions) {
      if (r.sessionId == s.sessionId) return r;
    }
    return null;
  }

  Future<void> _checkAdminSessionExpiry() async {
    final rec = _currentAdminSessionRecord();
    if (rec == null) return;
    final ends = DateTime.tryParse(rec.endsAt);
    final ended = !rec.isActive || (ends != null && DateTime.now().isAfter(ends));
    if (!ended) return;
    rec.isActive = false;
    _addSecurityEvent(
      eventType: 'انتهاء جلسة',
      description: 'انتهت جلسة (${rec.account}) لوجود جلسة أحدث منذ 24 ساعة أو إنهائها يدوياً.',
    );
    await _logout();
    _showSnack('انتهت جلستك على هذا الجهاز. سجّل الدخول من جديد.', isError: true);
  }

  Future<void> _logout() async {
    // تذكيرات هذا الحساب ما تطلع لغيره على نفس الجوال
    LocalNotify.cancelGroup(LocalNotify.clientBase, size: 20);
    LocalNotify.cancelGroup(LocalNotify.offlineBase, size: 5);
    _clientTab = 0;
    _staffTab = 1;
    _invoiceFilter = 'all';
    final current = _session;
    if (current != null && current.role == UserRoleType.admin) {
      for (final s in _store.adminSessions) {
        if (s.sessionId == current.sessionId) {
          s.isActive = false;
          s.lastActivity = formatFullTimestamp(DateTime.now());
        }
      }
      // الدخول والخروج يُحفظان في السجل الأمني فقط (لا يظهران في الرقابة)
      _addSecurityEvent(
        eventType: 'تسجيل خروج',
        description: 'تم تسجيل خروج (${current.username}) من الجلسة.',
      );
      await _saveStore(persistOnly: true);
    } else if (current != null && current.role == UserRoleType.staff) {
      _addLog(
        category: 'staff_ops',
        monthKey: _selectedMonthFilter,
        title: 'تسجيل خروج موظف',
        details: 'قام الموظف (${current.displayName}) بتسجيل الخروج.',
        actor: 'موظف: ${current.displayName}',
      );
      await _saveStore(persistOnly: true);
    }
    await _sync?.logout();
    if (!mounted) return;
    setState(() {
      _session = null;
      _focusedMeter = null;
      _lastBackPressAt = null;
      _adminActiveModule = 'dashboard';
      _navIndex = 0;
      _passCtrl.clear();
    });
  }

  Future<void> _handleBackNavigation() async {
    if (_session == null) return;

    if (_focusedMeter != null) {
      setState(() {
        _focusedMeter = null;
        _lastBackPressAt = null;
      });
      return;
    }

    // مثل واتساب: الرجوع يطلع من التطبيق بدون تسجيل خروج (الإشعارات تبقى توصل).
    // تسجيل الخروج من زره في الإعدادات فقط.
    if (_navIndex != 0) {
      setState(() => _navIndex = 0);
      return;
    }
    _lastBackPressAt = null;
    await SystemNavigator.pop();
  }
}
