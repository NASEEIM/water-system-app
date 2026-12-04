// ملف التحديثات (v4) لمشروع «الداودية» - تطبيق نظام المياه (Flutter / Dart + SharedPreferences)
// ملاحظة: تم فصل هذه المكونات في ملف مستقل لتجنب تعليق المحرر ولحماية ملف lib/main.dart الكبير من الاستبدال العشوائي.
// يرجى ربط دوال الحفظ/القراءة والحسابات البنكية الفعلية (بنك الكريمي، محفظة جيب، الحساب الإضافي، والآية الكريمة) حسب بيانات مشروعك.

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// المسمى الإداري المعتمد: «المسؤول» (بدلاً من «المالك»)
class DawadiyahLabels {
  static const String adminTitle = 'المسؤول';
  static const String adminPanelTitle = 'قائمة المسؤول';
  static const String employeeTitle = 'الموظف';
  static const String customerTitle = 'العميل';
}

/// نموذج بيانات الموظف
class EmployeeAccount {
  final String name;
  final String employeeNumber;
  final String username;
  final String password;

  const EmployeeAccount({
    required this.name,
    required this.employeeNumber,
    required this.username,
    required this.password,
  });

  EmployeeAccount copyWith({
    String? name,
    String? employeeNumber,
    String? username,
    String? password,
  }) {
    return EmployeeAccount(
      name: name ?? this.name,
      employeeNumber: employeeNumber ?? this.employeeNumber,
      username: username ?? this.username,
      password: password ?? this.password,
    );
  }

  Map<String, dynamic> toMap() => {
        'name': name,
        'employeeNumber': employeeNumber,
        'username': username,
        'password': password,
      };

  factory EmployeeAccount.fromMap(Map<String, dynamic> map) => EmployeeAccount(
        name: (map['name'] ?? '').toString(),
        employeeNumber: (map['employeeNumber'] ?? '').toString(),
        username: (map['username'] ?? '').toString(),
        password: (map['password'] ?? '').toString(),
      );
}

/// مخزن محلي يعتمد على SharedPreferences للمسؤول والموظفين والأسعار وحسابات الدفع
/// ملاحظة: لا يتم إنشاء أي موظف أو كلمة مرور مبدئية جاهزة مسبقاً.
class DawadiyahLocalStore {
  static const _employeesKey = 'dawadiyah_employees_v4';
  static const _unitPriceKey = 'dawadiyah_unit_price_v4';
  static const _kuraimiAccountKey = 'dawadiyah_kuraimi_account_v4';
  static const _jaibWalletKey = 'dawadiyah_jaib_wallet_v4';
  static const _extraPaymentAccountKey = 'dawadiyah_extra_payment_v4';
  static const _adminUsernameKey = 'dawadiyah_admin_username_v4';
  static const _adminPasswordKey = 'dawadiyah_admin_password_v4';
  static const _adminEmailKey = 'dawadiyah_admin_email_v4';

  /// التحقق من صحة اسم المستخدم: عربي أو إنجليزي أو كلاهما مع أرقام (بدون مسافات فارغة فقط)
  static bool isValidUsername(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return false;
    final regex = RegExp(r'^[a-zA-Z0-9\u0600-\u06FF_.-]+$');
    return regex.hasMatch(trimmed);
  }

