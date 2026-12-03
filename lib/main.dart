import 'package:flutter/material.dart';

void main() {
  runApp(const DawadiyaWaterApp());
}

class DawadiyaWaterApp extends StatelessWidget {
  const DawadiyaWaterApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'مشروع الدوادية - نظام إدارة المياه',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0277BD)),
        useMaterial3: true,
        fontFamily: 'Roboto',
      ),
      home: const Directionality(
        textDirection: TextDirection.rtl,
        child: WelcomeAndLoginScreen(),
      ),
    );
  }
}

enum UserRole { owner, staff, client }

class MeterAccount {
  final String meterNumber;
  final String clientName;
  final bool hasWhatsApp;
  double previousReading;
  double currentReading;
  double lastPaymentAmount;
  String lastPaymentDate;
  double remainingBalance;
  final List<String> inboxNotifications;

  MeterAccount({
    required this.meterNumber,
    required this.clientName,
    required this.hasWhatsApp,
    required this.previousReading,
    required this.currentReading,
    required this.lastPaymentAmount,
    required this.lastPaymentDate,
    required this.remainingBalance,
    List<String>? inboxNotifications,
  }) : inboxNotifications = inboxNotifications ?? [];

  double get consumption =>
      (currentReading - previousReading) < 0 ? 0 : (currentReading - previousReading);
}

class AuditLogEntry {
  final String timestamp;
  final String actorRole;
  final String actionType;
  final String details;

  AuditLogEntry({
    required this.timestamp,
    required this.actorRole,
    required this.actionType,
    required this.details,
  });
}

class AppState extends ChangeNotifier {
  double unitPrice = 3.5;

  final Map<UserRole, String> rolePasswords = {
    UserRole.owner: '1234',
    UserRole.staff: '2222',
    UserRole.client: '1111',
  };

  final List<MeterAccount> accounts = [
    MeterAccount(
      meterNumber: '1001',
      clientName: 'سالم الدوادية',
      hasWhatsApp: true,
      previousReading: 120,
      currentReading: 145,
      lastPaymentAmount: 80.0,
      lastPaymentDate: '2026-11-15',
      remainingBalance: 87.5,
      inboxNotifications: ['تم إصدار فاتورة شهر نوفمبر.'],
    ),
    MeterAccount(
      meterNumber: '1002',
      clientName: 'فهد العتيبي',
      hasWhatsApp: false,
      previousReading: 200,
      currentReading: 230,
      lastPaymentAmount: 100.0,
      lastPaymentDate: '2026-11-10',
      remainingBalance: 105.0,
      inboxNotifications: ['تنبيه داخلي: يرجى مراجعة الرصيد المتبقي.'],
    ),
    MeterAccount(
      meterNumber: '1003',
      clientName: 'مها الحربي',
      hasWhatsApp: true,
      previousReading: 85,
      currentReading: 95,
      lastPaymentAmount: 35.0,
      lastPaymentDate: '2026-11-20',
      remainingBalance: 0.0,
      inboxNotifications: ['رصيدك مسدد بالكامل.'],
    ),
  ];

  final List<AuditLogEntry> auditLogs = [
    AuditLogEntry(
      timestamp: '2026-12-01 09:15',
      actorRole: 'المالك',
      actionType: 'تهيئة النظام',
      details: 'اعتماد سعر الوحدة الافتراضي 3.5 ر.س وتفعيل سجل الرقابة.',
    ),
  ];

  String _nowStamp() {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${now.year}-${two(now.month)}-${two(now.day)} ${two(now.hour)}:${two(now.minute)}';
  }

  String roleLabel(UserRole role) {
    switch (role) {
      case UserRole.owner:
        return 'المالك';
      case UserRole.staff:
        return 'الموظف (إدارة / استقبال)';
      case UserRole.client:
        return 'العميل';
    }
  }

  bool verifyPassword(UserRole role, String input) {
    return rolePasswords[role] == input.trim();
  }

  void updatePassword(UserRole role, String newPassword) {
    final clean = newPassword.trim();
    if (clean.isEmpty) return;
    rolePasswords[role] = clean;
    auditLogs.insert(
      0,
      AuditLogEntry(
        timestamp: _nowStamp(),
        actorRole: roleLabel(role),
        actionType: 'تغيير كلمة المرور',
        details: 'تم تحديث كلمة المرور الخاصة بدور (${roleLabel(role)}).',
      ),
    );
    notifyListeners();
  }

