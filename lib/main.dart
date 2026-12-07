import 'package:flutter/foundation.dart';

/// Represents a monthly meter reading and its independent invoice snapshot.
class MonthlyBillingRecord {
  final String id;
  final String meterId;
  final String billingMonth; // e.g. "2026-12"
  final double previousReading;
  final double currentReading;
  final double ratePerUnit;
  final double fixedFee;
  final String? receiptPhotoPath;
  final DateTime recordedAt;

  /// Locked snapshot flag ensuring historical months are not silently mutated
  /// when subsequent months are added or edited.
  final bool isPeriodSnapshotLocked;

  const MonthlyBillingRecord({
    required this.id,
    required this.meterId,
    required this.billingMonth,
    required this.previousReading,
    required this.currentReading,
    required this.ratePerUnit,
    required this.fixedFee,
    this.receiptPhotoPath,
    required this.recordedAt,
    this.isPeriodSnapshotLocked = true,
  });

  double get consumption {
    final diff = currentReading - previousReading;
    return diff < 0 ? 0.0 : diff;
  }

  double get totalAmount => (consumption * ratePerUnit) + fixedFee;

  MonthlyBillingRecord copyWith({
    String? id,
    String? meterId,
    String? billingMonth,
    double? previousReading,
    double? currentReading,
    double? ratePerUnit,
    double? fixedFee,
    String? receiptPhotoPath,
    DateTime? recordedAt,
    bool? isPeriodSnapshotLocked,
  }) {
    return MonthlyBillingRecord(
      id: id ?? this.id,
      meterId: meterId ?? this.meterId,
      billingMonth: billingMonth ?? this.billingMonth,
      previousReading: previousReading ?? this.previousReading,
      currentReading: currentReading ?? this.currentReading,
      ratePerUnit: ratePerUnit ?? this.ratePerUnit,
      fixedFee: fixedFee ?? this.fixedFee,
      receiptPhotoPath: receiptPhotoPath ?? this.receiptPhotoPath,
      recordedAt: recordedAt ?? this.recordedAt,
      isPeriodSnapshotLocked:
          isPeriodSnapshotLocked ?? this.isPeriodSnapshotLocked,
    );
  }
}

/// Billing ledger service enforcing strict monthly invoice independence.
/// Adding or editing a reading for a given month only affects that specific
/// period record and never rewrites prior months' readings, rates, or totals.
class BillingLedgerService extends ChangeNotifier {
  final Map<String, List<MonthlyBillingRecord>> _recordsByMeter = {};

  List<MonthlyBillingRecord> getRecordsForMeter(String meterId) {
    final list = List<MonthlyBillingRecord>.from(
      _recordsByMeter[meterId] ?? const [],
    );
    list.sort((a, b) => a.billingMonth.compareTo(b.billingMonth));
    return List.unmodifiable(list);
  }

  /// Adds a new monthly reading for [meterId] while preserving all existing
  /// historical records untouched.
  MonthlyBillingRecord addMonthlyReading({
    required String recordId,
    required String meterId,
    required String billingMonth,
    required double currentReading,
    required double ratePerUnit,
    double fixedFee = 0.0,
    double? explicitPreviousReading,
    String? receiptPhotoPath,
  }) {
    final existing = getRecordsForMeter(meterId);

    // Determine starting reading for this new month without mutating old rows.
    final double resolvedPrevious = explicitPreviousReading ??
        (existing.isNotEmpty ? existing.last.currentReading : 0.0);

    if (currentReading < resolvedPrevious) {
      throw ArgumentError(
        'Current reading ($currentReading) cannot be less than previous reading ($resolvedPrevious) for $billingMonth.',
      );
    }

    // Prevent duplicate entry for the exact same billingMonth on the same meter
    // unless explicitly edited via editMonthlyReadingForCurrentPeriodOnly.
    final duplicateIndex =
        existing.indexWhere((r) => r.billingMonth == billingMonth);
    if (duplicateIndex != -1) {
      throw StateError(
        'A reading record for $billingMonth already exists on meter $meterId. Use editMonthlyReadingForCurrentPeriodOnly to update this specific period.',
      );
    }

    final newRecord = MonthlyBillingRecord(
      id: recordId,
      meterId: meterId,
      billingMonth: billingMonth,
      previousReading: resolvedPrevious,
      currentReading: currentReading,
      ratePerUnit: ratePerUnit,
      fixedFee: fixedFee,
      receiptPhotoPath: receiptPhotoPath,
      recordedAt: DateTime.now(),
      isPeriodSnapshotLocked: true,
    );

    final updatedList = <MonthlyBillingRecord>[...existing, newRecord]
      ..sort((a, b) => a.billingMonth.compareTo(b.billingMonth));

    // Store an independent list per meter; prior months remain untouched.
    _recordsByMeter[meterId] = updatedList;
    notifyListeners();
    return newRecord;
  }

