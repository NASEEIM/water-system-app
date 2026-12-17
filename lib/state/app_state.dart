// مدير بيانات التطبيق: المخزن، الجلسة، والمزامنة في مكان واحد مستقل عن الشاشات.
// الشاشات القديمة تقرأ منه عن طريق _store و_session و_sync (نفس الأسماء)،
// والصفحات الجديدة المستقلة (مثل صفحة الأجهزة) تقرأ منه مباشرة: AppState.I
// وهذا الأساس لنسخة الكمبيوتر: نفس البيانات، وشاشات مختلفة.

import 'package:dawadiya_core/dawadiya_core.dart';
import 'package:flutter/foundation.dart';

import '../services/server_sync.dart';

enum UserRoleType { none, admin, staff, client }

class SessionInfo {
  final UserRoleType role;
  final String displayName;
  final String username;
  final String sessionId;
  final StaffAccount? staffAccount;
  final MeterRecord? clientMeter;
  // للمسؤول: null = المالك، وإلا حساب المسؤول
  final AdminAccount? adminAccount;

  const SessionInfo({
    required this.role,
    required this.displayName,
    required this.username,
    this.sessionId = '',
    this.staffAccount,
    this.clientMeter,
    this.adminAccount,
  });

  bool get isOwner => role == UserRoleType.admin && adminAccount == null;

  SessionInfo copyWith({StaffAccount? staffAccount, MeterRecord? clientMeter, AdminAccount? adminAccount}) =>
      SessionInfo(
        role: role,
        displayName: displayName,
        username: username,
        sessionId: sessionId,
        staffAccount: staffAccount ?? this.staffAccount,
        clientMeter: clientMeter ?? this.clientMeter,
        adminAccount: adminAccount ?? this.adminAccount,
      );
}

class AppState extends ChangeNotifier {
  AppState._();

  /// نسخة واحدة للتطبيق كله
  static final AppState I = AppState._();

  DawadiyaStore store = DawadiyaStore();
  SessionInfo? session;
  ServerSync? sync;

  /// حفظ المخزن (تربطه الشاشة الرئيسية لأنها تعرف التشفير والتخزين)
  Future<void> Function({bool persistOnly})? saveHook;

  /// رسالة قصيرة أسفل الشاشة (تربطها الشاشة الرئيسية)
  void Function(String msg, {bool isError})? toastHook;

  bool get loggedIn => session != null;
  bool get serverMode => sync?.enabled == true;
  bool get isOwner => session?.isOwner ?? false;
  UserRoleType get role => session?.role ?? UserRoleType.none;

  Future<void> save({bool persistOnly = false}) async {
    final h = saveHook;
    if (h != null) await h(persistOnly: persistOnly);
  }

  void toast(String msg, {bool isError = false}) => toastHook?.call(msg, isError: isError);

  /// صفحة مستقلة غيّرت شي: الشاشة الرئيسية تعيد الرسم
  void changed() => notifyListeners();

  /// بعد جلب بيانات السيرفر تُستبدل كائنات العدادات والحسابات بنسخ جديدة،
  /// فنربط الجلسة بالنسخ الجديدة حتى تظهر التحديثات.
  void refreshSessionReferences() {
    final s = session;
    if (s == null) return;
    MeterRecord? meter;
    if (s.clientMeter != null) {
      for (final m in store.meters) {
        if (m.id == s.clientMeter!.id) meter = m;
      }
    }
    StaffAccount? staff;
    if (s.staffAccount != null) {
      for (final st in store.staffAccounts) {
        if (st.username == s.staffAccount!.username) staff = st;
      }
    }
    AdminAccount? admin;
    if (s.adminAccount != null) {
      for (final a in store.adminAccounts) {
        if (a.id == s.adminAccount!.id) admin = a;
      }
    }
    session = s.copyWith(staffAccount: staff, clientMeter: meter, adminAccount: admin);
  }

  /// يرجّع نسخة العداد الحالية من المخزن (بعد المزامنة)
  MeterRecord? meterById(String id) {
    for (final m in store.meters) {
      if (m.id == id) return m;
    }
    return null;
  }
}