  void updateUnitPrice(double newPrice, UserRole actor) {
    if (newPrice <= 0) return;
    final oldPrice = unitPrice;
    unitPrice = newPrice;
    auditLogs.insert(
      0,
      AuditLogEntry(
        timestamp: _nowStamp(),
        actorRole: roleLabel(actor),
        actionType: 'تعديل سعر الوحدة',
        details: 'تغيير سعر الوحدة من $oldPrice إلى $newPrice ر.س.',
      ),
    );
    notifyListeners();
  }

  void updateMeterReadings(
    MeterAccount account,
    double prev,
    double curr,
    UserRole actor,
  ) {
    account.previousReading = prev;
    account.currentReading = curr;
    final calculatedDue = account.consumption * unitPrice;
    account.remainingBalance = calculatedDue;
    auditLogs.insert(
      0,
      AuditLogEntry(
        timestamp: _nowStamp(),
        actorRole: roleLabel(actor),
        actionType: 'تحديث بيانات العداد',
        details:
            'العداد ${account.meterNumber} (${account.clientName}): السابقة $prev، الحالية $curr، الاستهلاك ${account.consumption.toStringAsFixed(1)}، المستحق ${calculatedDue.toStringAsFixed(2)} ر.س.',
      ),
    );
    _deliverNotice(
      account,
      'تحديث قراءة العداد رقم ${account.meterNumber}: الاستهلاك ${account.consumption.toStringAsFixed(1)} م³ والمستحق ${account.remainingBalance.toStringAsFixed(2)} ر.س.',
    );
    notifyListeners();
  }

  void recordCashPayment(
    MeterAccount account,
    double amount,
    UserRole actor,
  ) {
    if (amount <= 0) return;
    account.lastPaymentAmount = amount;
    account.lastPaymentDate = _nowStamp().split(' ').first;
    account.remainingBalance = (account.remainingBalance - amount).clamp(0, double.infinity);
    auditLogs.insert(
      0,
      AuditLogEntry(
        timestamp: _nowStamp(),
        actorRole: roleLabel(actor),
        actionType: 'تسجيل سداد كاش',
        details:
            'استلام مبلغ ${amount.toStringAsFixed(2)} ر.س نقداً للعداد ${account.meterNumber} (${account.clientName}) — المتبقي ${account.remainingBalance.toStringAsFixed(2)} ر.س.',
      ),
    );
    _deliverNotice(
      account,
      'تم تأكيد سداد مبلغ ${amount.toStringAsFixed(2)} ر.س للعداد ${account.meterNumber}. المتبقي: ${account.remainingBalance.toStringAsFixed(2)} ر.س.',
    );
    notifyListeners();
  }

  void addMeterAccount(
    String meterNumber,
    String clientName,
    bool hasWhatsApp,
    double prev,
    double curr,
    double balance,
    UserRole actor,
  ) {
    accounts.add(
      MeterAccount(
        meterNumber: meterNumber.trim(),
        clientName: clientName.trim(),
        hasWhatsApp: hasWhatsApp,
        previousReading: prev,
        currentReading: curr,
        lastPaymentAmount: 0,
        lastPaymentDate: 'لم يتم الدفع بعد',
        remainingBalance: balance,
        inboxNotifications: ['تم فتح حساب العداد رقم ${meterNumber.trim()}.'],
      ),
    );
    auditLogs.insert(
      0,
      AuditLogEntry(
        timestamp: _nowStamp(),
        actorRole: roleLabel(actor),
        actionType: 'إضافة عداد جديد',
        details: 'إضافة العداد ${meterNumber.trim()} باسم ${clientName.trim()}.',
      ),
    );
    notifyListeners();
  }

  void _deliverNotice(MeterAccount account, String message) {
    if (account.hasWhatsApp) {
      account.inboxNotifications.insert(0, '[واتساب] $message');
    } else {
      account.inboxNotifications.insert(0, '[صندوق الإشعارات الداخلي] $message');
    }
  }

