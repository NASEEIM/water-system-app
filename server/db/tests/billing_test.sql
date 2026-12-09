-- اختبارات منطق الفوترة والسداد وحماية السجلات
-- تشغيل: psql -v ON_ERROR_STOP=1 -d <db> -f billing_test.sql
-- كل الاختبارات داخل معاملة تُلغى في النهاية فلا تترك أثراً.
\set ON_ERROR_STOP 1
BEGIN;
SET search_path = app, public;

-- ------------------------------------------------------------------
-- تجهيز: مسؤول، موظف محصّل بصلاحيات محدودة، عميل، عداد
-- ------------------------------------------------------------------
CREATE TEMP TABLE t (k text PRIMARY KEY, id uuid);

WITH a AS (INSERT INTO users (role, username, display_name, password_hash)
           VALUES ('admin', 'admin_test', 'Admin', 'scrypt$test') RETURNING id)
INSERT INTO t SELECT 'admin', id FROM a;
WITH s AS (INSERT INTO users (role, username, display_name, password_hash)
           VALUES ('staff', 'collector1', 'Collector', 'scrypt$test') RETURNING id)
INSERT INTO t SELECT 'staff', id FROM s;
INSERT INTO staff_permissions (user_id, permission)
SELECT (SELECT id FROM t WHERE k='staff'), p
FROM unnest(ARRAY['readings.record','payments.record']::staff_permission[]) p;
WITH c AS (INSERT INTO users (role, username, display_name, password_hash)
           VALUES ('customer', 'cust1', 'Customer', 'scrypt$test') RETURNING id)
INSERT INTO t SELECT 'custuser', id FROM c;
WITH c AS (INSERT INTO customers (full_name, user_id)
           VALUES ('عميل تجريبي', (SELECT id FROM t WHERE k='custuser')) RETURNING id)
INSERT INTO t SELECT 'customer', id FROM c;
WITH m AS (INSERT INTO meters (meter_number, customer_id, unit_price, subscription_fee,
                               initial_reading, opening_arrears, created_by)
           VALUES ('M-1001', (SELECT id FROM t WHERE k='customer'), 2.5, 10, 100, 50,
                   (SELECT id FROM t WHERE k='admin')) RETURNING id)
INSERT INTO t SELECT 'meter', id FROM m;

CREATE FUNCTION pg_temp.id(p text) RETURNS uuid LANGUAGE sql AS $$ SELECT id FROM t WHERE k = p $$;

-- مساعد: يتأكد أن عبارة SQL تفشل
CREATE FUNCTION pg_temp.expect_error(p_sql text, p_label text) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
  BEGIN
    EXECUTE p_sql;
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'PASS (rejected): % -> %', p_label, SQLERRM;
    RETURN;
  END;
  RAISE EXCEPTION 'FAIL: expected error — %', p_label;
END $$;

-- ------------------------------------------------------------------
-- 1) القراءات
-- ------------------------------------------------------------------
DO $$
DECLARE r readings;
BEGIN
  r := record_reading(pg_temp.id('staff'), pg_temp.id('meter'), '2026-10-01', 120);
  ASSERT r.previous_reading = 100, 'previous should come from initial_reading';
  ASSERT r.consumption = 20, 'consumption 20';
  r := record_reading(pg_temp.id('staff'), pg_temp.id('meter'), '2026-11-01', 150);
  ASSERT r.previous_reading = 120, 'previous should be last month current';
  RAISE NOTICE 'PASS: readings chain';
END $$;

SELECT pg_temp.expect_error(format($q$SELECT record_reading(%L, %L, '2026-12-01', 140)$q$,
  pg_temp.id('staff'), pg_temp.id('meter')), 'reading lower than previous');
SELECT pg_temp.expect_error(format($q$SELECT record_reading(%L, %L, '2026-09-01', 110)$q$,
  pg_temp.id('staff'), pg_temp.id('meter')), 'reading older than an existing later reading');
SELECT pg_temp.expect_error(format($q$SELECT record_reading(%L, %L, '2099-01-01', 999)$q$,
  pg_temp.id('staff'), pg_temp.id('meter')), 'reading for a future month');
SELECT pg_temp.expect_error(format($q$SELECT record_reading(%L, %L, '2026-12-01', 200)$q$,
  pg_temp.id('custuser'), pg_temp.id('meter')), 'customer cannot record readings');

