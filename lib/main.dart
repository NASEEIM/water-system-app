import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const DawadiyaApp());
}

const List<String> kMonths2026 = [
  'يناير 2026',
  'فبراير 2026',
  'مارس 2026',
  'أبريل 2026',
  'مايو 2026',
  'يونيو 2026',
  'يوليو 2026',
  'أغسطس 2026',
  'سبتمبر 2026',
  'أكتوبر 2026',
  'نوفمبر 2026',
  'ديسمبر 2026',
];

const List<String> kArabicWeekdays = [
  'الاثنين',
  'الثلاثاء',
  'الأربعاء',
  'الخميس',
  'الجمعة',
  'السبت',
  'الأحد',
];

String formatFullTimestamp(DateTime dt) {
  final dayName = kArabicWeekdays[(dt.weekday - 1).clamp(0, 6)];
  final y = dt.year.toString().padLeft(4, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  return '$dayName • $y-$m-$d • $hh:$mm';
}

String utcGreeting() {
  final utcHour = DateTime.now().toUtc().hour;
  return utcHour < 12 ? 'صباح الخير' : 'مساء الخير';
}

/// معايير وهيكلة جاهزة لربط الواتساب والرد الذكي / الذكاء الاصطناعي لاحقاً
class SupportAndAiConfig {
  final String supportPhone;
  final bool aiEnabled;
  final String aiProvider;
  final String invoiceQueryPromptTemplate;

  const SupportAndAiConfig({
    this.supportPhone = '',
    this.aiEnabled = false,
    this.aiProvider = 'webhook_ai',
    this.invoiceQueryPromptTemplate =
        'أجب باختصار ودقة عن استعلام العميل بخصوص فاتورة العداد وبيانات السداد من قاعدة بيانات الداودية.',
  });

  Map<String, dynamic> toJson() => {
        'supportPhone': supportPhone,
        'aiEnabled': aiEnabled,
        'aiProvider': aiProvider,
        'invoiceQueryPromptTemplate': invoiceQueryPromptTemplate,
      };

  factory SupportAndAiConfig.fromJson(Map<String, dynamic> json) {
    return SupportAndAiConfig(
      supportPhone: (json['supportPhone'] ?? '').toString(),
      aiEnabled: json['aiEnabled'] == true,
      aiProvider: (json['aiProvider'] ?? 'webhook_ai').toString(),
      invoiceQueryPromptTemplate: (json['invoiceQueryPromptTemplate'] ??
              'أجب باختصار ودقة عن استعلام العميل بخصوص فاتورة العداد وبيانات السداد من قاعدة بيانات الداودية.')
          .toString(),
    );
  }
}

class StaffAccount {
  final String username;
  String password;

  StaffAccount({required this.username, required this.password});

  Map<String, dynamic> toJson() => {
        'username': username,
        'password': password,
      };

  factory StaffAccount.fromJson(Map<String, dynamic> json) => StaffAccount(
        username: (json['username'] ?? '').toString(),
        password: (json['password'] ?? '').toString(),
      );
}

class MeterRecord {
  final String id;
  String clientName; // اسم العميل / صاحب العداد
  String meterUsername; // العداد (اسم المستخدم للعميل)
  String meterNumber; // رقم العداد
  String phone;
  String password;
  double previousReading;
  double currentReading;
  double tariffPerUnit;
  List<String> billedMonths;
  Set<String> paidMonths;
  double lastPaidAmount;
  String lastPaidDate;
  String createdMonth;
  String createdAt;

  MeterRecord({
    required this.id,
    required this.clientName,
    required this.meterUsername,
    required this.meterNumber,
    this.phone = '',
    this.password = '1111',
    this.previousReading = 0,
    this.currentReading = 0,
    this.tariffPerUnit = 3.5,
    List<String>? billedMonths,
    Set<String>? paidMonths,
    this.lastPaidAmount = 0,
    this.lastPaidDate = '-',
    this.createdMonth = 'ديسمبر 2026',
    String? createdAt,
  })  : billedMonths = billedMonths ?? ['ديسمبر 2026'],
        paidMonths = paidMonths ?? <String>{},
        createdAt = createdAt ?? formatFullTimestamp(DateTime.now());

  double get consumption {
    final diff = currentReading - previousReading;
    return diff > 0 ? diff : 0;
  }

  double get baseAmount => consumption * tariffPerUnit;

  double amountForMonth(String month) {
    if (!billedMonths.contains(month)) return 0;
    final perMonth = baseAmount > 0
        ? baseAmount / (billedMonths.isEmpty ? 1 : billedMonths.length)
        : 35.0;
    return double.parse(perMonth.toStringAsFixed(2));
  }

  double get totalBilledAmount {
    double sum = 0;
    for (final m in billedMonths) {
      sum += amountForMonth(m);
    }
    return double.parse(sum.toStringAsFixed(2));
  }

  double get totalPaidAmount {
    double sum = 0;
    for (final m in paidMonths) {
      if (billedMonths.contains(m)) {
        sum += amountForMonth(m);
      }
    }
    return double.parse(sum.toStringAsFixed(2));
  }

  double get totalUnpaidAmount {
    final rem = totalBilledAmount - totalPaidAmount;
    return rem > 0 ? double.parse(rem.toStringAsFixed(2)) : 0;
  }

  bool isMonthPaid(String month) => paidMonths.contains(month);

  List<String> get unpaidMonths =>
      billedMonths.where((m) => !paidMonths.contains(m)).toList();

  Map<String, dynamic> toJson() => {
        'id': id,
        'clientName': clientName,
        'meterUsername': meterUsername,
        'meterNumber': meterNumber,
        'phone': phone,
        'password': password,
        'previousReading': previousReading,
        'currentReading': currentReading,
        'tariffPerUnit': tariffPerUnit,
        'billedMonths': billedMonths,
        'paidMonths': paidMonths.toList(),
        'lastPaidAmount': lastPaidAmount,
        'lastPaidDate': lastPaidDate,
        'createdMonth': createdMonth,
        'createdAt': createdAt,
      };

  factory MeterRecord.fromJson(Map<String, dynamic> json) => MeterRecord(
        id: (json['id'] ?? '').toString(),
        clientName: (json['clientName'] ?? json['meterUsername'] ?? '').toString(),
        meterUsername: (json['meterUsername'] ?? '').toString(),
        meterNumber: (json['meterNumber'] ?? '').toString(),
        phone: (json['phone'] ?? '').toString(),
        password: (json['password'] ?? '1111').toString(),
        previousReading: (json['previousReading'] ?? 0).toDouble(),
        currentReading: (json['currentReading'] ?? 0).toDouble(),
        tariffPerUnit: (json['tariffPerUnit'] ?? 3.5).toDouble(),
        billedMonths: (json['billedMonths'] as List?)
                ?.map((e) => e.toString())
                .toList() ??
            ['ديسمبر 2026'],
        paidMonths: (json['paidMonths'] as List?)
                ?.map((e) => e.toString())
                .toSet() ??
            <String>{},
        lastPaidAmount: (json['lastPaidAmount'] ?? 0).toDouble(),
        lastPaidDate: (json['lastPaidDate'] ?? '-').toString(),
        createdMonth: (json['createdMonth'] ?? 'ديسمبر 2026').toString(),
        createdAt: (json['createdAt'] ?? formatFullTimestamp(DateTime.now()))
            .toString(),
      );
}

class AuditLogEntry {
  final String id;
  final String category; // 'general', 'password', 'meter', 'payment'
  final String monthKey;
  final String title;
  final String details;
  final String actor;
  final String timestamp;

  AuditLogEntry({
    required this.id,
    required this.category,
    required this.monthKey,
    required this.title,
    required this.details,
    required this.actor,
    required this.timestamp,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'category': category,
        'monthKey': monthKey,
        'title': title,
        'details': details,
        'actor': actor,
        'timestamp': timestamp,
      };

  factory AuditLogEntry.fromJson(Map<String, dynamic> json) => AuditLogEntry(
        id: (json['id'] ?? '').toString(),
        category: (json['category'] ?? 'general').toString(),
        monthKey: (json['monthKey'] ?? 'ديسمبر 2026').toString(),
        title: (json['title'] ?? '').toString(),
        details: (json['details'] ?? '').toString(),
        actor: (json['actor'] ?? 'النظام').toString(),
        timestamp: (json['timestamp'] ?? formatFullTimestamp(DateTime.now()))
            .toString(),
      );
}

class SecurityLockState {
  int failedAttempts;
  int escalationLevel; // 0: none, 1: 30m, 2: 60m, 3: 12h, 4: 24h
  DateTime? lockedUntil;

  SecurityLockState({
    this.failedAttempts = 0,
    this.escalationLevel = 0,
    this.lockedUntil,
  });

  bool get isLocked =>
      lockedUntil != null && DateTime.now().isBefore(lockedUntil!);

  Duration get remainingLock {
    if (!isLocked) return Duration.zero;
    return lockedUntil!.difference(DateTime.now());
  }

  Map<String, dynamic> toJson() => {
        'failedAttempts': failedAttempts,
        'escalationLevel': escalationLevel,
        'lockedUntil': lockedUntil?.toIso8601String(),
      };

  factory SecurityLockState.fromJson(Map<String, dynamic> json) =>
      SecurityLockState(
        failedAttempts: (json['failedAttempts'] ?? 0) as int,
        escalationLevel: (json['escalationLevel'] ?? 0) as int,
        lockedUntil: json['lockedUntil'] != null
            ? DateTime.tryParse(json['lockedUntil'].toString())
            : null,
      );
}

class DawadiyaStore {
  String ownerUsername = 'owner';
  String ownerPassword;
  List<StaffAccount> staffAccounts = [
    StaffAccount(username: 'staff1', password: '2222'),
  ];
  List<MeterRecord> meters = [];
  List<AuditLogEntry> logs = [];
  SupportAndAiConfig supportConfig = const SupportAndAiConfig();
  SecurityLockState securityLock = SecurityLockState();

  DawadiyaStore({String? ownerPassword})
      : ownerPassword = ownerPassword ?? '1234';

  Map<String, dynamic> toJson() => {
        'ownerUsername': ownerUsername,
        'ownerPassword': ownerPassword,
        'staffAccounts': staffAccounts.map((e) => e.toJson()).toList(),
        'meters': meters.map((e) => e.toJson()).toList(),
        'logs': logs.map((e) => e.toJson()).toList(),
        'supportConfig': supportConfig.toJson(),
        'securityLock': securityLock.toJson(),
      };

  factory DawadiyaStore.fromJson(Map<String, dynamic> json) {
    final s = DawadiyaStore(
      ownerPassword: (json['ownerPassword'] ?? '1234').toString(),
    );
    s.ownerUsername = (json['ownerUsername'] ?? 'owner').toString();
    if (json['staffAccounts'] is List) {
      s.staffAccounts = (json['staffAccounts'] as List)
          .map((e) => StaffAccount.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }
    if (json['meters'] is List) {
      s.meters = (json['meters'] as List)
          .map((e) => MeterRecord.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }
    if (json['logs'] is List) {
      s.logs = (json['logs'] as List)
          .map((e) => AuditLogEntry.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }
    if (json['supportConfig'] is Map) {
      s.supportConfig = SupportAndAiConfig.fromJson(
        Map<String, dynamic>.from(json['supportConfig']),
      );
    }
    if (json['securityLock'] is Map) {
      s.securityLock = SecurityLockState.fromJson(
        Map<String, dynamic>.from(json['securityLock']),
      );
    }
    return s;
  }
}

class DawadiyaApp extends StatelessWidget {
  const DawadiyaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'الداودية',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF0E6BA8),
        scaffoldBackgroundColor: const Color(0xFFF3F7FA),
        fontFamily: 'Roboto',
      ),
      builder: (context, child) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const DawadiyaControllerScreen(),
    );
  }
}

/// شريط متحرك ساري يعرض الآية الكريمة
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
      _position += 1.2;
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
      height: 36,
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0A2540), Color(0xFF134E78), Color(0xFF0A2540)],
        ),
        border: Border(
          bottom: BorderSide(color: Colors.amber.withOpacity(0.35), width: 1),
        ),
      ),
      child: SingleChildScrollView(
        controller: _scrollController,
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              repeatedText,
              maxLines: 1,
              softWrap: false,
              style: const TextStyle(
                color: Color(0xFFFFE599),
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// خلفية راقية مشتركة للتطبيق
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

enum UserRoleType { none, owner, staff, client }

class SessionInfo {
  final UserRoleType role;
  final String displayName;
  final String username;
  final MeterRecord? clientMeter;

  const SessionInfo({
    required this.role,
    required this.displayName,
    required this.username,
    this.clientMeter,
  });
}

class DawadiyaControllerScreen extends StatefulWidget {
  const DawadiyaControllerScreen({super.key});

  @override
  State<DawadiyaControllerScreen> createState() => _DawadiyaControllerScreenState();
}

class _DawadiyaControllerScreenState extends State<DawadiyaControllerScreen> {
  static const String _storageKey = 'dawadiya_system_store_v2026';
  DawadiyaStore _store = DawadiyaStore();
  bool _loading = true;
  SessionInfo? _session;
  Timer? _lockTicker;

  // Login controllers
  final TextEditingController _userCtrl = TextEditingController();
  final TextEditingController _passCtrl = TextEditingController();
  bool _changePassAfterAuth = false;

  // Navigation & filters
  int _navIndex = 0; // 0: العدادات والسداد, 1: الإيرادات والأرشيف, 2: سجل الرقابة
  String _selectedMonthFilter = 'ديسمبر 2026';
  bool _revenueAllMonths = false;
  String _revenueSpecificMonth = 'ديسمبر 2026';
  String _searchQuery = '';
  String _auditMonthFilter = 'الكل';
  bool _onlyPasswordLogs = false;

  @override
  void initState() {
    super.initState();
    _loadStore();
    _lockTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _store.securityLock.isLocked) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _lockTicker?.cancel();
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadStore() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        _store = DawadiyaStore.fromJson(decoded);
      } catch (_) {
        _store = DawadiyaStore();
      }
    } else {
      _addLog(
        category: 'general',
        monthKey: 'ديسمبر 2026',
        title: 'تهيئة نظام الداودية (2026)',
        details:
            'تم تهيئة نظام الداودية لعام 2026 مع الحفظ المحلي وإدارة المالك والعمال والعملاء وسجل الرقابة.',
        actor: 'النظام',
      );
      await _saveStore(persistOnly: true);
    }
    if (mounted) {
      setState(() => _loading = false);
    }
  }

  Future<void> _saveStore({bool persistOnly = false}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, jsonEncode(_store.toJson()));
    if (!persistOnly && mounted) {
      setState(() {});
    }
  }

  void _addLog({
    required String category,
    required String monthKey,
    required String title,
    required String details,
    required String actor,
  }) {
    _store.logs.insert(
      0,
      AuditLogEntry(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        category: category,
        monthKey: monthKey,
        title: title,
        details: details,
        actor: actor,
        timestamp: formatFullTimestamp(DateTime.now()),
      ),
    );
  }

  String _formatDuration(Duration d) {
    final hours = d.inHours;
    final mins = d.inMinutes.remainder(60);
    final secs = d.inSeconds.remainder(60);
    if (hours > 0) {
      return '$hours ساعة و $mins دقيقة و $secs ثانية';
    }
    return '$mins دقيقة و $secs ثانية';
  }

  Duration _lockDurationForLevel(int level) {
    switch (level) {
      case 1:
        return const Duration(minutes: 30);
      case 2:
        return const Duration(minutes: 60);
      case 3:
        return const Duration(hours: 12);
      default:
        return const Duration(hours: 24);
    }
  }

  Future<void> _handleLogin() async {
    final lock = _store.securityLock;
    if (lock.isLocked) {
      _showSnack(
        'تم إيقاف الدخول مؤقتاً. الوقت المتبقي: ${_formatDuration(lock.remainingLock)}',
        isError: true,
      );
      return;
    }

    final u = _userCtrl.text.trim();
    final p = _passCtrl.text;

    if (u.isEmpty || p.isEmpty) {
      _showSnack('يرجى إدخال اسم المستخدم وكلمة المرور.', isError: true);
      return;
    }

    SessionInfo? matched;

    if (u == _store.ownerUsername && p == _store.ownerPassword) {
      matched = SessionInfo(
        role: UserRoleType.owner,
        displayName: 'المالك',
        username: u,
      );
    } else {
      for (final st in _store.staffAccounts) {
        if (u == st.username && p == st.password) {
          matched = SessionInfo(
            role: UserRoleType.staff,
            displayName: 'عامل / مساعد (${st.username})',
            username: st.username,
          );
          break;
        }
      }
      if (matched == null) {
        for (final m in _store.meters) {
          if ((u == m.meterUsername || u == m.meterNumber) && p == m.password) {
            matched = SessionInfo(
              role: UserRoleType.client,
              displayName: m.clientName,
              username: m.meterUsername,
              clientMeter: m,
            );
            break;
          }
        }
      }
    }

    if (matched == null) {
      lock.failedAttempts += 1;
      if (lock.failedAttempts < 3) {
        final remaining = 3 - lock.failedAttempts;
        await _saveStore();
        _showSnack(
          'بيانات الدخول غير صحيحة. محاولة رقم ${lock.failedAttempts} من 3 — متبقي لك $remaining محاولات.',
          isError: true,
        );
      } else {
        lock.escalationLevel = (lock.escalationLevel + 1).clamp(1, 4);
        final dur = _lockDurationForLevel(lock.escalationLevel);
        lock.lockedUntil = DateTime.now().add(dur);
        lock.failedAttempts = 0;

        _addLog(
          category: 'general',
          monthKey: _selectedMonthFilter,
          title: 'تنبيه أمني: حظر دخول مؤقت',
          details:
              'تم تجاوز المحاولات الخاطئة (المستوى ${lock.escalationLevel}) للمستخدم "$u" وتم منعه لمدة ${_formatDuration(dur)}.',
          actor: 'النظام الأمني',
        );
        await _saveStore();
        _showSnack(
          'تم تجاوز المحاولات المسموحة! تم منع التسجيل لمدة ${_formatDuration(dur)}.',
          isError: true,
        );
      }
      return;
    }

    // نجاح التحقق: تصفير محاولات الفشل
    lock.failedAttempts = 0;
    lock.lockedUntil = null;
    await _saveStore(persistOnly: true);

    if (_changePassAfterAuth) {
      final newPass = await _promptNewPassword(matched.displayName);
      if (newPass != null && newPass.isNotEmpty) {
        if (matched.role == UserRoleType.owner) {
          _store.ownerPassword = newPass;
        } else if (matched.role == UserRoleType.staff) {
          final st = _store.staffAccounts
              .firstWhere((e) => e.username == matched!.username);
          st.password = newPass;
        } else if (matched.role == UserRoleType.client &&
            matched.clientMeter != null) {
          matched.clientMeter!.password = newPass;
        }
        _addLog(
          category: 'password',
          monthKey: _selectedMonthFilter,
          title: 'تغيير كلمة المرور بعد التحقق',
          details:
              'قام الحساب (${matched.displayName} - ${matched.username}) بتغيير كلمة المرور وحفظها.',
          actor: matched.displayName,
        );
        await _saveStore();
      }
    }

    _passCtrl.clear();
    setState(() {
      _session = matched;
      _navIndex = 0;
    });

    final greeting = 'مرحبا ${matched.displayName} ${utcGreeting()}';
    _showSnack(greeting);
  }

  Future<String?> _promptNewPassword(String userLabel) async {
    final ctrl = TextEditingController();
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text('تغيير كلمة المرور — $userLabel'),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'كلمة المرور الجديدة',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('حفظ'),
          ),
        ],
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

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: RoyalBackground(
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }

    return Column(
      children: [
        const QuranMarqueeBanner(
          text:
              'تعالى: ﴿وَجَعَلْنَا مِنَ الْمَاءِ كُلَّ شَيْءٍ حَيٍّ أَفَلَا يُؤْمِنُونَ﴾',
        ),
        Expanded(
          child: _session == null ? _buildLoginScaffold() : _buildMainScaffold(),
        ),
      ],
    );
  }

  Widget _buildLoginScaffold() {
    final isLocked = _store.securityLock.isLocked;
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A2540),
        foregroundColor: Colors.white,
        centerTitle: true,
        title: const Text(
          'الداودية — إدارة المياه',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: RoyalBackground(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                children: [
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0E6BA8).withOpacity(0.12),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.water_drop,
                      size: 46,
                      color: Color(0xFF0E6BA8),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'الداودية',
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0A2540),
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'مرحبا عزيزي العميل يمكنك ادخل اسم المستخدم الخاص بك وكلمة المرور',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14.5,
                      color: Color(0xFF334E68),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Card(
                    elevation: 3,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (isLocked)
                            Container(
                              padding: const EdgeInsets.all(12),
                              margin: const EdgeInsets.only(bottom: 14),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFEDEA),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: const Color(0xFFB3261E),
                                ),
                              ),
                              child: Text(
                                'تم حظر الدخول مؤقتاً. الوقت المتبقي: ${_formatDuration(_store.securityLock.remainingLock)}',
                                style: const TextStyle(
                                  color: Color(0xFFB3261E),
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          TextField(
                            controller: _userCtrl,
                            enabled: !isLocked,
                            decoration: const InputDecoration(
                              labelText: 'اسم المستخدم',
                              prefixIcon: Icon(Icons.person_outline),
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: _passCtrl,
                            enabled: !isLocked,
                            obscureText: true,
                            decoration: const InputDecoration(
                              labelText: 'كلمة المرور',
                              prefixIcon: Icon(Icons.lock_outline),
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 8),
                          CheckboxListTile(
                            value: _changePassAfterAuth,
                            onChanged: isLocked
                                ? null
                                : (v) => setState(
                                      () => _changePassAfterAuth = v ?? false,
                                    ),
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: const Text(
                              'تغيير كلمة المرور بعد التحقق',
                              style: TextStyle(fontSize: 13.5),
                            ),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            height: 48,
                            child: FilledButton.icon(
                              onPressed: isLocked ? null : _handleLogin,
                              icon: const Icon(Icons.login),
                              label: const Text(
                                'دخول إلى النظام',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: OutlinedButton.icon(
                      onPressed: _openSupportDialog,
                      icon: const Icon(Icons.support_agent),
                      label: const Text(
                        'الدعم الفني',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _openSupportDialog() {
    final cfg = _store.supportConfig;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.support_agent, color: Color(0xFF0E6BA8)),
            SizedBox(width: 8),
            Text('الدعم الفني — الداودية'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              cfg.supportPhone.trim().isEmpty
                  ? 'رقم الدعم الفني: لم يتم إرفاق رقم بعد (يمكن إرفاقه من إعدادات المالك).'
                  : 'رقم الدعم الفني / واتساب: ${cfg.supportPhone}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 10),
            Text(
              'حالة الرد الذكي / الذكاء الاصطناعي للاستعلام عن الفواتير: ${cfg.aiEnabled ? 'مفعّل' : 'جاهز للربط لاحقاً'}',
              style: const TextStyle(fontSize: 13, color: Colors.black87),
            ),
            const SizedBox(height: 6),
            Text(
              'المزوّد المهيأ: ${cfg.aiProvider}',
              style: const TextStyle(fontSize: 12.5, color: Colors.black54),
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

  Widget _buildMainScaffold() {
    final s = _session!;
    final isClient = s.role == UserRoleType.client;

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A2540),
        foregroundColor: Colors.white,
        title: Text(
          'الداودية — ${s.displayName}',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            tooltip: 'الدعم الفني',
            icon: const Icon(Icons.support_agent),
            onPressed: _openSupportDialog,
          ),
          IconButton(
            tooltip: 'تسجيل الخروج',
            icon: const Icon(Icons.logout),
            onPressed: () {
              setState(() {
                _session = null;
                _userCtrl.clear();
                _passCtrl.clear();
              });
            },
          ),
        ],
      ),
      body: RoyalBackground(
        child: isClient
            ? _buildClientView(s.clientMeter)
            : _buildAdminStaffBody(s),
      ),
      bottomNavigationBar: isClient
          ? null
          : NavigationBar(
              selectedIndex: _navIndex,
              onDestinationSelected: (idx) => setState(() => _navIndex = idx),
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.speed),
                  label: 'العدادات والسداد',
                ),
                NavigationDestination(
                  icon: Icon(Icons.analytics),
                  label: 'الإيرادات والأرشيف',
                ),
                NavigationDestination(
                  icon: Icon(Icons.history),
                  label: 'سجل الرقابة',
                ),
              ],
            ),
    );
  }

  Widget _buildClientView(MeterRecord? meter) {
    if (meter == null) {
      return const Center(child: Text('لا توجد بيانات مرتبطة بهذا العداد.'));
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'مرحبا ${meter.clientName} ${utcGreeting()}',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0A2540),
                  ),
                ),
                const Divider(height: 20),
                Text('اسم العميل: ${meter.clientName}'),
                Text('العداد (اسم المستخدم): ${meter.meterUsername}'),
                Text('رقم العداد: ${meter.meterNumber}'),
                Text('القراءة السابقة: ${meter.previousReading}'),
                Text('القراءة الحالية: ${meter.currentReading}'),
                Text('الاستهلاك: ${meter.consumption} م³'),
                Text('إجمالي الفواتير: ${meter.totalBilledAmount.toStringAsFixed(2)} ر.س'),
                Text('المسدد: ${meter.totalPaidAmount.toStringAsFixed(2)} ر.س'),
                Text(
                  'المتبقي المستحق: ${meter.totalUnpaidAmount.toStringAsFixed(2)} ر.س',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Color(0xFFB3261E),
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'حالة الأشهر المفوترة:',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: meter.billedMonths.map((m) {
                    final paid = meter.isMonthPaid(m);
                    return Chip(
                      label: Text(
                        '$m: ${paid ? 'مسدد' : 'غير مسدد'} (${meter.amountForMonth(m).toStringAsFixed(2)} ر.س)',
                      ),
                      backgroundColor: paid
                          ? Colors.green.withOpacity(0.15)
                          : Colors.orange.withOpacity(0.18),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAdminStaffBody(SessionInfo session) {
    if (_navIndex == 0) {
      return _buildMetersAndPaymentsTab(session);
    } else if (_navIndex == 1) {
      return _buildRevenueArchiveTab(session);
    } else {
      return _buildAuditTab();
    }
  }

  /// التبويب 1: العدادات والسداد مع الفلترة الشهرية والبحث وإضافة عداد حسب الشهر
  Widget _buildMetersAndPaymentsTab(SessionInfo session) {
    final filteredMeters = _store.meters.where((m) {
      final matchesMonth = _selectedMonthFilter == 'جميع الشهور' ||
          m.billedMonths.contains(_selectedMonthFilter) ||
          m.createdMonth == _selectedMonthFilter;
      final q = _searchQuery.trim().toLowerCase();
      final matchesQuery = q.isEmpty ||
          m.clientName.toLowerCase().contains(q) ||
          m.meterNumber.toLowerCase().contains(q) ||
          m.meterUsername.toLowerCase().contains(q);
      return matchesMonth && matchesQuery;
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
          child: Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: _selectedMonthFilter,
                          decoration: const InputDecoration(
                            labelText: 'فلترة الشهر (2026)',
                            border: OutlineInputBorder(),
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                          ),
                          items: ['جميع الشهور', ...kMonths2026]
                              .map(
                                (m) => DropdownMenuItem(
                                  value: m,
                                  child: Text(m),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) {
                              setState(() => _selectedMonthFilter = v);
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      FilledButton.icon(
                        onPressed: () => _openAddMeterDialog(
                          session,
                          defaultMonth: _selectedMonthFilter == 'جميع الشهور'
                              ? 'ديسمبر 2026'
                              : _selectedMonthFilter,
                        ),
                        icon: const Icon(Icons.add),
                        label: const Text('إضافة عداد'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    decoration: const InputDecoration(
                      labelText: 'بحث باسم العميل أو رقم العداد أو اسم المستخدم',
                      prefixIcon: Icon(Icons.search),
                      border: OutlineInputBorder(),
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                    onChanged: (v) => setState(() => _searchQuery = v),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: filteredMeters.isEmpty
              ? const Center(
                  child: Text('لا توجد عدادات مطابقة للفلترة أو البحث الحالي.'),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 20),
                  itemCount: filteredMeters.length,
                  itemBuilder: (ctx, i) {
                    final m = filteredMeters[i];
                    final activeMonth = _selectedMonthFilter == 'جميع الشهور'
                        ? (m.billedMonths.isNotEmpty
                            ? m.billedMonths.last
                            : 'ديسمبر 2026')
                        : _selectedMonthFilter;
                    final monthPaid = m.isMonthPaid(activeMonth);
                    final monthAmt = m.amountForMonth(activeMonth);

                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    'العميل: ${m.clientName} — رقم العداد: ${m.meterNumber}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                                Chip(
                                  label: Text(monthPaid ? 'مسدد' : 'غير مسدد'),
                                  backgroundColor: monthPaid
                                      ? Colors.green.withOpacity(0.15)
                                      : Colors.red.withOpacity(0.14),
                                ),
                              ],
                            ),
                            Text('العداد (اسم المستخدم): ${m.meterUsername}'),
                            Text(
                              'القراءة السابقة: ${m.previousReading} | الحالية: ${m.currentReading} | الاستهلاك: ${m.consumption} م³',
                            ),
                            Text(
                              'الشهر المحدد ($activeMonth): ${monthAmt.toStringAsFixed(2)} ر.س | المتبقي الكلي: ${m.totalUnpaidAmount.toStringAsFixed(2)} ر.س',
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: () =>
                                      _openEditMeterDialog(session, m),
                                  icon: const Icon(Icons.edit, size: 18),
                                  label: const Text('تعديل العداد / الأشهر'),
                                ),
                                FilledButton.icon(
                                  onPressed: () => _toggleMonthPayment(
                                    session,
                                    m,
                                    activeMonth,
                                  ),
                                  icon: Icon(
                                    monthPaid
                                        ? Icons.undo
                                        : Icons.payments_outlined,
                                    size: 18,
                                  ),
                                  label: Text(
                                    monthPaid
                                        ? 'إلغاء سداد ($activeMonth)'
                                        : 'تسديد ($activeMonth)',
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _openAddMeterDialog(
    SessionInfo session, {
    required String defaultMonth,
  }) async {
    final clientNameCtrl = TextEditingController();
    final meterUserCtrl = TextEditingController();
    final meterNumCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final passCtrl = TextEditingController(text: '1111');
    final prevCtrl = TextEditingController(text: '0');
    final currCtrl = TextEditingController(text: '0');
    String chosenMonth = defaultMonth;
    final selectedMonths = <String>{defaultMonth};

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('أضف عداد وحساب عميل'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: clientNameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'اسم العميل',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: meterUserCtrl,
                  decoration: const InputDecoration(
                    labelText: 'العداد (اسم المستخدم للعميل)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: meterNumCtrl,
                  decoration: const InputDecoration(
                    labelText: 'رقم العداد',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'رقم التواصل',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: passCtrl,
                  decoration: const InputDecoration(
                    labelText: 'كلمة مرور العميل',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: prevCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'القراءة السابقة',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: currCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'القراءة الحالية',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: chosenMonth,
                  decoration: const InputDecoration(
                    labelText: 'شهر الإضافة',
                    border: OutlineInputBorder(),
                  ),
                  items: kMonths2026
                      .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      setLocal(() {
                        chosenMonth = v;
                        selectedMonths.add(v);
                      });
                    }
                  },
                ),
                const SizedBox(height: 8),
                const Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    'الأشهر المرفقة للفاتورة:',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                ),
                Wrap(
                  spacing: 6,
                  children: kMonths2026.map((m) {
                    final active = selectedMonths.contains(m);
                    return FilterChip(
                      label: Text(m, style: const TextStyle(fontSize: 11.5)),
                      selected: active,
                      onSelected: (sel) {
                        setLocal(() {
                          if (sel) {
                            selectedMonths.add(m);
                          } else if (selectedMonths.length > 1) {
                            selectedMonths.remove(m);
                          }
                        });
                      },
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () async {
                final cName = clientNameCtrl.text.trim();
                final mUser = meterUserCtrl.text.trim();
                final mNum = meterNumCtrl.text.trim();
                if (cName.isEmpty || mUser.isEmpty || mNum.isEmpty) {
                  _showSnack(
                    'يرجى إدخال اسم العميل، العداد (اسم المستخدم)، ورقم العداد.',
                    isError: true,
                  );
                  return;
                }
                final prev = double.tryParse(prevCtrl.text.trim()) ?? 0;
                final curr = double.tryParse(currCtrl.text.trim()) ?? 0;
                final rec = MeterRecord(
                  id: DateTime.now().microsecondsSinceEpoch.toString(),
                  clientName: cName,
                  meterUsername: mUser,
                  meterNumber: mNum,
                  phone: phoneCtrl.text.trim(),
                  password: passCtrl.text.trim().isEmpty
                      ? '1111'
                      : passCtrl.text.trim(),
                  previousReading: prev,
                  currentReading: curr,
                  billedMonths: selectedMonths.toList(),
                  createdMonth: chosenMonth,
                );
                _store.meters.add(rec);
                _addLog(
                  category: 'meter',
                  monthKey: chosenMonth,
                  title: 'تم فتح وإضافة عداد جديد — ${session.displayName}',
                  details:
                      'اسم العميل: ${rec.clientName} | العداد (اسم المستخدم): ${rec.meterUsername} | رقم العداد: ${rec.meterNumber} | الشهر: $chosenMonth | الأشهر المرفقة: ${rec.billedMonths.join("، ")} | القراءة السابقة: ${rec.previousReading} | الحالية: ${rec.currentReading} | المستحق: ${rec.totalUnpaidAmount.toStringAsFixed(2)} ر.س',
                  actor: session.displayName,
                );
                await _saveStore();
                if (mounted) Navigator.pop(ctx);
                _showSnack('تم إضافة العداد وحفظه بنجاح.');
              },
              child: const Text('حفظ وإضافة العداد'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openEditMeterDialog(
    SessionInfo session,
    MeterRecord meter,
  ) async {
    final nameCtrl = TextEditingController(text: meter.clientName);
    final prevCtrl = TextEditingController(text: meter.previousReading.toString());
    final currCtrl = TextEditingController(text: meter.currentReading.toString());
    final passCtrl = TextEditingController(text: meter.password);
    final monthsSet = meter.billedMonths.toSet();
    String monthToAdd = kMonths2026.firstWhere(
      (m) => !monthsSet.contains(m),
      orElse: () => 'ديسمبر 2026',
    );

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('تعديل بيانات العداد رقم ${meter.meterNumber}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'اسم العداد / اسم العميل',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: prevCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'القراءة السابقة',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: currCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'القراءة الحالية',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: passCtrl,
                  decoration: InputDecoration(
                    labelText: 'كلمة مرور حساب العميل (${meter.meterUsername})',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                const Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    'إضافة شهر / فاتورة للعداد:',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: monthToAdd,
                        decoration: const InputDecoration(
                          border: OutlineInputBorder(),
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                        ),
                        items: kMonths2026
                            .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setLocal(() => monthToAdd = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: () {
                        setLocal(() => monthsSet.add(monthToAdd));
                      },
                      child: const Text('+ إضافة شهر'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  children: kMonths2026.map((m) {
                    final inc = monthsSet.contains(m);
                    return FilterChip(
                      label: Text(m, style: const TextStyle(fontSize: 11.5)),
                      selected: inc,
                      onSelected: (sel) {
                        setLocal(() {
                          if (sel) {
                            monthsSet.add(m);
                          } else if (monthsSet.length > 1) {
                            monthsSet.remove(m);
                          }
                        });
                      },
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () async {
                final oldPass = meter.password;
                final newPass = passCtrl.text.trim().isEmpty
                    ? meter.password
                    : passCtrl.text.trim();
                meter.clientName = nameCtrl.text.trim().isEmpty
                    ? meter.clientName
                    : nameCtrl.text.trim();
                meter.previousReading =
                    double.tryParse(prevCtrl.text.trim()) ?? meter.previousReading;
                meter.currentReading =
                    double.tryParse(currCtrl.text.trim()) ?? meter.currentReading;
                meter.password = newPass;
                meter.billedMonths = monthsSet.toList();

                final targetMonth = meter.billedMonths.isNotEmpty
                    ? meter.billedMonths.last
                    : 'ديسمبر 2026';

                if (oldPass != newPass) {
                  _addLog(
                    category: 'password',
                    monthKey: targetMonth,
                    title: 'تعديل كلمة مرور عميل — ${session.displayName}',
                    details:
                        'تم تحديث كلمة مرور العداد رقم ${meter.meterNumber} (${meter.clientName} / ${meter.meterUsername}).',
                    actor: session.displayName,
                  );
                }

                _addLog(
                  category: 'meter',
                  monthKey: targetMonth,
                  title: 'تحديث بيانات العداد رقم ${meter.meterNumber} — ${session.displayName}',
                  details:
                      'العميل: ${meter.clientName} | العداد: ${meter.meterUsername} | السابقة: ${meter.previousReading} | الحالية: ${meter.currentReading} | الاستهلاك: ${meter.consumption} | الأشهر: ${meter.billedMonths.join("، ")} | المستحق: ${meter.totalUnpaidAmount.toStringAsFixed(2)} ر.س',
                  actor: session.displayName,
                );

                await _saveStore();
                if (mounted) Navigator.pop(ctx);
                _showSnack('تم حفظ وتوثيق تعديلات العداد.');
              },
              child: const Text('حفظ وتوثيق'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleMonthPayment(
    SessionInfo session,
    MeterRecord meter,
    String month,
  ) async {
    final alreadyPaid = meter.isMonthPaid(month);
    final amt = meter.amountForMonth(month);
    if (alreadyPaid) {
      meter.paidMonths.remove(month);
      _addLog(
        category: 'payment',
        monthKey: month,
        title: 'إلغاء سداد فاتورة — ${session.displayName}',
        details:
            'تم إلغاء سداد شهر $month للعميل ${meter.clientName} (عداد رقم ${meter.meterNumber}) بمبلغ ${amt.toStringAsFixed(2)} ر.س.',
        actor: session.displayName,
      );
    } else {
      if (!meter.billedMonths.contains(month)) {
        meter.billedMonths.add(month);
      }
      meter.paidMonths.add(month);
      meter.lastPaidAmount = amt;
      meter.lastPaidDate = formatFullTimestamp(DateTime.now());
      _addLog(
        category: 'payment',
        monthKey: month,
        title: 'تسديد فاتورة — ${session.displayName}',
        details:
            'قام العميل ${meter.clientName} (عداد رقم ${meter.meterNumber}) بسداد فاتورة شهر $month بمبلغ ${amt.toStringAsFixed(2)} ر.س.',
        actor: session.displayName,
      );
    }
    await _saveStore();
    _showSnack(
      alreadyPaid
          ? 'تم إلغاء سداد شهر $month.'
          : 'تم تسجيل سداد شهر $month بنجاح.',
    );
  }

  /// التبويب 2: أرشيف الحسابات والإيرادات الخاص بالمشروع + إعدادات المالك/الدعم
  Widget _buildRevenueArchiveTab(SessionInfo session) {
    final isOwner = session.role == UserRoleType.owner;
    final totalMetersCount = _store.meters.length;

    // الحسابات المسددة وغير المسددة لشهر محدد
    final paidMetersForMonth = _store.meters
        .where((m) => m.isMonthPaid(_revenueSpecificMonth))
        .toList();
    final unpaidMetersForMonth = _store.meters
        .where(
          (m) =>
              m.billedMonths.contains(_revenueSpecificMonth) &&
              !m.isMonthPaid(_revenueSpecificMonth),
        )
        .toList();

    double monthIncome = 0;
    double monthRemaining = 0;
    for (final m in _store.meters) {
      final amt = m.amountForMonth(_revenueSpecificMonth);
      if (m.isMonthPaid(_revenueSpecificMonth)) {
        monthIncome += amt;
      } else if (m.billedMonths.contains(_revenueSpecificMonth)) {
        monthRemaining += amt;
      }
    }

    double projectTotalBilled = 0;
    double projectTotalArrears = 0;
    if (_revenueAllMonths) {
      for (final m in _store.meters) {
        projectTotalBilled += m.totalBilledAmount;
        projectTotalArrears += m.totalUnpaidAmount;
      }
    } else {
      for (final m in _store.meters) {
        final amt = m.amountForMonth(_revenueSpecificMonth);
        projectTotalBilled += amt;
        if (m.billedMonths.contains(_revenueSpecificMonth) &&
            !m.isMonthPaid(_revenueSpecificMonth)) {
          projectTotalArrears += amt;
        }
      }
    }

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'أرشيف الحسابات والإيرادات — الداودية',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0A2540),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: _revenueSpecificMonth,
                  decoration: const InputDecoration(
                    labelText: 'اختر الشهر لعرض تفاصيله',
                    border: OutlineInputBorder(),
                  ),
                  items: kMonths2026
                      .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _revenueSpecificMonth = v);
                  },
                ),
                const SizedBox(height: 12),
                Text('مجموع عدد العدادات المسجلة بالنظام: $totalMetersCount'),
                Text(
                  'مجموع عدد الحسابات المسددة ($_revenueSpecificMonth): ${paidMetersForMonth.length}',
                ),
                Text(
                  'مجموع عدد العدادات التي لم تدفع ($_revenueSpecificMonth): ${unpaidMetersForMonth.length}',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Color(0xFFB3261E),
                  ),
                ),
                if (unpaidMetersForMonth.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  ...unpaidMetersForMonth.map(
                    (u) => Text(
                      '• صاحب العداد: ${u.clientName} — رقم العداد: ${u.meterNumber} (${u.amountForMonth(_revenueSpecificMonth).toStringAsFixed(2)} ر.س)',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                ],
                const Divider(height: 20),
                Text(
                  'مجموع الدخل لهذا الشهر ($_revenueSpecificMonth): ${monthIncome.toStringAsFixed(2)} ر.س',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  'مجموع المتبقي لهذا الشهر ($_revenueSpecificMonth): ${monthRemaining.toStringAsFixed(2)} ر.س',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment<bool>(
                            value: false,
                            label: Text('شهر منفصل'),
                          ),
                          ButtonSegment<bool>(
                            value: true,
                            label: Text('جميع الشهور'),
                          ),
                        ],
                        selected: {_revenueAllMonths},
                        onSelectionChanged: (sel) {
                          setState(() => _revenueAllMonths = sel.first);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'مجموع المشروع بالكامل (${_revenueAllMonths ? 'جميع الشهور' : _revenueSpecificMonth}): ${projectTotalBilled.toStringAsFixed(2)} ر.س',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                Text(
                  'مجموع المتأخرات بالكامل (${_revenueAllMonths ? 'جميع الشهور' : _revenueSpecificMonth}): ${projectTotalArrears.toStringAsFixed(2)} ر.س',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Color(0xFFB3261E),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (isOwner) ...[
          const SizedBox(height: 12),
          _buildOwnerSupportAndStaffCard(session),
        ],
      ],
    );
  }

  Widget _buildOwnerSupportAndStaffCard(SessionInfo session) {
    final phoneCtrl = TextEditingController(text: _store.supportConfig.supportPhone);
    final providerCtrl =
        TextEditingController(text: _store.supportConfig.aiProvider);
    bool aiEnabled = _store.supportConfig.aiEnabled;

    final staffUserCtrl = TextEditingController();
    final staffPassCtrl = TextEditingController();

    return StatefulBuilder(
      builder: (ctx, setLocal) => Card(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'إعدادات الدعم الفني والرد الذكي (خاص بالمالك)',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: phoneCtrl,
                decoration: const InputDecoration(
                  labelText: 'رقم الدعم الفني / واتساب',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: providerCtrl,
                decoration: const InputDecoration(
                  labelText: 'معيار / مزوّد الرد الذكي (AI / Webhook)',
                  border: OutlineInputBorder(),
                ),
              ),
              SwitchListTile(
                value: aiEnabled,
                onChanged: (v) => setLocal(() => aiEnabled = v),
                contentPadding: EdgeInsets.zero,
                title: const Text('تفعيل معيار الرد الذكي للاستعلام عن الفواتير'),
              ),
              FilledButton(
                onPressed: () async {
                  _store.supportConfig = SupportAndAiConfig(
                    supportPhone: phoneCtrl.text.trim(),
                    aiEnabled: aiEnabled,
                    aiProvider: providerCtrl.text.trim().isEmpty
                        ? 'webhook_ai'
                        : providerCtrl.text.trim(),
                  );
                  await _saveStore();
                  _showSnack('تم حفظ إعدادات الدعم الفني والذكاء الاصطناعي.');
                },
                child: const Text('حفظ إعدادات الدعم الفني'),
              ),
              const Divider(height: 24),
              const Text(
                'إدارة العمال والمساعدين',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: staffUserCtrl,
                decoration: const InputDecoration(
                  labelText: 'اسم مستخدم العامل أو المساعد',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: staffPassCtrl,
                decoration: const InputDecoration(
                  labelText: 'كلمة المرور للعامل أو المساعد',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  final u = staffUserCtrl.text.trim();
                  final p = staffPassCtrl.text.trim();
                  if (u.isEmpty || p.isEmpty) {
                    _showSnack('أدخل اسم المستخدم وكلمة المرور.', isError: true);
                    return;
                  }
                  _store.staffAccounts.add(StaffAccount(username: u, password: p));
                  _addLog(
                    category: 'general',
                    monthKey: _selectedMonthFilter,
                    title: 'إضافة عامل/مساعد — ${session.displayName}',
                    details: 'تمت إضافة حساب عامل/مساعد باسم المستخدم: $u.',
                    actor: session.displayName,
                  );
                  staffUserCtrl.clear();
                  staffPassCtrl.clear();
                  await _saveStore();
                  _showSnack('تمت إضافة العامل/المساعد.');
                },
                icon: const Icon(Icons.person_add),
                label: const Text('إضافة عامل أو مساعد'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// التبويب 3: سجل الرقابة مع أرشفة الأشهر السنوية وزر/قائمة تعديلات كلمات المرور
  Widget _buildAuditTab() {
    final entries = _store.logs.where((e) {
      final matchesMonth =
          _auditMonthFilter == 'الكل' || e.monthKey == _auditMonthFilter;
      final matchesPass = !_onlyPasswordLogs || e.category == 'password';
      return matchesMonth && matchesPass;
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
          child: Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  DropdownButtonFormField<String>(
                    value: _auditMonthFilter,
                    decoration: const InputDecoration(
                      labelText: 'أرشفة سجل الرقابة حسب الشهر (2026)',
                      border: OutlineInputBorder(),
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                    items: ['الكل', ...kMonths2026]
                        .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _auditMonthFilter = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: FilterChip(
                          label: const Text('تعديلات كلمات المرور'),
                          selected: _onlyPasswordLogs,
                          onSelected: (v) =>
                              setState(() => _onlyPasswordLogs = v),
                        ),
                      ),
                      if (_onlyPasswordLogs || _auditMonthFilter != 'الكل')
                        TextButton(
                          onPressed: () => setState(() {
                            _onlyPasswordLogs = false;
                            _auditMonthFilter = 'الكل';
                          }),
                          child: const Text('إعادة ضبط'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: entries.isEmpty
              ? const Center(child: Text('لا توجد سجلات مطابقة.'))
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 20),
                  itemCount: entries.length,
                  itemBuilder: (ctx, i) {
                    final item = entries[i];
                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.title,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text('الشهر: ${item.monthKey}'),
                            Text(item.details),
                            const SizedBox(height: 6),
                            Text(
                              item.timestamp,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.black54,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
