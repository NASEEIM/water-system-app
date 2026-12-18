import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:dawadiya_core/dawadiya_core.dart';
import 'package:dawadiya_core/api_client.dart' show ApiResponse;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'logic/billing_ledger.dart';
import 'logic/permissions_and_meters.dart';
import 'logic/auth_security.dart';
import 'export/invoice_export.dart';
import 'pages/staff_reading_screen.dart';
import 'theme/dawadiya_theme.dart';
import 'theme/sanaani_backgrounds.dart';
import 'logic/meter_import.dart';
import 'services/secure_store.dart';
import 'services/push_service.dart';
import 'services/server_sync.dart';
import 'services/windows_updater.dart';
import 'state/app_state.dart';
import 'platform/platform_utils.dart';
import 'platform/desktop_save.dart';
import 'services/device_identity.dart';
import 'services/app_update.dart';
import 'pages/assistant_screen.dart';
import 'pages/devices_page.dart';
import 'pages/messages_page.dart';
import 'services/biometric_login.dart';
import 'export/excel_export.dart';
import 'package:file_picker/file_picker.dart';
import 'dart:typed_data';
import 'services/storage_sync.dart';
import 'services/local_notify.dart';
import 'pages/guest_assistant_screen.dart';


export 'package:dawadiya_core/dawadiya_core.dart';

export 'state/app_state.dart' show AppState, SessionInfo, UserRoleType;

part 'screen/admin/admin_settings.dart';
part 'screen/admin/admin_shell.dart';
part 'screen/admin/admins_management.dart';
part 'screen/admin/announcements.dart';
part 'screen/admin/approvals_privacy.dart';
part 'screen/admin/audit_log.dart';
part 'screen/admin/control_center.dart';
part 'screen/admin/management_audit.dart';
part 'screen/admin/owner_tools.dart';
part 'screen/admin/project_settings.dart';
part 'screen/admin/reports.dart';
part 'screen/admin/sessions.dart';
part 'screen/admin/staff_management.dart';
part 'screen/app/app_update_ui.dart';
part 'screen/app/floating_support.dart';
part 'screen/app/windows_update.dart';
part 'screen/app/common_ui.dart';
part 'screen/app/shells.dart';
part 'screen/app/store_core.dart';
part 'screen/app/themed_page.dart';
part 'screen/auth/admin_lock.dart';
part 'screen/auth/admin_login.dart';
part 'screen/auth/client_login.dart';
part 'screen/auth/forgot_password.dart';
part 'screen/auth/login_screen.dart';
part 'screen/auth/login_security.dart';
part 'screen/auth/password_change.dart';
part 'screen/auth/pin.dart';
part 'screen/auth/staff_login.dart';
part 'screen/billing/invoice_dialog.dart';
part 'screen/billing/invoice_sheet.dart';
part 'screen/billing/payments.dart';
part 'screen/cash/collect_cash.dart';
part 'screen/cash/collections_log.dart';
part 'screen/client/client_dashboard.dart';
part 'screen/client/client_home.dart';
part 'screen/client/my_info.dart';
part 'screen/maintenance/expenses_page.dart';
part 'screen/meters/archive_page.dart';
part 'screen/meters/import_quick_add.dart';
part 'screen/meters/meter_add_dialog.dart';
part 'screen/meters/meter_history.dart';
part 'screen/meters/meter_replace.dart';
part 'screen/meters/meters_tab.dart';
part 'screen/meters/reading_dialog.dart';
part 'screen/revenue/collector_income.dart';
part 'screen/revenue/revenue_page.dart';
part 'screen/settings/notifications_help.dart';
part 'screen/settings/settings_page.dart';
part 'screen/staff/staff_workspace.dart';
part 'screen/wallet/client_wallet.dart';
part 'screen/wallet/wallet_admin.dart';

class DawadiyaServices {
  static final BillingLedgerService billing = BillingLedgerService();
  static final MetersRegistryService meters = MetersRegistryService();
  static final AuthSecurityService auth = AuthSecurityService();
  static final BackendStorageSyncService sync = BackendStorageSyncService(
    apiBaseUrl: 'https://api.example.com',
  );
}