-- ------------------------------------------------------------------
-- 2) الفواتير والصلاحيات
-- ------------------------------------------------------------------
SELECT pg_temp.expect_error(format($q$SELECT issue_invoice(%L, %L, '2026-10-01')$q$,
  pg_temp.id('staff'), pg_temp.id('meter')), 'staff without invoices.issue cannot issue');

DO $$
DECLARE i invoices;
BEGIN
  i := issue_invoice(pg_temp.id('admin'), pg_temp.id('meter'), '2026-10-01');
  ASSERT i.consumption_amount = 50.00, format('20 * 2.5 = 50, got %s', i.consumption_amount);
  ASSERT i.total = 60.00, 'total = 50 + subscription 10';
  INSERT INTO t VALUES ('inv_oct', i.id);
  i := issue_invoice(pg_temp.id('admin'), pg_temp.id('meter'), '2026-11-01');
  ASSERT i.total = 85.00, '30 * 2.5 + 10 = 85';
  INSERT INTO t VALUES ('inv_nov', i.id);
  RAISE NOTICE 'PASS: invoice amounts';
END $$;

SELECT pg_temp.expect_error(format($q$SELECT issue_invoice(%L, %L, '2026-10-01')$q$,
  pg_temp.id('admin'), pg_temp.id('meter')), 'duplicate invoice for same month');
SELECT pg_temp.expect_error(format($q$SELECT issue_invoice(%L, %L, '2026-08-01', 40)$q$,
  pg_temp.id('admin'), pg_temp.id('meter')), 'manual amount without note');
SELECT pg_temp.expect_error(format($q$SELECT issue_invoice(%L, %L, '2026-08-01')$q$,
  pg_temp.id('admin'), pg_temp.id('meter')), 'invoice without reading');

-- ------------------------------------------------------------------
-- 3) السداد: المتأخرات أولاً ثم الأقدم، جزئي، زائد، منع التكرار
-- الرصيد: متأخرات 50 + أكتوبر 60 + نوفمبر 85 = 195
-- ------------------------------------------------------------------
DO $$
DECLARE p payments; b record;
BEGIN
  SELECT * INTO b FROM meter_balances WHERE meter_id = pg_temp.id('meter');
  ASSERT b.amount_due = 195.00, format('due 195, got %s', b.amount_due);

  p := record_payment(pg_temp.id('staff'), pg_temp.id('meter'), 80, 'cash', NULL, NULL, 'key-1');
  INSERT INTO t VALUES ('pay1', p.id);
  -- 80 => 50 للمتأخرات + 30 لأكتوبر
  ASSERT (SELECT paid FROM invoice_balances WHERE invoice_id = pg_temp.id('inv_oct')) = 30, 'oct partially paid 30';
  ASSERT (SELECT payment_state FROM invoice_balances WHERE invoice_id = pg_temp.id('inv_oct')) = 'partial', 'oct partial';
  ASSERT (SELECT paid FROM invoice_balances WHERE invoice_id = pg_temp.id('inv_nov')) = 0, 'nov untouched';

  -- إعادة إرسال نفس الطلب لا تُنشئ دفعة جديدة
  p := record_payment(pg_temp.id('staff'), pg_temp.id('meter'), 80, 'cash', NULL, NULL, 'key-1');
  ASSERT p.id = pg_temp.id('pay1'), 'idempotent retry returns the same payment';
  ASSERT (SELECT count(*) FROM payments WHERE meter_id = pg_temp.id('meter')) = 1, 'only one payment row';

  -- دفعة 150: 30 تكمل أكتوبر، 85 نوفمبر، 35 رصيد دائن
  p := record_payment(pg_temp.id('staff'), pg_temp.id('meter'), 150, 'bank_transfer', 'TRX-9');
  INSERT INTO t VALUES ('pay2', p.id);
  SELECT * INTO b FROM meter_balances WHERE meter_id = pg_temp.id('meter');
  ASSERT b.amount_due = 0 AND b.credit = 35.00, format('credit 35, got due=%s credit=%s', b.amount_due, b.credit);
  ASSERT (SELECT payment_state FROM invoice_balances WHERE invoice_id = pg_temp.id('inv_nov')) = 'paid', 'nov paid';
  RAISE NOTICE 'PASS: payment allocation, idempotency, credit';
END $$;