  Future<List<EmployeeAccount>> loadEmployees() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_employeesKey);
    if (raw == null || raw.isEmpty) {
      return const []; // لا يوجد موظفون مبدئيون
    }
    final List<dynamic> decoded = jsonDecode(raw) as List<dynamic>;
    return decoded
        .map((item) => EmployeeAccount.fromMap(Map<String, dynamic>.from(item as Map)))
        .toList();
  }

  Future<void> saveEmployees(List<EmployeeAccount> employees) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _employeesKey,
      jsonEncode(employees.map((e) => e.toMap()).toList()),
    );
  }

  Future<double?> loadUnitPrice() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getDouble(_unitPriceKey);
  }

  Future<void> saveUnitPrice(double price) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_unitPriceKey, price);
  }

  Future<Map<String, String>> loadPaymentAccounts() async {
    final prefs = await SharedPreferences.getInstance();
    return {
      'kuraimi': prefs.getString(_kuraimiAccountKey) ?? '',
      'jaib': prefs.getString(_jaibWalletKey) ?? '',
      'extra': prefs.getString(_extraPaymentAccountKey) ?? '',
    };
  }

  Future<void> savePaymentAccounts({
    required String kuraimi,
    required String jaib,
    required String extra,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kuraimiAccountKey, kuraimi.trim());
    await prefs.setString(_jaibWalletKey, jaib.trim());
    await prefs.setString(_extraPaymentAccountKey, extra.trim());
  }

  Future<void> saveAdminCredentials({
    String? username,
    String? password,
    String? email,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (username != null && username.trim().isNotEmpty) {
      await prefs.setString(_adminUsernameKey, username.trim());
    }
    if (password != null && password.isNotEmpty) {
      await prefs.setString(_adminPasswordKey, password);
    }
    if (email != null && email.trim().isNotEmpty) {
      await prefs.setString(_adminEmailKey, email.trim());
    }
  }

  Future<bool> verifyAdminLogin({
    required String username,
    required String password,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final savedUser = prefs.getString(_adminUsernameKey);
    final savedPass = prefs.getString(_adminPasswordKey);
    if (savedUser == null || savedPass == null) return false;
    return savedUser == username.trim() && savedPass == password;
  }

  Future<EmployeeAccount?> verifyEmployeeLogin({
    required String username,
    required String password,
  }) async {
    final employees = await loadEmployees();
    final targetUser = username.trim();
    for (final emp in employees) {
      if (emp.username == targetUser && emp.password == password) {
        return emp;
      }
    }
    return null;
  }
}

/// 1. نموذج حقول دخول العميل بالترتيب المطلوب:
/// اسم العميل -> رقم العداد -> كلمة المرور
/// مع السحب لليسار لفتح واجهة دخول الموظف
class CustomerEntryFields extends StatelessWidget {
  final TextEditingController customerNameController;
  final TextEditingController meterNumberController;
  final TextEditingController passwordController;
  final VoidCallback? onSwipeLeftToEmployee;

  const CustomerEntryFields({
    super.key,
    required this.customerNameController,
    required this.meterNumberController,
    required this.passwordController,
    this.onSwipeLeftToEmployee,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onHorizontalDragEnd: (details) {
        if (details.primaryVelocity != null && details.primaryVelocity! < -200) {
          onSwipeLeftToEmployee?.call();
        }
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: customerNameController,
            decoration: const InputDecoration(labelText: 'اسم العميل'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: meterNumberController,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'رقم العداد'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: passwordController,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'كلمة المرور'),
          ),
        ],
      ),
    );
  }
}

/// 2. واجهة تسجيل الدخول الخاصة بالموظف (تظهر عند سحب الشاشة لليسار)
class EmployeeSwipeLoginScreen extends StatefulWidget {
  final DawadiyahLocalStore store;
  final void Function(EmployeeAccount employee)? onEmployeeAuthenticated;

  const EmployeeSwipeLoginScreen({
    super.key,
    required this.store,
    this.onEmployeeAuthenticated,
  });

  @override
  State<EmployeeSwipeLoginScreen> createState() => _EmployeeSwipeLoginScreenState();
}

class _EmployeeSwipeLoginScreenState extends State<EmployeeSwipeLoginScreen> {
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  String? _errorText;
  bool _loading = false;

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    final user = _usernameController.text.trim();
    final pass = _passwordController.text;
    if (!DawadiyahLocalStore.isValidUsername(user)) {
      setState(() => _errorText = 'أدخل اسم مستخدم صحيحاً (عربي أو إنجليزي مع أرقام).');
      return;
    }
    setState(() {
      _loading = true;
      _errorText = null;
    });
    final emp = await widget.store.verifyEmployeeLogin(username: user, password: pass);
    if (!mounted) return;
    setState(() => _loading = false);
    if (emp == null) {
      setState(() => _errorText = 'بيانات دخول الموظف غير صحيحة.');
      return;
    }
    widget.onEmployeeAuthenticated?.call(emp);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('دخول الموظف')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _usernameController,
              decoration: const InputDecoration(labelText: 'اسم المستخدم'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _passwordController,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'كلمة المرور'),
            ),
            if (_errorText != null) ...[
              const SizedBox(height: 10),
              Text(_errorText!, style: const TextStyle(color: Colors.red)),
            ],
            const SizedBox(height: 18),
            ElevatedButton(
              onPressed: _loading ? null : _login,
              child: _loading
                  ? const CircularProgressIndicator()
                  : const Text('دخول الموظف'),
            ),
          ],
        ),
      ),
    );
  }
}