  MeterAccount? lookupMeter(String meterNo) {
    final clean = meterNo.trim();
    try {
      return accounts.firstWhere((a) => a.meterNumber == clean);
    } catch (_) {
      return null;
    }
  }
}

final AppState appState = AppState();

class WelcomeAndLoginScreen extends StatefulWidget {
  const WelcomeAndLoginScreen({super.key});

  @override
  State<WelcomeAndLoginScreen> createState() => _WelcomeAndLoginScreenState();
}

class _WelcomeAndLoginScreenState extends State<WelcomeAndLoginScreen> {
  UserRole selectedRole = UserRole.owner;
  final TextEditingController passwordController = TextEditingController();
  final TextEditingController newPasswordController = TextEditingController();
  bool changePasswordOnLogin = false;
  String? errorMessage;

  void _handleLogin() {
    final currentPass = passwordController.text;
    if (!appState.verifyPassword(selectedRole, currentPass)) {
      setState(() {
        errorMessage =
            'كلمة المرور غير صحيحة لهذا الدور (الافتراضية: المالك 1234 | الموظف 2222 | العميل 1111).';
      });
      return;
    }

    if (changePasswordOnLogin && newPasswordController.text.trim().isNotEmpty) {
      appState.updatePassword(selectedRole, newPasswordController.text);
    }

    setState(() {
      errorMessage = null;
      passwordController.clear();
      newPasswordController.clear();
      changePasswordOnLogin = false;
    });

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => Directionality(
          textDirection: TextDirection.rtl,
          child: MainDashboardScreen(role: selectedRole),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('مشروع الدوادية — إدارة المياه'),
        centerTitle: true,
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.water_drop, size: 60, color: Color(0xFF0277BD)),
                const SizedBox(height: 12),
                const Text(
                  'مرحباً بك في مشروع الدوادية',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                const Text(
                  'نظام متكامل لإدارة العدادات، الفواتير، السداد، وسجل الرقابة',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, color: Colors.black54),
                ),
                const SizedBox(height: 24),
                Card(
                  elevation: 2,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'اختر نوع الحساب للدخول',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                        const SizedBox(height: 12),
                        SegmentedButton<UserRole>(
                          segments: const [
                            ButtonSegment(value: UserRole.owner, label: Text('المالك')),
                            ButtonSegment(value: UserRole.staff, label: Text('الموظف')),
                            ButtonSegment(value: UserRole.client, label: Text('العميل')),
                          ],
                          selected: {selectedRole},
                          onSelectionChanged: (set) {
                            setState(() {
                              selectedRole = set.first;
                              errorMessage = null;
                            });
                          },
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: passwordController,
                          obscureText: true,
                          decoration: const InputDecoration(
                            labelText: 'كلمة المرور',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.lock),
                          ),
                        ),
                        const SizedBox(height: 10),
                        CheckboxListTile(
                          value: changePasswordOnLogin,
                          contentPadding: EdgeInsets.zero,
                          title: const Text('تغيير كلمة المرور بعد التحقق'),
                          onChanged: (val) {
                            setState(() {
                              changePasswordOnLogin = val ?? false;
                            });
                          },
                        ),
                        if (changePasswordOnLogin) ...[
                          const SizedBox(height: 8),
                          TextField(
                            controller: newPasswordController,
                            obscureText: true,
                            decoration: const InputDecoration(
                              labelText: 'كلمة المرور الجديدة',
                              border: OutlineInputBorder(),
                              prefixIcon: Icon(Icons.key),
                            ),
                          ),
                        ],
                        if (errorMessage != null) ...[
                          const SizedBox(height: 10),
                          Text(
                            errorMessage!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.red, fontSize: 13),
                          ),
                        ],
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: _handleLogin,
                          icon: const Icon(Icons.login),
                          label: const Text('دخول إلى النظام'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const Directionality(
                          textDirection: TextDirection.rtl,
                          child: ReceptionWhatsAppLookupScreen(),
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.chat),
                  label: const Text('واتساب الجيران — استعلام سريع برقم العداد'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class MainDashboardScreen extends StatefulWidget {
  final UserRole role;
  const MainDashboardScreen({super.key, required this.role});

  @override
  State<MainDashboardScreen> createState() => _MainDashboardScreenState();
}

class _MainDashboardScreenState extends State<MainDashboardScreen> {
  int currentIndex = 0;

  @override
  void initState() {
    super.initState();
    appState.addListener(_onStateChanged);
  }

  @override
  void dispose() {
    appState.removeListener(_onStateChanged);
    super.dispose();
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final tabs = _buildTabsForRole();

    return Scaffold(
      appBar: AppBar(
        title: Text('مشروع الدوادية — ${appState.roleLabel(widget.role)}'),
        actions: [
          IconButton(
            tooltip: 'واتساب الجيران',
            icon: const Icon(Icons.support_agent),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const Directionality(
                    textDirection: TextDirection.rtl,
                    child: ReceptionWhatsAppLookupScreen(),
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: tabs[currentIndex].page,
      bottomNavigationBar: NavigationBar(
        selectedIndex: currentIndex,
        onDestinationSelected: (idx) => setState(() => currentIndex = idx),
        destinations: tabs
            .map(
              (t) => NavigationDestination(
                icon: Icon(t.icon),
                label: t.label,
              ),
            )
            .toList(),
      ),
    );
  }

  List<_NavTab> _buildTabsForRole() {
    if (widget.role == UserRole.owner) {
      return [
        _NavTab('الإعدادات والأسعار', Icons.settings, OwnerSettingsTab(actor: widget.role)),
        _NavTab('العدادات والسداد', Icons.speed, MetersAndPaymentsTab(actor: widget.role)),
        _NavTab('سجل الرقابة', Icons.history, const AuditLogTab()),
      ];
    } else if (widget.role == UserRole.staff) {
      return [
        _NavTab('العدادات والسداد', Icons.speed, MetersAndPaymentsTab(actor: widget.role)),
        _NavTab('سجل الرقابة', Icons.history, const AuditLogTab()),
      ];
    } else {
      return [
        _NavTab('حسابي والإشعارات', Icons.person, const ClientPortalTab()),
      ];
    }
  }
}

class _NavTab {
  final String label;
  final IconData icon;
  final Widget page;
  _NavTab(this.label, this.icon, this.page);
}

class OwnerSettingsTab extends StatefulWidget {
  final UserRole actor;
  const OwnerSettingsTab({super.key, required this.actor});

  @override
  State<OwnerSettingsTab> createState() => _OwnerSettingsTabState();
}

class _OwnerSettingsTabState extends State<OwnerSettingsTab> {
  late final TextEditingController priceController;
  UserRole targetRole = UserRole.staff;
  final TextEditingController rolePasswordController = TextEditingController();

  @override
  void initState() {
    super.initState();
    priceController = TextEditingController(text: appState.unitPrice.toString());
  }

  @override
  Widget build(BuildContext context) {
    final totalBalance =
        appState.accounts.fold<double>(0, (sum, item) => sum + item.remainingBalance);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'إعدادات التسعير اليدوي للوحدة (م³)',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                const SizedBox(height: 8),
                Text('سعر الوحدة الحالي: ${appState.unitPrice.toStringAsFixed(2)} ر.س'),
                Text('إجمالي المتبقي على جميع العدادات: ${totalBalance.toStringAsFixed(2)} ر.س'),
                const SizedBox(height: 12),
                TextField(
                  controller: priceController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'سعر الوحدة الجديد (ر.س)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: () {
                    final parsed = double.tryParse(priceController.text.trim());
                    if (parsed != null && parsed > 0) {
                      appState.updateUnitPrice(parsed, widget.actor);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('تم تحديث سعر الوحدة وتوثيقه في سجل الرقابة.')),
                      );
                    }
                  },
                  child: const Text('حفظ سعر الوحدة وتوثيقه'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'إدارة كلمات مرور الأدوار',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<UserRole>(
                  value: targetRole,
                  decoration: const InputDecoration(
                    labelText: 'اختر الدور',
                    border: OutlineInputBorder(),
                  ),
                  items: UserRole.values
                      .map((r) => DropdownMenuItem(value: r, child: Text(appState.roleLabel(r))))
                      .toList(),
                  onChanged: (val) {
                    if (val != null) setState(() => targetRole = val);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: rolePasswordController,
                  decoration: const InputDecoration(
                    labelText: 'كلمة المرور الجديدة للدور المختار',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton(
                  onPressed: () {
                    if (rolePasswordController.text.trim().isNotEmpty) {
                      appState.updatePassword(targetRole, rolePasswordController.text);
                      rolePasswordController.clear();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('تم تحديث كلمة المرور وتسجيل العملية في الرقابة.')),
                      );
                    }
                  },
                  child: const Text('تحديث كلمة المرور'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class MetersAndPaymentsTab extends StatelessWidget {
  final UserRole actor;
  const MetersAndPaymentsTab({super.key, required this.actor});

  void _showEditMeterDialog(BuildContext context, MeterAccount account) {
    final prevCtrl = TextEditingController(text: account.previousReading.toString());
    final currCtrl = TextEditingController(text: account.currentReading.toString());

    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('تعديل بيانات العداد ${account.meterNumber}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: prevCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'القراءة السابقة'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: currCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'القراءة الحالية'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                final p = double.tryParse(prevCtrl.text.trim());
                final c = double.tryParse(currCtrl.text.trim());
                if (p != null && c != null) {
                  appState.updateMeterReadings(account, p, c, actor);
                  Navigator.pop(ctx);
                }
              },
              child: const Text('حفظ وتوثيق'),
            ),
          ],
        ),
      ),
    );
  }

  void _showCashPaymentDialog(BuildContext context, MeterAccount account) {
    final amountCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('تسجيل سداد كاش — ${account.clientName}'),
          content: TextField(
            controller: amountCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'المبلغ المستلم نقداً (ر.س)'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                final amt = double.tryParse(amountCtrl.text.trim());
                if (amt != null && amt > 0) {
                  appState.recordCashPayment(account, amt, actor);
                  Navigator.pop(ctx);
                }
              },
              child: const Text('تأكيد السداد'),
            ),
          ],
        ),
      ),
    );
  }

  void _showAddMeterDialog(BuildContext context) {
    final numCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final prevCtrl = TextEditingController(text: '0');
    final currCtrl = TextEditingController(text: '0');
    final balCtrl = TextEditingController(text: '0');
    bool hasWa = true;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (stx, setInner) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('إضافة عداد جديد'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: numCtrl,
                    decoration: const InputDecoration(labelText: 'رقم العداد'),
                  ),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'اسم العميل'),
                  ),
                  TextField(
                    controller: prevCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'القراءة السابقة'),
                  ),
                  TextField(
                    controller: currCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'القراءة الحالية'),
                  ),
                  TextField(
                    controller: balCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'الرصيد المتبقي (ر.س)'),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('لديه واتساب'),
                    value: hasWa,
                    onChanged: (v) => setInner(() => hasWa = v),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
              FilledButton(
                onPressed: () {
                  if (numCtrl.text.trim().isNotEmpty && nameCtrl.text.trim().isNotEmpty) {
                    appState.addMeterAccount(
                      numCtrl.text,
                      nameCtrl.text,
                      hasWa,
                      double.tryParse(prevCtrl.text) ?? 0,
                      double.tryParse(currCtrl.text) ?? 0,
                      double.tryParse(balCtrl.text) ?? 0,
                      actor,
                    );
                    Navigator.pop(ctx);
                  }
                },
                child: const Text('إضافة'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddMeterDialog(context),
        icon: const Icon(Icons.add),
        label: const Text('عداد جديد'),
      ),
      body: ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: appState.accounts.length,
        itemBuilder: (context, index) {
          final acc = appState.accounts[index];
          return Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'عداد #${acc.meterNumber} — ${acc.clientName}',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                      Chip(
                        label: Text(acc.hasWhatsApp ? 'واتساب' : 'صندوق داخلي'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'القراءة السابقة: ${acc.previousReading} | الحالية: ${acc.currentReading} | الاستهلاك: ${acc.consumption.toStringAsFixed(1)} م³',
                  ),
                  Text(
                    'آخر دفعة: ${acc.lastPaymentAmount.toStringAsFixed(2)} ر.س (${acc.lastPaymentDate}) | المتبقي: ${acc.remainingBalance.toStringAsFixed(2)} ر.س',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _showEditMeterDialog(context, acc),
                          icon: const Icon(Icons.edit),
                          label: const Text('تعديل العداد'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () => _showCashPaymentDialog(context, acc),
                          icon: const Icon(Icons.payments),
                          label: const Text('سداد كاش'),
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
    );
  }
}

class AuditLogTab extends StatelessWidget {
  const AuditLogTab({super.key});

  @override
  Widget build(BuildContext context) {
    if (appState.auditLogs.isEmpty) {
      return const Center(child: Text('لا توجد سجلات رقابة حتى الآن.'));
    }

    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: appState.auditLogs.length,
      itemBuilder: (context, index) {
        final entry = appState.auditLogs[index];
        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: ListTile(
            leading: const Icon(Icons.verified_user),
            title: Text('${entry.actionType} — ${entry.actorRole}'),
            subtitle: Text('${entry.details}\n${entry.timestamp}'),
            isThreeLine: true,
          ),
        );
      },
    );
  }
}