SELECT pg_temp.expect_error(format($q$SELECT record_payment(%L, %L, 99, 'cash', NULL, NULL, 'key-1')$q$,
  pg_temp.id('staff'), pg_temp.id('meter')), 'idempotency key reused with different amount');
SELECT pg_temp.expect_error(format($q$SELECT record_payment(%L, %L, -5, 'cash')$q$,
  pg_temp.id('staff'), pg_temp.id('meter')), 'negative payment');
SELECT pg_temp.expect_error(format($q$SELECT record_payment(%L, %L, 10.555, 'cash')$q$,
  pg_temp.id('staff'), pg_temp.id('meter')), 'payment with more than 2 decimals');

-- الرصيد الدائن يُخصم تلقائياً من الفاتورة الجديدة
DO $$
DECLARE i invoices; r readings;
BEGIN
  r := record_reading(pg_temp.id('staff'), pg_temp.id('meter'), '2026-12-01', 160);
  i := issue_invoice(pg_temp.id('admin'), pg_temp.id('meter'), '2026-12-01');
  ASSERT i.total = 35.00, '10 * 2.5 + 10 = 35';
  ASSERT (SELECT payment_state FROM invoice_balances WHERE invoice_id = i.id) = 'paid',
    'credit should cover the new invoice';
  INSERT INTO t VALUES ('inv_dec', i.id);
  RAISE NOTICE 'PASS: credit applied to new invoice';
END $$;

-- ------------------------------------------------------------------
-- 4) العكس والإبطال
-- ------------------------------------------------------------------
SELECT pg_temp.expect_error(format($q$SELECT reverse_payment(%L, %L, 'test')$q$,
  pg_temp.id('staff'), pg_temp.id('pay2')), 'staff without payments.reverse cannot reverse');
SELECT pg_temp.expect_error(format($q$SELECT reverse_payment(%L, %L, '  ')$q$,
  pg_temp.id('admin'), pg_temp.id('pay2')), 'reversal without reason');

DO $$
DECLARE b record;
BEGIN
  PERFORM reverse_payment(pg_temp.id('admin'), pg_temp.id('pay2'), 'شيك مرتجع');
  SELECT * INTO b FROM meter_balances WHERE meter_id = pg_temp.id('meter');
  -- المستحق: 50 + 60 + 85 + 35 = 230 - 80 = 150
  ASSERT b.amount_due = 150.00, format('due after reversal 150, got %s', b.amount_due);
  ASSERT (SELECT payment_state FROM invoice_balances WHERE invoice_id = pg_temp.id('inv_nov')) = 'unpaid', 'nov unpaid again';
  RAISE NOTICE 'PASS: payment reversal restores debt';
END $$;

SELECT pg_temp.expect_error(format($q$SELECT reverse_payment(%L, %L, 'again')$q$,
  pg_temp.id('admin'), pg_temp.id('pay2')), 'double reversal');

DO $$
DECLARE b record;
BEGIN
  -- إبطال أكتوبر (مسدد منه 30) => الـ 30 تنتقل لنوفمبر
  PERFORM void_invoice(pg_temp.id('admin'), pg_temp.id('inv_oct'), 'قراءة خاطئة');
  ASSERT (SELECT paid FROM invoice_balances WHERE invoice_id = pg_temp.id('inv_nov')) = 30,
    'released money moves to next open invoice';
  SELECT * INTO b FROM meter_balances WHERE meter_id = pg_temp.id('meter');
  ASSERT b.amount_due = 90.00, format('due 50+85+35-80 = 90, got %s', b.amount_due);
  RAISE NOTICE 'PASS: void invoice re-allocates payments';
END $$;

-- ------------------------------------------------------------------
-- 5) الحماية من التلاعب المباشر
-- ------------------------------------------------------------------
SELECT pg_temp.expect_error(format($q$UPDATE invoices SET consumption_amount = 1 WHERE id = %L$q$,
  pg_temp.id('inv_nov')), 'direct invoice amount edit');
SELECT pg_temp.expect_error(format($q$DELETE FROM invoices WHERE id = %L$q$,
  pg_temp.id('inv_nov')), 'delete invoice');
SELECT pg_temp.expect_error(format($q$UPDATE invoices SET status = 'issued' WHERE id = %L$q$,
  pg_temp.id('inv_oct')), 'un-void an invoice');