/// 3. قائمة وإدارة المسؤول (بدلاً من «المالك»)
class AdminManagementScreen extends StatefulWidget {
  final DawadiyahLocalStore store;
  final ValueChanged<double>? onUnitPriceApplied;

  const AdminManagementScreen({
    super.key,
    required this.store,
    this.onUnitPriceApplied,
  });

  @override
  State<AdminManagementScreen> createState() => _AdminManagementScreenState();
}

class _AdminManagementScreenState extends State<AdminManagementScreen> {
  final _unitPriceController = TextEditingController();
  final _kuraimiController = TextEditingController();
  final _jaibController = TextEditingController();
  final _extraAccountController = TextEditingController();
  final _adminEmailController = TextEditingController();
  final _adminPasswordController = TextEditingController();

  // حقول إضافة موظف بالترتيب المطلوب:
  // 1. اسم الموظف -> 2. رقم الموظف -> 3. الاسم المستخدم الخاص بالموظف -> 4. كلمة المرور
  final _empNameController = TextEditingController();
  final _empNumberController = TextEditingController();
  final _empUsernameController = TextEditingController();
  final _empPasswordController = TextEditingController();

  List<EmployeeAccount> _employees = const [];

  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  Future<void> _loadInitialData() async {
    final price = await widget.store.loadUnitPrice();
    final accounts = await widget.store.loadPaymentAccounts();
    final employees = await widget.store.loadEmployees();
    if (!mounted) return;
    setState(() {
      if (price != null) _unitPriceController.text = price.toString();
      _kuraimiController.text = accounts['kuraimi'] ?? '';
      _jaibController.text = accounts['jaib'] ?? '';
      _extraAccountController.text = accounts['extra'] ?? '';
      _employees = employees;
    });
  }

  @override
  void dispose() {
    _unitPriceController.dispose();
    _kuraimiController.dispose();
    _jaibController.dispose();
    _extraAccountController.dispose();
    _adminEmailController.dispose();
    _adminPasswordController.dispose();
    _empNameController.dispose();
    _empNumberController.dispose();
    _empUsernameController.dispose();
    _empPasswordController.dispose();
    super.dispose();
  }

  Future<void> _applyPriceAndPayments() async {
    final parsedPrice = double.tryParse(_unitPriceController.text.trim());
    if (parsedPrice != null && parsedPrice > 0) {
      await widget.store.saveUnitPrice(parsedPrice);
      widget.onUnitPriceApplied?.call(parsedPrice);
    }
    await widget.store.savePaymentAccounts(
      kuraimi: _kuraimiController.text,
      jaib: _jaibController.text,
      extra: _extraAccountController.text,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تم حفظ سعر الوحدات وحسابات الدفع.')),
    );
  }

