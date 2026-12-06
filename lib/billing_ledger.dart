enum PaymentMethod {
  cash,
  bankTransfer,
  wallet,
  card,
}

enum LedgerEntryType {
  invoiceIssued,
  partialPayment,
  fullPayment,
  paymentReversal,
  adjustmentCredit,
  adjustmentDebit,
}

class PaymentRecord {
  final String paymentId;
  final String referenceCode;
  final String invoiceId;
  final String meterId;
  final String billingPeriod;
  final int amountHalalas;
  final PaymentMethod method;
  final String collectedByStaffId;
  final DateTime createdAt;
  final bool isReversed;
  final String? reversalId;
  final String? note;

  const PaymentRecord({
    required this.paymentId,
    required this.referenceCode,
    required this.invoiceId,
    required this.meterId,
    required this.billingPeriod,
    required this.amountHalalas,
    required this.method,
    required this.collectedByStaffId,
    required this.createdAt,
    this.isReversed = false,
    this.reversalId,
    this.note,
  });

  double get amountRiyals => amountHalalas / 100.0;

  PaymentRecord markReversed(String reversalEntryId, {String? reason}) {
    return PaymentRecord(
      paymentId: paymentId,
      referenceCode: referenceCode,
      invoiceId: invoiceId,
      meterId: meterId,
      billingPeriod: billingPeriod,
      amountHalalas: amountHalalas,
      method: method,
      collectedByStaffId: collectedByStaffId,
      createdAt: createdAt,
      isReversed: true,
      reversalId: reversalEntryId,
      note: reason ?? note,
    );
  }

  Map<String, dynamic> toJson() => {
        'paymentId': paymentId,
        'referenceCode': referenceCode,
        'invoiceId': invoiceId,
        'meterId': meterId,
        'billingPeriod': billingPeriod,
        'amountHalalas': amountHalalas,
        'method': method.name,
        'collectedByStaffId': collectedByStaffId,
        'createdAt': createdAt.toIso8601String(),
        'isReversed': isReversed,
        'reversalId': reversalId,
        'note': note,
      };

  factory PaymentRecord.fromJson(Map<String, dynamic> json) {
    return PaymentRecord(
      paymentId: json['paymentId'] as String,
      referenceCode: json['referenceCode'] as String,
      invoiceId: json['invoiceId'] as String,
      meterId: json['meterId'] as String,
      billingPeriod: json['billingPeriod'] as String,
      amountHalalas: (json['amountHalalas'] as num).round(),
      method: PaymentMethod.values.firstWhere(
        (m) => m.name == json['method'],
        orElse: () => PaymentMethod.cash,
      ),
      collectedByStaffId: json['collectedByStaffId'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String),
      isReversed: json['isReversed'] as bool? ?? false,
      reversalId: json['reversalId'] as String?,
      note: json['note'] as String?,
    );
  }
}

class LedgerEntry {
  final String entryId;
  final String invoiceId;
  final String meterId;
  final String billingPeriod;
  final LedgerEntryType type;
  final int deltaHalalas;
  final String referenceCode;
  final String actorId;
  final DateTime timestamp;
  final String? relatedEntryId;
  final String? description;

  const LedgerEntry({
    required this.entryId,
    required this.invoiceId,
    required this.meterId,
    required this.billingPeriod,
    required this.type,
    required this.deltaHalalas,
    required this.referenceCode,
    required this.actorId,
    required this.timestamp,
    this.relatedEntryId,
    this.description,
  });

  double get deltaRiyals => deltaHalalas / 100.0;

  Map<String, dynamic> toJson() => {
        'entryId': entryId,
        'invoiceId': invoiceId,
        'meterId': meterId,
        'billingPeriod': billingPeriod,
        'type': type.name,
        'deltaHalalas': deltaHalalas,
        'referenceCode': referenceCode,
        'actorId': actorId,
        'timestamp': timestamp.toIso8601String(),
        'relatedEntryId': relatedEntryId,
        'description': description,
      };

  factory LedgerEntry.fromJson(Map<String, dynamic> json) {
    return LedgerEntry(
      entryId: json['entryId'] as String,
      invoiceId: json['invoiceId'] as String,
      meterId: json['meterId'] as String,
      billingPeriod: json['billingPeriod'] as String,
      type: LedgerEntryType.values.firstWhere(
        (t) => t.name == json['type'],
        orElse: () => LedgerEntryType.partialPayment,
      ),
      deltaHalalas: (json['deltaHalalas'] as num).round(),
      referenceCode: json['referenceCode'] as String,
      actorId: json['actorId'] as String,
      timestamp: DateTime.parse(json['timestamp'] as String),
      relatedEntryId: json['relatedEntryId'] as String?,
      description: json['description'] as String?,
    );
  }
}

class InvoiceLedgerRecord {
  final String invoiceId;
  final String meterId;
  final String billingPeriod;
  final int originalAmountHalalas;
  final DateTime issuedAt;
  final bool isFinalized;

  const InvoiceLedgerRecord({
    required this.invoiceId,
    required this.meterId,
    required this.billingPeriod,
    required this.originalAmountHalalas,
    required this.issuedAt,
    this.isFinalized = true,
  });

  double get originalAmountRiyals => originalAmountHalalas / 100.0;
}

class BillingLedgerService {
  final List<PaymentRecord> payments = [];
  final List<LedgerEntry> ledgerEntries = [];

