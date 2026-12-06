import 'dart:convert';

class BackupRestoreValidationResult {
  final bool isValid;
  final List<String> errors;
  final Map<String, dynamic>? parsedPayload;

  const BackupRestoreValidationResult({
    required this.isValid,
    required this.errors,
    this.parsedPayload,
  });
}

class SyncOperationItem {
  final String operationId;
  final String entityType; // مثال: meter, reading, invoice, payment
  final String entityId;
  final String action; // مثال: create, update, reverse
  final Map<String, dynamic> payload;
  final DateTime createdAt;
  final int baseVersion;
  bool isSynced;
  String? lastError;

  SyncOperationItem({
    required this.operationId,
    required this.entityType,
    required this.entityId,
    required this.action,
    required this.payload,
    required this.createdAt,
    this.baseVersion = 1,
    this.isSynced = false,
    this.lastError,
  });

  Map<String, dynamic> toJson() => {
        'operationId': operationId,
        'entityType': entityType,
        'entityId': entityId,
        'action': action,
        'payload': payload,
        'createdAt': createdAt.toIso8601String(),
        'baseVersion': baseVersion,
        'isSynced': isSynced,
        'lastError': lastError,
      };
}

class BackendStorageSyncService {
  final String apiBaseUrl;
  final List<SyncOperationItem> pendingQueue = [];

  BackendStorageSyncService({
    required this.apiBaseUrl,
  });

  /// التحقق من صحة حزمة النسخة الاحتياطية قبل الاستعادة
  /// يمنع استبدال البيانات العشوائية أو التالفة مباشرة دون تحقق وموافقة صريحة
  BackupRestoreValidationResult validateBackupJson(String rawJson) {
    final errors = <String>[];
    if (rawJson.trim().isEmpty) {
      return const BackupRestoreValidationResult(
        isValid: false,
        errors: ['ملف النسخة الاحتياطية فارغ.'],
      );
    }

    dynamic decoded;
    try {
      decoded = jsonDecode(rawJson);
    } catch (_) {
      return const BackupRestoreValidationResult(
        isValid: false,
        errors: ['صيغة JSON غير صالحة أو تالفة.'],
      );
    }

    if (decoded is! Map<String, dynamic>) {
      return const BackupRestoreValidationResult(
        isValid: false,
        errors: ['يجب أن يكون جذر النسخة الاحتياطية كائناً منظماً (JSON Object).'],
      );
    }

    final schemaVersion = decoded['schemaVersion'];
    if (schemaVersion == null) {
      errors.add('رقم إصدار المخطط (schemaVersion) مفقود.');
    }

    if (decoded['data'] is! Map<String, dynamic>) {
      errors.add('حقل البيانات الرئيسي (data) مفقود أو غير صحيح.');
    }

    return BackupRestoreValidationResult(
      isValid: errors.isEmpty,
      errors: errors,
      parsedPayload: errors.isEmpty ? decoded : null,
    );
  }

  /// إضافة عملية إلى طابور المزامنة المنضبط مع الخادم (بدلاً من الكتابة المحلية العشوائية)
  void enqueueOperation(SyncOperationItem item) {
    final exists = pendingQueue.any((op) => op.operationId == item.operationId);
    if (!exists) {
      pendingQueue.add(item);
    }
  }

  /// تجهيز طلب المزامنة للخادم (Backend / PostgreSQL)
  Map<String, dynamic> buildSyncBatchPayload({
    required String deviceId,
    required String actorId,
  }) {
    final unsynced = pendingQueue.where((op) => !op.isSynced).toList();
    return {
      'deviceId': deviceId,
      'actorId': actorId,
      'sentAt': DateTime.now().toIso8601String(),
      'operations': unsynced.map((e) => e.toJson()).toList(),
    };
  }

  /// تعليم العمليات الناجحة بعد تأكيد الخادم
  void markOperationsSynced(List<String> syncedOperationIds) {
    final idSet = syncedOperationIds.toSet();
    for (final op in pendingQueue) {
      if (idSet.contains(op.operationId)) {
        op.isSynced = true;
        op.lastError = null;
      }
    }
  }

  /// تسجيل سبب فشل أو تعارض عملية من جهة الخادم
  void markOperationFailed(String operationId, String errorMessage) {
    for (final op in pendingQueue) {
      if (op.operationId == operationId) {
        op.lastError = errorMessage;
      }
    }
  }
}
