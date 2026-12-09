# قاعدة البيانات (PostgreSQL 16+)

## التشغيل
```bash
createdb water
psql -v ON_ERROR_STOP=1 -d water -f migrations/001_init.sql
psql -v ON_ERROR_STOP=1 -d water -f migrations/002_billing_functions.sql
```

## الاختبارات
```bash
psql -v ON_ERROR_STOP=1 -d water -f tests/billing_test.sql   # يطبع ALL_DB_TESTS_PASSED
```
الاختبارات داخل معاملة تُلغى في النهاية، فلا تترك بيانات.

## قواعد أساسية
- المبالغ `NUMERIC(14,2)`، والشهر = أول يوم فيه (`2026-12-01`).
- الفواتير والمدفوعات لا تُحذف ولا تُعدّل: **إبطال** الفاتورة أو **عكس** الدفعة مع سبب.
- كل العمليات المالية عبر الدوال: `record_reading`, `issue_invoice`, `void_invoice`,
  `record_payment`, `reverse_payment`, `submit_deposit`, `review_deposit`,
  `replace_meter_device`, `set_meter_status`.
- الدفعات تُوزَّع تلقائياً: المتأخرات المرحّلة أولاً، ثم الفواتير الأقدم. الزائد يبقى رصيداً دائناً.
- `idempotency_key` يمنع تسجيل الدفعة مرتين عند انقطاع الشبكة وإعادة الإرسال.
- الأرصدة من العروض `meter_balances` و `invoice_balances`.