  /// Edits ONLY the target monthly record ([targetBillingMonth]).
  /// Historical and subsequent months keep their own independent snapshots
  /// unless explicitly updated on their own.
  MonthlyBillingRecord editMonthlyReadingForCurrentPeriodOnly({
    required String meterId,
    required String targetBillingMonth,
    double? newCurrentReading,
    double? newRatePerUnit,
    double? newFixedFee,
    String? newReceiptPhotoPath,
    bool allowHistoricalEdit = true,
  }) {
    final existing = getRecordsForMeter(meterId);
    final index =
        existing.indexWhere((r) => r.billingMonth == targetBillingMonth);

    if (index == -1) {
      throw StateError(
        'No billing record found for meter $meterId in month $targetBillingMonth.',
      );
    }

    final target = existing[index];

    if (!allowHistoricalEdit && target.isPeriodSnapshotLocked) {
      final latestMonth = existing.last.billingMonth;
      if (targetBillingMonth != latestMonth) {
        throw StateError(
          'Editing closed period $targetBillingMonth is disabled while period locking is active.',
        );
      }
    }

    final updatedCurrent = newCurrentReading ?? target.currentReading;
    if (updatedCurrent < target.previousReading) {
      throw ArgumentError(
        'Updated reading ($updatedCurrent) cannot be less than recorded previousReading (${target.previousReading}) for $targetBillingMonth.',
      );
    }

    // Create a brand-new list where ONLY the target month's record is replaced.
    // All other months preserve their exact previousReading, currentReading,
    // ratePerUnit, fixedFee, and calculated invoice totals.
    final updatedRecord = target.copyWith(
      currentReading: updatedCurrent,
      ratePerUnit: newRatePerUnit ?? target.ratePerUnit,
      fixedFee: newFixedFee ?? target.fixedFee,
      receiptPhotoPath: newReceiptPhotoPath ?? target.receiptPhotoPath,
      recordedAt: DateTime.now(),
    );

    final nextList = <MonthlyBillingRecord>[
      for (int i = 0; i < existing.length; i++)
        if (i == index) updatedRecord else existing[i],
    ];

    _recordsByMeter[meterId] = nextList;
    notifyListeners();
    return updatedRecord;
  }

  /// Returns an independent invoice summary map for a specific month without
  /// recalculating or altering other months.
  Map<String, dynamic> buildIndependentInvoiceSnapshot({
    required String meterId,
    required String billingMonth,
  }) {
    final records = getRecordsForMeter(meterId);
    final match = records.where((r) => r.billingMonth == billingMonth).toList();
    if (match.isEmpty) {
      throw StateError('Billing month $billingMonth not found for $meterId.');
    }
    final rec = match.first;
    return {
      'invoiceId': 'INV-${rec.meterId}-${rec.billingMonth}',
      'meterId': rec.meterId,
      'billingMonth': rec.billingMonth,
      'previousReading': rec.previousReading,
      'currentReading': rec.currentReading,
      'consumption': rec.consumption,
      'ratePerUnit': rec.ratePerUnit,
      'fixedFee': rec.fixedFee,
      'totalAmount': rec.totalAmount,
      'receiptPhotoPath': rec.receiptPhotoPath,
      'isPeriodSnapshotLocked': rec.isPeriodSnapshotLocked,
    };
  }
}