  Future<void> _saveAdminAccountUpdates() async {
    await widget.store.saveAdminCredentials(
      email: _adminEmailController.text,
      password: _adminPasswordController.text,
    );
    _adminPasswordController.clear();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تم تحديث بيانات المسؤول.')),
    );
  }

  Future<void> _addEmployee() async {
    final name = _empNameController.text.trim();
    final empNo = _empNumberController.text.trim();
    final username = _empUsernameController.text.trim();
    final password = _empPasswordController.text;

    if (name.isEmpty ||
        empNo.isEmpty ||
        !DawadiyahLocalStore.isValidUsername(username) ||
        password.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'أدخل اسم الموظف ورقم الموظف واسم مستخدم صالح (عربي/إنجليزي/أرقام) وكلمة المرور.',
          ),
        ),
      );
      return;
    }

    final updated = List<EmployeeAccount>.from(_employees)
      ..add(EmployeeAccount(
        name: name,
        employeeNumber: empNo,
        username: username,
        password: password,
      ));

    await widget.store.saveEmployees(updated);
    _empNameController.clear();
    _empNumberController.clear();
    _empUsernameController.clear();
    _empPasswordController.clear();
    if (!mounted) return;
    setState(() => _employees = updated);
  }

  Future<void> _changeEmployeePassword(int index, String newPassword) async {
    if (newPassword.isEmpty) return;
    final updated = List<EmployeeAccount>.from(_employees);
    updated[index] = updated[index].copyWith(password: newPassword);
    await widget.store.saveEmployees(updated);
    if (!mounted) return;
    setState(() => _employees = updated);
  }

  Future<void> _deleteEmployee(int index) async {
    final updated = List<EmployeeAccount>.from(_employees)..removeAt(index);
    await widget.store.saveEmployees(updated);
    if (!mounted) return;
    setState(() => _employees = updated);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text(DawadiyahLabels.adminPanelTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('سعر الوحدات وحسابات الدفع للعميل',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          const SizedBox(height: 8),
          TextField(
            controller: _unitPriceController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'سعر الوحدات (يُطبق على العدادات)'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _kuraimiController,
            decoration: const InputDecoration(labelText: 'حساب بنك الكريمي'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _jaibController,
            decoration: const InputDecoration(labelText: 'حساب محفظة جيب'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _extraAccountController,
            decoration: const InputDecoration(labelText: 'حساب آخر يوضحه المسؤول للدفع'),
          ),
          const SizedBox(height: 10),
          ElevatedButton(
            onPressed: _applyPriceAndPayments,
            child: const Text('حفظ وتطبيق السعر وحسابات الدفع'),
          ),
          const Divider(height: 32),
          const Text('إعدادات حساب المسؤول',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          const SizedBox(height: 8),
          TextField(
            controller: _adminEmailController,
            decoration: const InputDecoration(labelText: 'البريد الإلكتروني الخاص بالمسؤول'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _adminPasswordController,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'كلمة المرور الجديدة للمسؤول'),
          ),
          const SizedBox(height: 10),
          ElevatedButton(
            onPressed: _saveAdminAccountUpdates,
            child: const Text('تحديث بيانات المسؤول'),
          ),
          const Divider(height: 32),
          Text('إدارة الموظفين (العدد الحالي: ${_employees.length})',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          const SizedBox(height: 8),
          TextField(
            controller: _empNameController,
            decoration: const InputDecoration(labelText: 'اسم الموظف'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _empNumberController,
            decoration: const InputDecoration(labelText: 'رقم الموظف'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _empUsernameController,
            decoration: const InputDecoration(labelText: 'الاسم المستخدم الخاص بالموظف'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _empPasswordController,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'كلمة المرور'),
          ),
          const SizedBox(height: 10),
          ElevatedButton(
            onPressed: _addEmployee,
            child: const Text('إضافة موظف'),
          ),
          const SizedBox(height: 16),
          ...List.generate(_employees.length, (index) {
            final emp = _employees[index];
            final passEditCtrl = TextEditingController();
            return Card(
              child: ListTile(
                title: Text('${emp.name} (${emp.employeeNumber})'),
                subtitle: Text('اسم المستخدم: ${emp.username}'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'تغيير كلمة المرور',
                      icon: const Icon(Icons.key),
                      onPressed: () {
                        showDialog<void>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: Text('تغيير كلمة مرور ${emp.name}'),
                            content: TextField(
                              controller: passEditCtrl,
                              obscureText: true,
                              decoration: const InputDecoration(labelText: 'كلمة المرور الجديدة'),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx),
                                child: const Text('إلغاء'),
                              ),
                              ElevatedButton(
                                onPressed: () async {
                                  await _changeEmployeePassword(index, passEditCtrl.text);
                                  if (ctx.mounted) Navigator.pop(ctx);
                                },
                                child: const Text('حفظ'),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                    IconButton(
                      tooltip: 'حذف موظف',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => _deleteEmployee(index),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}