  void registerIssuedInvoice(InvoiceLedgerRecord invoice, String actorId) {
    final alreadyExists = ledgerEntries.any(
      (e) => e.invoiceId == invoice.invoiceId && e.type == LedgerEntryType.invoiceIssued,
    );
    if (alreadyExists) return;

    ledgerEntries.add(
      LedgerEntry(
        entryId: 'LED_${invoice.invoiceId}_ISSUED',
        invoiceId: invoice.invoiceId,
        meterId: invoice.meterId,
        billingPeriod: invoice.billingPeriod,
        type: LedgerEntryType.invoiceIssued,
        deltaHalalas: invoice.originalAmountHalalas,
        referenceCode: 'INV-${invoice.invoiceId}',
        actorId: actorId,
        timestamp: invoice.issuedAt,
        description: 'إصدار الفاتورة الأصلية للفترة ${invoice.billingPeriod}',
      ),
    );
  }

  int totalPaidHalalas(String invoiceId) {
    return payments
        .where((p) => p.invoiceId == invoiceId && !p.isReversed)
        .fold<int>(0, (sum, p) => sum + p.amountHalalas);
  }

  int remainingHalalas(InvoiceLedgerRecord invoice) {
    final rem = invoice.originalAmountHalalas - totalPaidHalalas(invoice.invoiceId);
    return rem < 0 ? 0 : rem;
  }

  bool isInvoicePaidInFull(InvoiceLedgerRecord invoice) {
    return remainingHalalas(invoice) == 0;
  }

  PaymentRecord recordPayment({
    required InvoiceLedgerRecord invoice,
    required int paidAmountHalalas,
    required PaymentMethod method,
    required String staffId,
    required String referenceCode,
    DateTime? paidAt,
    String? note,
  }) {
    if (paidAmountHalalas <= 0) {
      throw ArgumentError('قيمة الدفعة يجب أن تكون أكبر من صفر.');
    }

    final currentRemaining = remainingHalalas(invoice);
    if (currentRemaining <= 0) {
      throw StateError('الفاتورة مسددة بالكامل بالفعل.');
    }

    if (paidAmountHalalas > currentRemaining) {
      throw StateError(
        'مبلغ الدفعة (${(paidAmountHalalas / 100).toStringAsFixed(2)}) أكبر من المتبقي (${(currentRemaining / 100).toStringAsFixed(2)}).',
      );
    }

    final timestamp = paidAt ?? DateTime.now();
    final paymentId = 'PAY_${timestamp.microsecondsSinceEpoch}_${payments.length + 1}';
    final isFull = (currentRemaining - paidAmountHalalas) == 0;

    final payment = PaymentRecord(
      paymentId: paymentId,
      referenceCode: referenceCode,
      invoiceId: invoice.invoiceId,
      meterId: invoice.meterId,
      billingPeriod: invoice.billingPeriod,
      amountHalalas: paidAmountHalalas,
      method: method,
      collectedByStaffId: staffId,
      createdAt: timestamp,
      note: note,
    );

    payments.add(payment);

    ledgerEntries.add(
      LedgerEntry(
        entryId: 'LED_$paymentId',
        invoiceId: invoice.invoiceId,
        meterId: invoice.meterId,
        billingPeriod: invoice.billingPeriod,
        type: isFull ? LedgerEntryType.fullPayment : LedgerEntryType.partialPayment,
        deltaHalalas: -paidAmountHalalas,
        referenceCode: referenceCode,
        actorId: staffId,
        timestamp: timestamp,
        relatedEntryId: paymentId,
        description: isFull
            ? 'سداد كامل للفاتورة ${invoice.invoiceId}'
            : 'دفعة جزئية للفاتورة ${invoice.invoiceId}',
      ),
    );

    return payment;
  }

  LedgerEntry reversePayment({
    required String paymentId,
    required String actorId,
    required String reason,
    DateTime? reversedAt,
  }) {
    final index = payments.indexWhere((p) => p.paymentId == paymentId);
    if (index == -1) {
      throw ArgumentError('عملية الدفع غير موجودة.');
    }

    final originalPayment = payments[index];
    if (originalPayment.isReversed) {
      throw StateError('تم إلغاء هذه الدفعة مسبقاً.');
    }

    final timestamp = reversedAt ?? DateTime.now();
    final reversalId = 'REV_${timestamp.microsecondsSinceEpoch}';

    payments[index] = originalPayment.markReversed(reversalId, reason: reason);

    final reversalEntry = LedgerEntry(
      entryId: reversalId,
      invoiceId: originalPayment.invoiceId,
      meterId: originalPayment.meterId,
      billingPeriod: originalPayment.billingPeriod,
      type: LedgerEntryType.paymentReversal,
      deltaHalalas: originalPayment.amountHalalas,
      referenceCode: 'REV-${originalPayment.referenceCode}',
      actorId: actorId,
      timestamp: timestamp,
      relatedEntryId: originalPayment.paymentId,
      description: 'عكس دفعة (${originalPayment.referenceCode}) - السبب: $reason',
    );

    ledgerEntries.add(reversalEntry);
    return reversalEntry;
  }

  Map<String, dynamic> getInvoiceStatement(InvoiceLedgerRecord invoice) {
    final invoicePayments = payments.where((p) => p.invoiceId == invoice.invoiceId).toList();
    final paid = totalPaidHalalas(invoice.invoiceId);
    final remaining = remainingHalalas(invoice);

    return {
      'invoiceId': invoice.invoiceId,
      'originalAmount': invoice.originalAmountRiyals,
      'totalPaid': paid / 100.0,
      'remaining': remaining / 100.0,
      'isPaidInFull': remaining == 0,
      'payments': invoicePayments.map((p) => p.toJson()).toList(),
    };
  }
}
