import 'package:flutter/material.dart';
import 'billing_ledger_independent.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const WaterSystemApp());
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
    // Seed initial independent historical reading for demonstration.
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