Map<String, dynamic> applyInvoicePayment({
  required InvoiceLedgerRecord invoice,
  required num paymentInRiyals,
  required String collectorName,
  PaymentMethod method = PaymentMethod.cash,
  String referenceCode = 'PAY-AUTO',
  String? note,
}) {
  final int paymentHalalas = riyalsToHalalas(paymentInRiyals);
  final PaymentRecord paymentRecord = DawadiyaServices.billing.recordPayment(
    invoice: invoice,
    paidAmountHalalas: paymentHalalas,
    method: method,
    staffId: collectorName,
    referenceCode: referenceCode,
    note: note,
  );
  final int remainingHalalas =
      DawadiyaServices.billing.remainingHalalas(invoice);

  return {
    'invoice': invoice,
    'payment': paymentRecord,
    'remainingHalalas': remainingHalalas,
    'remainingText': halalasToRiyalsText(remainingHalalas),
  };
}

const String kDarkModePrefKey = 'dark_mode';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final prefs = await SharedPreferences.getInstance();
    DawadiyaTheme.dark.value = prefs.getBool(kDarkModePrefKey) ?? false;
  } catch (_) {}
  runApp(const DawadiyaApp());
}

ThemeData buildDawadiyaTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  return ThemeData(
    // نصوص المساعدة والأخطاء تنزل سطر ثاني بدل ما تنقطع
    inputDecorationTheme: const InputDecorationTheme(helperMaxLines: 3, errorMaxLines: 3),
    useMaterial3: true,
    brightness: brightness,
    colorSchemeSeed: DawadiyaColors.blue,
    scaffoldBackgroundColor:
        dark ? const Color(0xFF0B1426) : const Color(0xFFF3F7FA),
    fontFamily: 'Roboto',
    // أزرار موحّدة في كل التطبيق: كبسولة بالأزرق، والثانوية بإطار أزرق
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: DawadiyaColors.blue,
        foregroundColor: Colors.white,
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        textStyle: const TextStyle(fontWeight: FontWeight.bold),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: DawadiyaColors.blue,
        foregroundColor: Colors.white,
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontWeight: FontWeight.bold),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: dark ? DawadiyaColors.sky : DawadiyaColors.blue,
        side: BorderSide(
            color: dark ? DawadiyaColors.sky : DawadiyaColors.blue, width: 1.3),
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        textStyle: const TextStyle(fontWeight: FontWeight.bold),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: dark ? DawadiyaColors.sky : DawadiyaColors.blue,
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontWeight: FontWeight.bold),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        selectedBackgroundColor:
            dark ? const Color(0xFF1E3358) : const Color(0xFFE3F2FD),
        selectedForegroundColor: dark ? DawadiyaColors.sky : DawadiyaColors.blue,
      ),
    ),
    dialogTheme: DialogTheme(
      backgroundColor: dark ? const Color(0xFF162238) : null,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
  );
}

const String kInvoiceNameAr = 'مشروع مياه الداودية';
const String kInvoiceAddressAr = 'الحديدة - القناوص - الداودية';
const String kInvoiceNameEn = 'Aldawdia Water Project';
const String kInvoiceAddressEn = 'Alhodidah - Alqanawis - Aldawdia';


class DawadiyaApp extends StatelessWidget {
  const DawadiyaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: DawadiyaTheme.dark,
      builder: (context, dark, _) => MaterialApp(
      title: 'مياه الداودية',
      debugShowCheckedModeBanner: false,
      theme: buildDawadiyaTheme(Brightness.light),
      darkTheme: buildDawadiyaTheme(Brightness.dark),
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      builder: (context, child) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const DawadiyaControllerScreen(),
    ),
    );
  }
}

class QuranMarqueeBanner extends StatefulWidget {
  final String text;
  const QuranMarqueeBanner({super.key, required this.text});

  @override
  State<QuranMarqueeBanner> createState() => _QuranMarqueeBannerState();
}

class _QuranMarqueeBannerState extends State<QuranMarqueeBanner> {
  final ScrollController _scrollController = ScrollController();
  Timer? _timer;
  double _position = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 35), (_) {
      if (!_scrollController.hasClients) return;
      final maxExtent = _scrollController.position.maxScrollExtent;
      if (maxExtent <= 0) return;
      _position += 1.15;
      if (_position >= maxExtent) {
        _position = 0;
      }
      _scrollController.jumpTo(_position);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repeatedText =
        '${widget.text}     ✦     ${widget.text}     ✦     ${widget.text}';
    return Container(
      height: 40,
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [DawadiyaColors.text, Color(0xFF145374), DawadiyaColors.text],
        ),
        border: Border(
          bottom: BorderSide(
            color: const Color(0xFFFFD54F).withOpacity(0.55),
            width: 1.2,
          ),
        ),
      ),
      child: SingleChildScrollView(
        controller: _scrollController,
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Text(
              repeatedText,
              maxLines: 1,
              softWrap: false,
              style: const TextStyle(
                color: Color(0xFFFFF1A8),
                fontSize: 14.5,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.2,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class RoyalBackground extends StatelessWidget {
  final Widget child;
  const RoyalBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            Color(0xFFEAF2F8),
            Color(0xFFF6F9FC),
            Color(0xFFE2ECF5),
          ],
        ),
      ),
      child: child,
    );
  }
}