SELECT pg_temp.expect_error(format($q$UPDATE payments SET amount = 1000 WHERE id = %L$q$,
  pg_temp.id('pay1')), 'direct payment amount edit');
SELECT pg_temp.expect_error(format($q$DELETE FROM payments WHERE id = %L$q$,
  pg_temp.id('pay1')), 'delete payment');
SELECT pg_temp.expect_error($q$DELETE FROM audit_log$q$, 'delete audit log');
SELECT pg_temp.expect_error($q$UPDATE audit_log SET action = 'x'$q$, 'edit audit log');
SELECT pg_temp.expect_error($q$DELETE FROM payment_allocations$q$, 'delete allocations');
SELECT pg_temp.expect_error(format($q$DELETE FROM meters WHERE id = %L$q$,
  pg_temp.id('meter')), 'delete meter');
SELECT pg_temp.expect_error(format($q$UPDATE readings SET current_reading = 999 WHERE meter_id = %L AND period = '2026-11-01'$q$,
  pg_temp.id('meter')), 'edit an invoiced reading');
SELECT pg_temp.expect_error($q$INSERT INTO users (role, username, display_name, password_hash)
  VALUES ('admin', 'plain', 'x', '1234')$q$, 'plaintext password rejected');

-- ------------------------------------------------------------------
-- 6) استبدال الجهاز
-- ------------------------------------------------------------------
DO $$
DECLARE r readings;
BEGIN
  INSERT INTO meters (meter_number, customer_id, initial_reading, created_by)
  VALUES ('M-2002', pg_temp.id('customer'), 500, pg_temp.id('admin'));
  INSERT INTO t SELECT 'meter2', id FROM meters WHERE meter_number = 'M-2002';
  r := record_reading(pg_temp.id('admin'), pg_temp.id('meter2'), '2026-10-01', 540);
  PERFORM replace_meter_device(pg_temp.id('admin'), pg_temp.id('meter2'), 'DEV-NEW', 0, '2026-11-01');
  r := record_reading(pg_temp.id('admin'), pg_temp.id('meter2'), '2026-11-01', 12);
  ASSERT r.previous_reading = 0 AND r.consumption = 12, 'new device starts from its start reading';
  RAISE NOTICE 'PASS: device replacement';
END $$;

-- ------------------------------------------------------------------
-- 7) إيصالات الإيداع
-- ------------------------------------------------------------------
DO $$
DECLARE d deposit_submissions; b_before numeric; b_after numeric;
BEGIN
  SELECT amount_due INTO b_before FROM meter_balances WHERE meter_id = pg_temp.id('meter');
  d := submit_deposit(pg_temp.id('custuser'), pg_temp.id('meter'), 40, 'كريمي', 'K-1');
  ASSERT d.status = 'pending', 'pending';
  d := review_deposit(pg_temp.id('admin'), d.id, true, 'تم التحقق');
  ASSERT d.status = 'approved' AND d.payment_id IS NOT NULL, 'approved creates payment';
  SELECT amount_due INTO b_after FROM meter_balances WHERE meter_id = pg_temp.id('meter');
  ASSERT b_after = b_before - 40, 'deposit reduces balance';
  INSERT INTO t VALUES ('dep1', d.id);
  RAISE NOTICE 'PASS: deposit approval';
END $$;

SELECT pg_temp.expect_error(format($q$SELECT review_deposit(%L, %L, true)$q$,
  pg_temp.id('admin'), pg_temp.id('dep1')), 'deposit reviewed twice');
DO $$
DECLARE other uuid;
BEGIN
  INSERT INTO users (role, username, display_name, password_hash)
  VALUES ('customer', 'cust2', 'Other', 'scrypt$test') RETURNING id INTO other;
  BEGIN
    PERFORM submit_deposit(other, pg_temp.id('meter'), 10, 'x');
    RAISE EXCEPTION 'FAIL: customer submitted deposit for a meter that is not theirs';
  EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE 'PASS (rejected): customer cannot submit for another customer''s meter';
  END;
END $$;

-- سجل التدقيق يحتوي العمليات
DO $$
BEGIN
  ASSERT (SELECT count(*) FROM audit_log WHERE action IN
          ('invoice.issue','payment.record','payment.reverse','invoice.void','deposit.approve')) >= 7,
    'audit entries recorded';
  RAISE NOTICE 'PASS: audit log populated';
END $$;

ROLLBACK;
\echo ALL_DB_TESTS_PASSED
