import 'package:flutter/material.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const WaterSystemApp());
}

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

class WaterSystemApp extends StatelessWidget {
  const WaterSystemApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Water Billing System',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        useMaterial3: true,
      ),
      home: const BillingDashboardScreen(),
    );
  }
}

class BillingDashboardScreen extends StatefulWidget {
  const BillingDashboardScreen({super.key});

  @override
  State<BillingDashboardScreen> createState() => _BillingDashboardScreenState();
}

class _BillingDashboardScreenState extends State<BillingDashboardScreen> {
  final BillingLedgerService _ledgerService = BillingLedgerService();

  final TextEditingController _meterIdController =
      TextEditingController(text: 'MTR-001');
  final TextEditingController _monthController =
      TextEditingController(text: '2026-12');
  final TextEditingController _currentReadingController =
      TextEditingController();
  final TextEditingController _rateController =
      TextEditingController(text: '1.5');
  final TextEditingController _fixedFeeController =
      TextEditingController(text: '10.0');

  String? _statusMessage;
  bool _isError = false;

  @override
  void initState() {
    super.initState();
    try {
      _ledgerService.addMonthlyReading(
        recordId: 'REC-2026-11-MTR-001',
        meterId: 'MTR-001',
        billingMonth: '2026-11',
        currentReading: 120.0,
        ratePerUnit: 1.0,
        fixedFee: 10.0,
      );
    } catch (_) {}
  }

  @override
  void dispose() {
    _meterIdController.dispose();
    _monthController.dispose();
    _currentReadingController.dispose();
    _rateController.dispose();
    _fixedFeeController.dispose();
    _ledgerService.dispose();
    super.dispose();
  }

  void _showFeedback(String message, {bool isError = false}) {
    setState(() {
      _statusMessage = message;
      _isError = isError;
    });
  }

  void _handleAddReading() {
    final meterId = _meterIdController.text.trim();
    final month = _monthController.text.trim();
    final currentReading = double.tryParse(_currentReadingController.text.trim());
    final rate = double.tryParse(_rateController.text.trim());
    final fixedFee = double.tryParse(_fixedFeeController.text.trim()) ?? 0.0;

    if (meterId.isEmpty ||
        month.isEmpty ||
        currentReading == null ||
        rate == null) {
      _showFeedback(
        'Please enter valid meter ID, billing month, current reading, and rate.',
        isError: true,
      );
      return;
    }

    try {
      final record = _ledgerService.addMonthlyReading(
        recordId: 'REC-$month-$meterId-${DateTime.now().millisecondsSinceEpoch}',
        meterId: meterId,
        billingMonth: month,
        currentReading: currentReading,
        ratePerUnit: rate,
        fixedFee: fixedFee,
      );
      _currentReadingController.clear();
      _showFeedback(
        'Saved independent invoice for ${record.billingMonth}: Total = ${record.totalAmount.toStringAsFixed(2)}',
      );
    } catch (e) {
      _showFeedback(e.toString(), isError: true);
    }
  }

  void _handleEditSelectedMonth(MonthlyBillingRecord record) {
    final newCurrent =
        double.tryParse(_currentReadingController.text.trim()) ??
            record.currentReading;
    final newRate =
        double.tryParse(_rateController.text.trim()) ?? record.ratePerUnit;
    final newFixed =
        double.tryParse(_fixedFeeController.text.trim()) ?? record.fixedFee;

    try {
      final updated = _ledgerService.editMonthlyReadingForCurrentPeriodOnly(
        meterId: record.meterId,
        targetBillingMonth: record.billingMonth,
        newCurrentReading: newCurrent,
        newRatePerUnit: newRate,
        newFixedFee: newFixed,
      );
      _currentReadingController.clear();
      _showFeedback(
        'Updated ONLY ${updated.billingMonth} invoice: Total = ${updated.totalAmount.toStringAsFixed(2)}',
      );
    } catch (e) {
      _showFeedback(e.toString(), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final meterId = _meterIdController.text.trim().isEmpty
        ? 'MTR-001'
        : _meterIdController.text.trim();

    return AnimatedBuilder(
      animation: _ledgerService,
      builder: (context, _) {
        final records = _ledgerService.getRecordsForMeter(meterId);

        return Scaffold(
          appBar: AppBar(
            title: const Text('Water Meter & Independent Invoices'),
          ),
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _meterIdController,
                  decoration: const InputDecoration(
                    labelText: 'Meter ID',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _monthController,
                        decoration: const InputDecoration(
                          labelText: 'Month (e.g. 2026-12)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _currentReadingController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Current Reading',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _rateController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Rate / Unit',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _fixedFeeController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Fixed Fee',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ElevatedButton(
                  onPressed: _handleAddReading,
                  child: const Text('Add Monthly Reading (Independent Invoice)'),
                ),
                if (_statusMessage != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _statusMessage!,
                    style: TextStyle(
                      color: _isError ? Colors.red : Colors.green.shade800,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                const Text(
                  'Independent Monthly Records',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: records.isEmpty
                      ? const Center(child: Text('No records yet.'))
                      : ListView.builder(
                          itemCount: records.length,
                          itemBuilder: (context, index) {
                            final r = records[index];
                            return Card(
                              child: ListTile(
                                title: Text(
                                  '${r.billingMonth} | Total: ${r.totalAmount.toStringAsFixed(2)}',
                                ),
                                subtitle: Text(
                                  'Prev: ${r.previousReading} -> Curr: ${r.currentReading} | Usage: ${r.consumption} | Rate: ${r.ratePerUnit}',
                                ),
                                trailing: IconButton(
                                  icon: const Icon(Icons.edit),
                                  tooltip: 'Edit this month only',
                                  onPressed: () => _handleEditSelectedMonth(r),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