class ClientPortalTab extends StatefulWidget {
  const ClientPortalTab({super.key});

  @override
  State<ClientPortalTab> createState() => _ClientPortalTabState();
}

class _ClientPortalTabState extends State<ClientPortalTab> {
  late MeterAccount selectedAccount;

  @override
  void initState() {
    super.initState();
    selectedAccount = appState.accounts.first;
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        DropdownButtonFormField<MeterAccount>(
          value: selectedAccount,
          decoration: const InputDecoration(
            labelText: 'اختر رقم العداد لعرض التفاصيل',
            border: OutlineInputBorder(),
          ),
          items: appState.accounts
              .map(
                (a) => DropdownMenuItem(
                  value: a,
                  child: Text('عداد ${a.meterNumber} — ${a.clientName}'),
                ),
              )
              .toList(),
          onChanged: (val) {
            if (val != null) setState(() => selectedAccount = val);
          },
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'العميل: ${selectedAccount.clientName} (عداد ${selectedAccount.meterNumber})',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                const SizedBox(height: 8),
                Text('الاستهلاك الحالي: ${selectedAccount.consumption.toStringAsFixed(1)} م³'),
                Text(
                  'آخر دفعة: ${selectedAccount.lastPaymentAmount.toStringAsFixed(2)} ر.س بتاريخ ${selectedAccount.lastPaymentDate}',
                ),
                Text(
                  'الرصيد المتبقي: ${selectedAccount.remainingBalance.toStringAsFixed(2)} ر.س',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'صندوق الإشعارات الداخلي (للمستفيدين بدون واتساب والتنبيهات):',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
        ),
        const SizedBox(height: 8),
        ...selectedAccount.inboxNotifications.map(
          (msg) => Card(
            child: ListTile(
              leading: const Icon(Icons.notifications_active),
              title: Text(msg),
            ),
          ),
        ),
      ],
    );
  }
}