class DawadiyaControllerScreen extends StatefulWidget {
  const DawadiyaControllerScreen({super.key});

  @override
  State<DawadiyaControllerScreen> createState() =>
      _DawadiyaControllerScreenState();
}

class _DawadiyaControllerScreenState extends State<DawadiyaControllerScreen>
    with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _pausedAt = DateTime.now();
    if (state == AppLifecycleState.resumed) {
      _maybeLockAdmin(_pausedAt);
      // رجع للتطبيق بعد فترة = فتحة جديدة: التنبيهات الشغّالة تطلع مرة ثانية
      final p = _pausedAt;
      if (p != null && DateTime.now().difference(p) > const Duration(minutes: 10)) {
        _announcementsShown.clear();
      }
      _pausedAt = null;
      _sync?.resume();
      _checkForUpdate();
      _maybeShowAnnouncements();
    }
  }

  // البيانات المشتركة عند مدير البيانات (AppState)، والأسماء القديمة توصل لها
  final AppState _app = AppState.I;
  DawadiyaStore get _store => _app.store;
  set _store(DawadiyaStore v) => _app.store = v;
  SessionInfo? get _session => _app.session;
  set _session(SessionInfo? v) => _app.session = v;
  bool _loading = true;
  // المسؤول رجع للتطبيق بعد ما صغّره: مقفل لين البصمة أو رمز الجوال
  bool _adminLocked = false;
  bool _unlocking = false;
  Timer? _lockTicker;
  DateTime? _lastBackPressAt;
  MeterRecord? _focusedMeter;

  final TextEditingController _clientNameCtrl = TextEditingController();
  final TextEditingController _meterNumCtrl = TextEditingController();
  final TextEditingController _passCtrl = TextEditingController();
  bool _changePassAfterAuth = false;
  bool _rememberMe = false;
  int _navIndex = 0;
  int _clientTab = 0; // الرئيسية
  int _staffTab = 1; // الرئيسية
  String _invoiceFilter = 'all';
  String _selectedMonthFilter = 'ديسمبر 2026';
  // فلاتر الإيرادات: null = الكل (تبدأ بالسنة والشهر الحاليين)
  int? _revYear = DateTime.now().year;
  String? _revMonth = kArabicMonthNames[DateTime.now().month - 1];
  bool _revIncomeOpen = false; // تفصيل «الدخل» لكل محصّل
  String _revenueCategoryFilter = 'الكل';
  String _searchQuery = '';
  // فلاتر شاشة الموظف (تُحفظ ويتذكرها التطبيق)
  String? _staffZone;
  String? _staffSquare;
  bool _staffOnlyUnread = false;
  String _staffSearch = '';
  bool _staffFiltersLoaded = false;
  // فلاتر قائمة العدادات عند المسؤول
  String? _adminZone;
  String? _adminSquare;
  // صفحة العدادات: أزرار الفلترة ظاهرة أو مطوية (زر الفلتر جنب البحث)
  bool _metersControlsOpen = true;
  // عملاء لسا ما دخلوا التطبيق (على الكلمة المؤقتة مثل 1111)
  bool _onlyNeverLoggedIn = false;
  // فلاتر الرقابة: null = الكل
  // الافتراضي «الكل» (والاختيار ينحفظ)
  int? _auditYear;
  String? _auditMonth;
  int? _auditDay;
  Map<String, int>? _auditCounts;
  List<Map<String, dynamic>> _auditRecent = [];
  String _auditKey = '';
  bool _auditLoading = false;
  String? _auditError;
  bool _auditPrefsLoaded = false;
  String _auditSectionFilter = 'الكل';

  String _adminActiveModule = 'dashboard';

  // الربط بالسيرفر (اختياري): null حتى يجهز
  ServerSync? get _sync => _app.sync;
  set _sync(ServerSync? v) => _app.sync = v;
  AppUpdater? _updater;
  String _appVersion = '';
  bool _netChecked = false;
  bool _updatePromptShown = false;
  bool _forcedUpdateOpen = false;
  // شريط التحديث الاختياري تحت (مثل تيليجرام)
  final ValueNotifier<_UpdateBar?> _updBar = ValueNotifier<_UpdateBar?>(null);
  OverlayEntry? _updBarEntry;
  bool _announcementOpen = false;
  // التنبيهات اللي طلعت في هذي الفتحة، لكل حساب لحاله
  final Set<String> _announcementsShown = {};
  // آخر كلمة مرور دخل فيها (للبصمة ورمز الاستعادة) — في الذاكرة بس
  String? _lastLoginPassword;
  bool _bioOffered = false;
  bool _recoveryOffered = false;
  List<BiometricAccount> _bioAccounts = [];
  DateTime? _pausedAt;

  Future<void> _initServerSync() async {
    final sync = ServerSync(
      getStore: () => _store,
      setStore: (s) => _store = s,
      persistStore: () => _saveStore(persistOnly: true),
      onChanged: () {
        _refreshSyncedReferences();
        if (mounted) setState(() {});
        _maybeShowAnnouncements();
      },
      notify: (msg, {bool isError = false}) => _showSnack(msg, isError: isError),
    );
    sync.afterPull = () => _rescheduleReminders();
    sync.onSessionEnded = () async {
      if (_session == null || !mounted) return;
      await _logout();
      _showSnack('انتهت جلستك على هذا الجوال (انقفلت من جهاز ثاني أو انتهت مدتها). سجّل الدخول من جديد.',
          isError: true);
    };
    await sync.load();
    _sync = sync;
    _restoreSavedSession(sync);
    if (mounted && _loading) setState(() => _loading = false);
    if (sync.loggedIn) {
      sync.pull();
    } else if (sync.enabled) {
      sync.testConnection().then((_) {
        if (mounted) setState(() => _netChecked = true);
      });
    }
    _checkForUpdate();
  }

  bool get _serverMode => _sync?.enabled == true;

  /// العميل والموظف يبقون داخلين بعد قفل التطبيق (مثل واتساب) لين يسجلون خروج
  /// أو تنتهي جلستهم في السيرفر (30 يوم). المسؤول والمالك يدخلون كل مرة.
  void _restoreSavedSession(ServerSync sync) {
    if (_session != null || !sync.loggedIn) return;
    SessionInfo? s;
    if (sync.role == 'client' && sync.clientMeterId != null) {
      for (final m in _store.meters) {
        if (m.id == sync.clientMeterId && m.passwordChanged) {
          s = SessionInfo(
            role: UserRoleType.client,
            displayName: m.clientName,
            username: m.meterUsername,
            clientMeter: m,
          );
        }
      }
    } else if (sync.role == 'staff' && sync.username.isNotEmpty) {
      for (final st in _store.staffAccounts) {
        if (st.isActive && st.username.trim() == sync.username.trim()) {
          s = SessionInfo(
            role: UserRoleType.staff,
            displayName: st.name.trim().isNotEmpty ? st.name.trim() : st.username.trim(),
            username: st.username.trim(),
            staffAccount: st,
          );
        }
      }
    }
    if (s == null || !mounted) return;
    setState(() {
      _session = s;
      _focusedMeter = null;
      _navIndex = 0;
    });
  }

  /// بعد جلب بيانات السيرفر تُستبدل كائنات العدادات والحسابات بنسخ جديدة،
  /// فنربط الجلسة والعداد المفتوح بالنسخ الجديدة حتى تظهر التحديثات.
  void _refreshSyncedReferences() {
    _app.refreshSessionReferences();
    final f = _focusedMeter;
    if (f != null) {
      for (final m in _store.meters) {
        if (m.id == f.id) _focusedMeter = m;
      }
    }
  }

  /// إعداد الربط بالسيرفر (من شاشة الدخول أو الإعدادات)
  // ======================================================== الأمان بعد الدخول

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _app.saveHook = ({bool persistOnly = false}) => _saveStore(persistOnly: persistOnly);
    _app.toastHook = (msg, {bool isError = false}) => _showSnack(msg, isError: isError);
    _app.addListener(_onAppStateChanged);
    _loadStore().then((_) => _initServerSync());
    PackageInfo.fromPlatform().then((i) {
      if (mounted) setState(() => _appVersion = i.version);
    }).catchError((_) {});
    _refreshBioAccounts();
    _loadRememberedLogin();
    _lockTicker = Timer.periodic(const Duration(seconds: 1), (t) {
      if (mounted && _store.securityLock.isLocked) {
        setState(() {});
      }
      // انتهاء جلسة المسؤول القديمة بعد 24 ساعة من دخول جلسة أحدث
      if (t.tick % 30 == 0) _checkAdminSessionExpiry();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _app.removeListener(_onAppStateChanged);
    _lockTicker?.cancel();
    _sync?.dispose();
    _clientNameCtrl.dispose();
    _meterNumCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  /// صفحة مستقلة غيّرت البيانات: نعيد الرسم
  void _onAppStateChanged() {
    if (mounted) setState(() {});
  }

  final ImagePicker _imagePicker = ImagePicker();

  @override
  Widget build(BuildContext context) {
    if (_adminLocked && _session?.role == UserRoleType.admin) return _adminLockScreen();
    if (_loading) {
      return const Scaffold(
        body: RoyalBackground(
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }

    return PopScope(
      canPop: _session == null,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _handleBackNavigation();
      },
      child: SafeArea(
        top: true,
        bottom: false,
        child: Column(
          children: [
            // الآية تظهر في صفحة تسجيل الدخول فقط
            if (_session == null)
              const QuranMarqueeBanner(
              text:
                  'تعالى: ﴿وَجَعَلْنَا مِنَ الْمَاءِ كُلَّ شَيْءٍ حَيٍّ أَفَلَا يُؤْمِنُونَ﴾',
            ),
            Expanded(
              child: _session == null
                  // نسخة الكمبيوتر: نموذج الدخول في الوسط بعرض مناسب
                  ? ColoredBox(
                      color: DawadiyaColors.navy,
                      child: WideCenter(maxWidth: 560, child: _buildLoginScaffold()),
                    )
                  : _buildMainScaffold(),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------- موافقة المالك على العمليات الحساسة ----------------
  bool _executingApproval = false;
}

const String _storageKey = 'dawadiya_system_store_v2026_v20';

const _kRememberName = 'remember_client_name';

const _kRememberMeter = 'remember_meter_number';

const _reportKindLabels = {
  'outage': 'انقطاع الموية',
  'leak': 'تسريب',
  'meter': 'عطل في العداد',
  'bill': 'اعتراض على فاتورة',
  'other': 'أخرى',
};

String _reportStatusLabel(Object? s) => switch (s) {
      'in_progress' => 'قيد العمل 🟠',
      'resolved' => 'تم الحل ✅',
      _ => 'جديد 🔴',
    };

Color _announcementColor(String kind) => switch (kind) {
      'outage' => const Color(0xFFC62828),
      'maintenance' => const Color(0xFFEF6C00),
      _ => const Color(0xFF1565C0),
    };

IconData _announcementIcon(String kind) => switch (kind) {
      'outage' => Icons.report_problem,
      'maintenance' => Icons.engineering,
      _ => Icons.campaign,
    };

bool _isAdminOwnPasswordLog(AuditLogEntry e) =>
    e.category == 'password' &&
    e.title == 'تغيير كلمة المرور' &&
    (e.actor == 'المالك' || e.actor.startsWith('المسؤول'));

// أقسام الرقابة: الاسم ← شرط التصنيف
final Map<String, bool Function(AuditLogEntry)> _auditSections = {
  'الكل': (_) => true,
  'تسجيل العدادات': (e) => e.category == 'meter_add',
  'أرشفة العدادات': (e) => e.category == 'meter_archive',
  'تعديلات كلمات المرور': (e) => e.category == 'password',
  'السداد': (e) => e.category == 'payment' || e.category == 'wallet_recharge',
  'القراءات': (e) => e.category == 'meter_edit' || e.category == 'meter_replace',
  'الصيانة': (e) => e.title.contains('صيانة'),
  'الموظفين': (e) => e.title.contains('موظف'),
  'المسؤولين': (e) => e.actor.startsWith('المسؤول:'),
};

// ===================================================================
// واجهة الموظف: عمله إدخال القراءات فقط
// ===================================================================
const _kStaffZoneKey = 'staff_filter_zone';

const _kStaffSquareKey = 'staff_filter_square';

const _kStaffUnreadKey = 'staff_filter_unread';
