enum UserRole {
  admin,
  staff,
  customer,
}

enum StaffPermission {
  viewMeters,
  createMeter,
  editMeter,
  archiveOrChangeMeterStatus,
  recordReading,
  issueInvoice,
  adjustInvoiceWithApproval,
  recordPayment,
  reversePayment,
  viewAuditLogs,
}

enum MeterLifecycleStatus {
  active,
  suspended,
  closed,
  archived,
}

class AccessControlPolicy {
  final UserRole role;
  final Set<StaffPermission> customPermissions;

  const AccessControlPolicy({
    required this.role,
    this.customPermissions = const {},
  });

  bool can(StaffPermission permission) {
    switch (role) {
      case UserRole.admin:
        return true;
      case UserRole.customer:
        return false;
      case UserRole.staff:
        return customPermissions.contains(permission);
    }
  }

  void assertCan(StaffPermission permission, {String? actionLabel}) {
    if (!can(permission)) {
      final label = actionLabel ?? permission.name;
      throw StateError('غير مصرح بتنفيذ العملية: $label');
    }
  }

  static AccessControlPolicy defaultStaffPolicy({
    bool canEditMeter = false,
    bool canRecordReading = true,
    bool canRecordPayment = true,
    bool canReversePayment = false,
    bool canArchiveMeter = false,
    bool canAdjustInvoice = false,
  }) {
    final perms = <StaffPermission>{
      StaffPermission.viewMeters,
    };
    if (canRecordReading) perms.add(StaffPermission.recordReading);
    if (canRecordPayment) perms.add(StaffPermission.recordPayment);
    if (canEditMeter) {
      perms.add(StaffPermission.createMeter);
      perms.add(StaffPermission.editMeter);
    }
    if (canArchiveMeter) {
      perms.add(StaffPermission.archiveOrChangeMeterStatus);
    }
    if (canAdjustInvoice) {
      perms.add(StaffPermission.adjustInvoiceWithApproval);
    }
    if (canReversePayment) {
      perms.add(StaffPermission.reversePayment);
    }
    return AccessControlPolicy(role: UserRole.staff, customPermissions: perms);
  }
}

class MeterRecordItem {
  final String id;
  final String meterNumber;
  final String subscriberName;
  final String area;
  final String block;
  final String collectorName;
  final int previousReading;
  final int currentReading;
  final MeterLifecycleStatus status;
  final DateTime? statusChangedAt;
  final String? statusReason;

  const MeterRecordItem({
    required this.id,
    required this.meterNumber,
    required this.subscriberName,
    required this.area,
    required this.block,
    required this.collectorName,
    required this.previousReading,
    required this.currentReading,
    this.status = MeterLifecycleStatus.active,
    this.statusChangedAt,
    this.statusReason,
  });

  int get consumptionUnits {
    final diff = currentReading - previousReading;
    return diff < 0 ? 0 : diff;
  }

  bool get isDeletedOrArchived => status == MeterLifecycleStatus.archived;