class ReceptionWhatsAppLookupScreen extends StatefulWidget {
  const ReceptionWhatsAppLookupScreen({super.key});

  @override
  State<ReceptionWhatsAppLookupScreen> createState() => _ReceptionWhatsAppLookupScreenState();
}

class _ReceptionWhatsAppLookupScreenState extends State<ReceptionWhatsAppLookupScreen> {
  final TextEditingController meterController = TextEditingController(text: '1001');
  MeterAccount? foundAccount;
  bool searched = false;

  void _search() {
    setState(() {
      searched = true;
      foundAccount = appState.lookupMeter(meterController.text);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('واتساب الجيران — استعلام سريع')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'أدخل رقم العداد للاستعلام الفوري عن آخر دفعة والرصيد المتبقي:',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: meterController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'رقم العداد (مثال: 1001، 1002، 1003)',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.search),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _search,
              icon: const Icon(Icons.chat),
              label: const Text('إرسال استعلام واتساب الجيران'),
            ),
            const SizedBox(height: 20),
            if (searched && foundAccount == null)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('لم يتم العثور على عداد بهذا الرقم.'),
                ),
              ),
            if (foundAccount != null)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'نتيجة الاستعلام — ${foundAccount!.clientName} (عداد ${foundAccount!.meterNumber})',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                      const Divider(),
                      Text(
                        'آخر دفعة: ${foundAccount!.lastPaymentAmount.toStringAsFixed(2)} ر.س (${foundAccount!.lastPaymentDate})',
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'المتبقي على العداد: ${foundAccount!.remainingBalance.toStringAsFixed(2)} ر.س',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