  MeterRecordItem copyWith({
    String? meterNumber,
    String? subscriberName,
    String? area,
    String? block,
    String? collectorName,
    int? previousReading,
    int? currentReading,
    MeterLifecycleStatus? status,
    DateTime? statusChangedAt,
    String? statusReason,
  }) {
    return MeterRecordItem(
      id: id,
      meterNumber: meterNumber ?? this.meterNumber,
      subscriberName: subscriberName ?? this.subscriberName,
      area: area ?? this.area,
      block: block ?? this.block,
      collectorName: collectorName ?? this.collectorName,
      previousReading: previousReading ?? this.previousReading,
      currentReading: currentReading ?? this.currentReading,
      status: status ?? this.status,
      statusChangedAt: statusChangedAt ?? this.statusChangedAt,
      statusReason: statusReason ?? this.statusReason,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'meterNumber': meterNumber,
        'subscriberName': subscriberName,
        'area': area,
        'block': block,
        'collectorName': collectorName,
        'previousReading': previousReading,
        'currentReading': currentReading,
        'status': status.name,
        'statusChangedAt': statusChangedAt?.toIso8601String(),
        'statusReason': statusReason,
      };

  factory MeterRecordItem.fromJson(Map<String, dynamic> json) {
    return MeterRecordItem(
      id: json['id'] as String,
      meterNumber: json['meterNumber'] as String,
      subscriberName: json['subscriberName'] as String,
      area: json['area'] as String? ?? '',
      block: json['block'] as String? ?? '',
      collectorName: json['collectorName'] as String? ?? '',
      previousReading: (json['previousReading'] as num?)?.toInt() ?? 0,
      currentReading: (json['currentReading'] as num?)?.toInt() ?? 0,
      status: MeterLifecycleStatus.values.firstWhere(
        (s) => s.name == json['status'],
        orElse: () => MeterLifecycleStatus.active,
      ),
      statusChangedAt: json['statusChangedAt'] != null
          ? DateTime.parse(json['statusChangedAt'] as String)
          : null,
      statusReason: json['statusReason'] as String?,
    );
  }
}

class MetersRegistryService {
  final List<MeterRecordItem> meters = [];

  void validateReadings(int previousReading, int currentReading) {
    if (previousReading < 0 || currentReading < 0) {
      throw ArgumentError('القراءات لا يمكن أن تكون سالبة.');
    }
    if (currentReading < previousReading) {
      throw ArgumentError(
        'القراءة الحالية ($currentReading) لا يمكن أن تكون أقل من القراءة السابقة ($previousReading).',
      );
    }
  }

  void ensureUniqueMeterNumber(String meterNumber, {String? ignoreMeterId}) {
    final normalized = meterNumber.trim();
    if (normalized.isEmpty) {
      throw ArgumentError('رقم العداد مطلوب.');
    }
    final duplicate = meters.any(
      (m) =>
          m.id != ignoreMeterId &&
          m.meterNumber.trim().toLowerCase() == normalized.toLowerCase(),
    );
    if (duplicate) {
      throw StateError('رقم العداد ($normalized) مسجل مسبقاً.');
    }
  }

  MeterRecordItem addMeter({
    required AccessControlPolicy policy,
    required MeterRecordItem meter,
  }) {
    policy.assertCan(StaffPermission.createMeter, actionLabel: 'إضافة عداد');
    ensureUniqueMeterNumber(meter.meterNumber);
    validateReadings(meter.previousReading, meter.currentReading);
    meters.add(meter);
    return meter;
  }

  MeterRecordItem updateReading({
    required AccessControlPolicy policy,
    required String meterId,
    required int newCurrentReading,
  }) {
    policy.assertCan(StaffPermission.recordReading, actionLabel: 'تسجيل قراءة عداد');
    final idx = meters.indexWhere((m) => m.id == meterId);
    if (idx == -1) {
      throw ArgumentError('العداد غير موجود.');
    }
    final current = meters[idx];
    validateReadings(current.previousReading, newCurrentReading);
    final updated = current.copyWith(currentReading: newCurrentReading);
    meters[idx] = updated;
    return updated;
  }

  MeterRecordItem setMeterStatus({
    required AccessControlPolicy policy,
    required String meterId,
    required MeterLifecycleStatus nextStatus,
    String? reason,
    DateTime? changedAt,
  }) {
    policy.assertCan(
      StaffPermission.archiveOrChangeMeterStatus,
      actionLabel: 'تغيير حالة أو أرشفة العداد',
    );
    final idx = meters.indexWhere((m) => m.id == meterId);
    if (idx == -1) {
      throw ArgumentError('العداد غير موجود.');
    }
    final current = meters[idx];
    final updated = current.copyWith(
      status: nextStatus,
      statusChangedAt: changedAt ?? DateTime.now(),
      statusReason: reason,
    );
    meters[idx] = updated;
    return updated;
  }
}
