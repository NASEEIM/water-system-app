-- =====================================================================
-- Migration 002: منطق الفوترة والسداد داخل قاعدة البيانات
--
-- كل دالة مالية:
--   1) تتحقق من صلاحية المنفّذ (actor) — حماية إضافية حتى لو أخطأ الخادم.
--   2) تقفل سجل العداد (FOR UPDATE) لمنع التعارض بين جهازين في نفس اللحظة.
--   3) تكتب في سجل التدقيق.
-- =====================================================================

BEGIN;
SET search_path = app, public;

-- ---------------------------------------------------------------------
-- الصلاحيات
-- ---------------------------------------------------------------------
CREATE FUNCTION app.has_permission(p_actor uuid, p_perm app.staff_permission)
RETURNS boolean
LANGUAGE sql STABLE AS $$
  SELECT EXISTS (
    SELECT 1 FROM app.users u
    WHERE u.id = p_actor AND u.is_active
      AND (u.role = 'admin'
           OR (u.role = 'staff' AND EXISTS (
                 SELECT 1 FROM app.staff_permissions sp
                 WHERE sp.user_id = u.id AND sp.permission = p_perm)))
  );
$$;

CREATE FUNCTION app.assert_permission(p_actor uuid, p_perm app.staff_permission)
RETURNS void
LANGUAGE plpgsql STABLE AS $$
BEGIN
  IF NOT app.has_permission(p_actor, p_perm) THEN
    RAISE EXCEPTION 'لا تملك صلاحية تنفيذ هذه العملية (%)', p_perm
      USING ERRCODE = '42501';
  END IF;
END $$;

CREATE FUNCTION app.write_audit(
  p_actor uuid, p_action text, p_entity_type text, p_entity_id text,
  p_details jsonb DEFAULT '{}'::jsonb)
RETURNS void
LANGUAGE sql AS $$
  INSERT INTO app.audit_log (actor_id, action, entity_type, entity_id, details, ip)
  VALUES (p_actor, p_action, p_entity_type, p_entity_id, coalesce(p_details, '{}'::jsonb),
          nullif(current_setting('app.client_ip', true), '')::inet);
$$;

CREATE FUNCTION app.default_unit_price() RETURNS numeric
LANGUAGE sql STABLE AS $$
  SELECT coalesce((SELECT (value #>> '{}')::numeric FROM app.settings
                   WHERE key = 'default_unit_price'), 0);
$$;

CREATE FUNCTION app.lock_meter(p_meter uuid) RETURNS app.meters
LANGUAGE plpgsql AS $$
DECLARE m app.meters;
BEGIN
  SELECT * INTO m FROM app.meters WHERE id = p_meter FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'العداد غير موجود' USING ERRCODE = 'P0002';
  END IF;
  RETURN m;
END $$;

-- ---------------------------------------------------------------------
-- العروض (Views) للأرصدة
-- ---------------------------------------------------------------------
-- المبلغ المسدد لكل فاتورة = مجموع التخصيصات من دفعات غير معكوسة
CREATE VIEW app.invoice_balances AS
SELECT i.id AS invoice_id,
       i.invoice_no,
       i.meter_id,
       i.period,
       i.status,
       i.total,
       coalesce(pa.paid, 0)::numeric(14,2) AS paid,
       CASE WHEN i.status = 'void' THEN 0
            ELSE greatest(i.total - coalesce(pa.paid, 0), 0) END::numeric(14,2) AS remaining,
       CASE WHEN i.status = 'void' THEN 'void'
            WHEN coalesce(pa.paid, 0) >= i.total THEN 'paid'
            WHEN coalesce(pa.paid, 0) > 0 THEN 'partial'
            ELSE 'unpaid' END AS payment_state
FROM app.invoices i
LEFT JOIN LATERAL (
  SELECT sum(a.amount) AS paid
  FROM app.payment_allocations a
  JOIN app.payments p ON p.id = a.payment_id AND p.reversed_at IS NULL
  WHERE a.invoice_id = i.id
) pa ON true;

CREATE VIEW app.meter_balances AS
SELECT m.id AS meter_id,
       m.meter_number,
       m.opening_arrears,
       coalesce(inv.billed, 0)::numeric(14,2)  AS billed_total,
       coalesce(pay.paid, 0)::numeric(14,2)    AS paid_total,
       (m.opening_arrears + coalesce(inv.billed, 0) - coalesce(pay.paid, 0))::numeric(14,2) AS balance,
       greatest(m.opening_arrears + coalesce(inv.billed, 0) - coalesce(pay.paid, 0), 0)::numeric(14,2) AS amount_due,
       greatest(coalesce(pay.paid, 0) - m.opening_arrears - coalesce(inv.billed, 0), 0)::numeric(14,2) AS credit
FROM app.meters m
LEFT JOIN LATERAL (
  SELECT sum(total) AS billed FROM app.invoices
  WHERE meter_id = m.id AND status = 'issued'
) inv ON true
LEFT JOIN LATERAL (
  SELECT sum(amount) AS paid FROM app.payments
  WHERE meter_id = m.id AND reversed_at IS NULL
) pay ON true;

-- ---------------------------------------------------------------------
-- توزيع الرصيد غير المخصص على المستحقات (الأقدم أولاً)
-- يُستدعى بعد كل دفعة/فاتورة/إبطال/عكس. يفترض أن العداد مقفول.
-- الترتيب: المتأخرات المرحّلة أولاً، ثم الفواتير حسب الشهر.
-- ---------------------------------------------------------------------
CREATE FUNCTION app.allocate_credit(p_meter uuid) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE
  pay          record;
  inv          record;
  v_left       numeric(14,2);
  v_take       numeric(14,2);
  v_arrears    numeric(14,2);
BEGIN
  FOR pay IN
    SELECT p.id,
           p.amount
             - coalesce((SELECT sum(a.amount) FROM app.payment_allocations a
                         JOIN app.invoices i ON i.id = a.invoice_id AND i.status = 'issued'
                         WHERE a.payment_id = p.id), 0)
             - coalesce((SELECT sum(aa.amount) FROM app.arrears_allocations aa
                         WHERE aa.payment_id = p.id), 0) AS unallocated
    FROM app.payments p
    WHERE p.meter_id = p_meter AND p.reversed_at IS NULL
    ORDER BY p.received_at, p.receipt_no
  LOOP
    v_left := pay.unallocated;
    CONTINUE WHEN v_left <= 0;

    -- 1) المتأخرات المرحّلة
    SELECT m.opening_arrears - coalesce((
             SELECT sum(aa.amount) FROM app.arrears_allocations aa
             JOIN app.payments p2 ON p2.id = aa.payment_id AND p2.reversed_at IS NULL
             WHERE aa.meter_id = m.id), 0)
      INTO v_arrears
      FROM app.meters m WHERE m.id = p_meter;
    IF v_arrears > 0 THEN
      v_take := least(v_left, v_arrears);
      INSERT INTO app.arrears_allocations (payment_id, meter_id, amount)
      VALUES (pay.id, p_meter, v_take);
      v_left := v_left - v_take;
    END IF;

    -- 2) الفواتير المفتوحة من الأقدم
    FOR inv IN
      SELECT b.invoice_id, b.remaining
      FROM app.invoice_balances b
      WHERE b.meter_id = p_meter AND b.status = 'issued' AND b.remaining > 0
      ORDER BY b.period, b.invoice_no
    LOOP
      EXIT WHEN v_left <= 0;
      v_take := least(v_left, inv.remaining);
      INSERT INTO app.payment_allocations (payment_id, invoice_id, amount)
      VALUES (pay.id, inv.invoice_id, v_take);
      v_left := v_left - v_take;
    END LOOP;
  END LOOP;
END $$;

-- ---------------------------------------------------------------------
-- تسجيل قراءة شهرية
-- ---------------------------------------------------------------------
CREATE FUNCTION app.previous_reading_for(p_meter uuid, p_period date)
RETURNS numeric
LANGUAGE plpgsql STABLE AS $$
DECLARE
  v_last_period  date;
  v_last_value   numeric;
  v_change       app.meter_device_changes;
BEGIN
  SELECT period, current_reading INTO v_last_period, v_last_value
  FROM app.readings
  WHERE meter_id = p_meter AND period < p_period
  ORDER BY period DESC LIMIT 1;

  -- آخر استبدال جهاز حتى هذا الشهر
  SELECT * INTO v_change
  FROM app.meter_device_changes
  WHERE meter_id = p_meter AND effective_period <= p_period
  ORDER BY effective_period DESC LIMIT 1;

  IF v_change.id IS NOT NULL
     AND (v_last_period IS NULL OR v_change.effective_period > v_last_period) THEN
    RETURN v_change.start_reading;
  END IF;

  IF v_last_period IS NOT NULL THEN
    RETURN v_last_value;
  END IF;

  RETURN (SELECT initial_reading FROM app.meters WHERE id = p_meter);
END $$;

CREATE FUNCTION app.record_reading(
  p_actor uuid, p_meter uuid, p_period date, p_current numeric,
  p_note text DEFAULT NULL, p_photo_path text DEFAULT NULL)
RETURNS app.readings
LANGUAGE plpgsql AS $$
DECLARE
  m       app.meters;
  v_prev  numeric;
  r       app.readings;
BEGIN
  PERFORM app.assert_permission(p_actor, 'readings.record');
  IF p_period IS NULL OR extract(day FROM p_period) <> 1 THEN
    RAISE EXCEPTION 'الشهر يجب أن يكون أول يوم من الشهر' USING ERRCODE = '22023';
  END IF;
  IF p_period > date_trunc('month', now())::date THEN
    RAISE EXCEPTION 'لا يمكن تسجيل قراءة لشهر مستقبلي' USING ERRCODE = '22023';
  END IF;
  IF p_current IS NULL OR p_current < 0 THEN
    RAISE EXCEPTION 'القراءة غير صالحة' USING ERRCODE = '22023';
  END IF;

  m := app.lock_meter(p_meter);
  IF m.status <> 'active' THEN
    RAISE EXCEPTION 'العداد غير نشط (%)', m.status USING ERRCODE = 'P0001';
  END IF;

  IF EXISTS (SELECT 1 FROM app.readings WHERE meter_id = p_meter AND period > p_period) THEN
    RAISE EXCEPTION 'توجد قراءة لشهر لاحق — لا يمكن إدخال قراءة أقدم منها' USING ERRCODE = 'P0001';
  END IF;

  v_prev := app.previous_reading_for(p_meter, p_period);
  IF p_current < v_prev THEN
    RAISE EXCEPTION 'القراءة الحالية (%) أقل من السابقة (%)', p_current, v_prev
      USING ERRCODE = '22023';
  END IF;

  SELECT * INTO r FROM app.readings WHERE meter_id = p_meter AND period = p_period;
  IF FOUND THEN
    UPDATE app.readings
       SET previous_reading = v_prev, current_reading = p_current,
           note = coalesce(p_note, note), photo_path = coalesce(p_photo_path, photo_path),
           read_by = p_actor, read_at = now()
     WHERE id = r.id
    RETURNING * INTO r;
    PERFORM app.write_audit(p_actor, 'reading.update', 'reading', r.id::text,
      jsonb_build_object('meter', m.meter_number, 'period', p_period,
                         'previous', v_prev, 'current', p_current));
  ELSE
    INSERT INTO app.readings (meter_id, period, previous_reading, current_reading,
                              note, photo_path, read_by)
    VALUES (p_meter, p_period, v_prev, p_current, p_note, p_photo_path, p_actor)
    RETURNING * INTO r;
    PERFORM app.write_audit(p_actor, 'reading.create', 'reading', r.id::text,
      jsonb_build_object('meter', m.meter_number, 'period', p_period,
                         'previous', v_prev, 'current', p_current));
  END IF;
  RETURN r;
END $$;

-- ---------------------------------------------------------------------
-- استبدال الجهاز الفيزيائي
-- ---------------------------------------------------------------------
CREATE FUNCTION app.replace_meter_device(
  p_actor uuid, p_meter uuid, p_new_serial text, p_start_reading numeric,
  p_effective_period date)
RETURNS app.meter_device_changes
LANGUAGE plpgsql AS $$
DECLARE
  m  app.meters;
  c  app.meter_device_changes;
BEGIN
  PERFORM app.assert_permission(p_actor, 'meters.edit');
  IF coalesce(trim(p_new_serial), '') = '' THEN
    RAISE EXCEPTION 'الرقم التسلسلي للجهاز الجديد مطلوب' USING ERRCODE = '22023';
  END IF;
  m := app.lock_meter(p_meter);
  IF EXISTS (SELECT 1 FROM app.readings WHERE meter_id = p_meter AND period >= p_effective_period) THEN
    RAISE EXCEPTION 'توجد قراءات في شهر الاستبدال أو بعده' USING ERRCODE = 'P0001';
  END IF;
  INSERT INTO app.meter_device_changes (meter_id, old_serial, new_serial, start_reading,
                                        effective_period, changed_by)
  VALUES (p_meter, coalesce(m.device_serial, m.meter_number), trim(p_new_serial),
          p_start_reading, p_effective_period, p_actor)
  RETURNING * INTO c;
  UPDATE app.meters SET device_serial = trim(p_new_serial) WHERE id = p_meter;
  PERFORM app.write_audit(p_actor, 'meter.device_replace', 'meter', p_meter::text,
    jsonb_build_object('old', c.old_serial, 'new', c.new_serial,
                       'start_reading', p_start_reading, 'from', p_effective_period));
  RETURN c;
END $$;

-- ---------------------------------------------------------------------
-- إصدار فاتورة
-- p_manual_amount: مبلغ يدوي (فواتير قديمة/حالات خاصة) — يتطلب ملاحظة توضيحية
-- ---------------------------------------------------------------------
CREATE FUNCTION app.issue_invoice(
  p_actor uuid, p_meter uuid, p_period date,
  p_manual_amount numeric DEFAULT NULL, p_note text DEFAULT NULL)
RETURNS app.invoices
LANGUAGE plpgsql AS $$
DECLARE
  m        app.meters;
  r        app.readings;
  v_price  numeric(10,3);
  v_cons   numeric(14,3) := 0;
  v_amount numeric(14,2);
  inv      app.invoices;
BEGIN
  PERFORM app.assert_permission(p_actor, 'invoices.issue');
  IF p_period IS NULL OR extract(day FROM p_period) <> 1 THEN
    RAISE EXCEPTION 'الشهر يجب أن يكون أول يوم من الشهر' USING ERRCODE = '22023';
  END IF;

  m := app.lock_meter(p_meter);
  IF m.status IN ('closed', 'archived') THEN
    RAISE EXCEPTION 'لا يمكن إصدار فاتورة لعداد %', m.status USING ERRCODE = 'P0001';
  END IF;

  IF EXISTS (SELECT 1 FROM app.invoices
             WHERE meter_id = p_meter AND period = p_period AND status = 'issued') THEN
    RAISE EXCEPTION 'توجد فاتورة سارية لهذا العداد في هذا الشهر' USING ERRCODE = '23505';
  END IF;

  v_price := coalesce(m.unit_price, app.default_unit_price());
  SELECT * INTO r FROM app.readings WHERE meter_id = p_meter AND period = p_period;

  IF p_manual_amount IS NOT NULL THEN
    IF p_manual_amount < 0 THEN
      RAISE EXCEPTION 'المبلغ اليدوي غير صالح' USING ERRCODE = '22023';
    END IF;
    IF coalesce(trim(p_note), '') = '' THEN
      RAISE EXCEPTION 'الفاتورة اليدوية تتطلب ملاحظة توضيحية' USING ERRCODE = '22023';
    END IF;
    v_amount := round(p_manual_amount, 2);
    v_cons   := coalesce(r.consumption, 0);
  ELSE
    IF r.id IS NULL THEN
      RAISE EXCEPTION 'لا توجد قراءة مسجلة لهذا الشهر' USING ERRCODE = 'P0001';
    END IF;
    v_cons   := r.consumption;
    v_amount := round(v_cons * v_price, 2);
  END IF;

  INSERT INTO app.invoices (meter_id, period, reading_id, consumption, unit_price,
                            consumption_amount, subscription_fee, other_fees,
                            is_manual_amount, note, issued_by)
  VALUES (p_meter, p_period, r.id, v_cons, v_price, v_amount,
          m.subscription_fee, m.other_fees, p_manual_amount IS NOT NULL, p_note, p_actor)
  RETURNING * INTO inv;

  PERFORM app.allocate_credit(p_meter);
  PERFORM app.write_audit(p_actor, 'invoice.issue', 'invoice', inv.id::text,
    jsonb_build_object('invoice_no', inv.invoice_no, 'meter', m.meter_number,
                       'period', p_period, 'total', inv.total,
                       'manual', p_manual_amount IS NOT NULL));
  RETURN inv;
END $$;

CREATE FUNCTION app.void_invoice(p_actor uuid, p_invoice uuid, p_reason text)
RETURNS app.invoices
LANGUAGE plpgsql AS $$
DECLARE
  inv app.invoices;
BEGIN
  PERFORM app.assert_permission(p_actor, 'invoices.void');
  IF coalesce(trim(p_reason), '') = '' THEN
    RAISE EXCEPTION 'سبب الإبطال مطلوب' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO inv FROM app.invoices WHERE id = p_invoice;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'الفاتورة غير موجودة' USING ERRCODE = 'P0002';
  END IF;
  PERFORM app.lock_meter(inv.meter_id);

  UPDATE app.invoices
     SET status = 'void', void_reason = trim(p_reason), voided_by = p_actor, voided_at = now()
   WHERE id = p_invoice
  RETURNING * INTO inv;

  -- المبالغ التي كانت مخصصة لهذه الفاتورة تعود رصيداً وتُوزَّع من جديد
  PERFORM app.allocate_credit(inv.meter_id);
  PERFORM app.write_audit(p_actor, 'invoice.void', 'invoice', inv.id::text,
    jsonb_build_object('invoice_no', inv.invoice_no, 'reason', p_reason, 'total', inv.total));
  RETURN inv;
END $$;

-- ---------------------------------------------------------------------
-- تسجيل دفعة (يدعم الجزئي والزائد — الزائد يبقى رصيداً دائناً)
-- ---------------------------------------------------------------------
CREATE FUNCTION app.record_payment(
  p_actor uuid, p_meter uuid, p_amount numeric, p_method app.payment_method,
  p_reference text DEFAULT NULL, p_note text DEFAULT NULL,
  p_idempotency_key text DEFAULT NULL)
RETURNS app.payments
LANGUAGE plpgsql AS $$
DECLARE
  m  app.meters;
  p  app.payments;
BEGIN
  PERFORM app.assert_permission(p_actor, 'payments.record');
  IF p_amount IS NULL OR p_amount <= 0 OR p_amount <> round(p_amount, 2) THEN
    RAISE EXCEPTION 'مبلغ الدفعة غير صالح' USING ERRCODE = '22023';
  END IF;

  -- إعادة إرسال نفس الطلب (انقطاع شبكة) لا تُنشئ دفعة مكررة
  IF p_idempotency_key IS NOT NULL THEN
    SELECT * INTO p FROM app.payments WHERE idempotency_key = p_idempotency_key;
    IF FOUND THEN
      IF p.meter_id <> p_meter OR p.amount <> p_amount THEN
        RAISE EXCEPTION 'مفتاح منع التكرار مستخدم لدفعة مختلفة' USING ERRCODE = '23505';
      END IF;
      RETURN p;
    END IF;
  END IF;

  m := app.lock_meter(p_meter);
  IF m.status = 'archived' THEN
    RAISE EXCEPTION 'العداد مؤرشف' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO app.payments (meter_id, amount, method, reference, note,
                            idempotency_key, collected_by)
  VALUES (p_meter, p_amount, p_method, p_reference, p_note, p_idempotency_key, p_actor)
  RETURNING * INTO p;

  PERFORM app.allocate_credit(p_meter);
  PERFORM app.write_audit(p_actor, 'payment.record', 'payment', p.id::text,
    jsonb_build_object('receipt_no', p.receipt_no, 'meter', m.meter_number,
                       'amount', p_amount, 'method', p_method));
  RETURN p;
END $$;

CREATE FUNCTION app.reverse_payment(p_actor uuid, p_payment uuid, p_reason text)
RETURNS app.payments
LANGUAGE plpgsql AS $$
DECLARE
  p app.payments;
BEGIN
  PERFORM app.assert_permission(p_actor, 'payments.reverse');
  IF coalesce(trim(p_reason), '') = '' THEN
    RAISE EXCEPTION 'سبب العكس مطلوب' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO p FROM app.payments WHERE id = p_payment;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'الدفعة غير موجودة' USING ERRCODE = 'P0002';
  END IF;
  PERFORM app.lock_meter(p.meter_id);

  UPDATE app.payments
     SET reversed_at = now(), reversed_by = p_actor, reversal_reason = trim(p_reason)
   WHERE id = p_payment
  RETURNING * INTO p;

  PERFORM app.allocate_credit(p.meter_id);
  PERFORM app.write_audit(p_actor, 'payment.reverse', 'payment', p.id::text,
    jsonb_build_object('receipt_no', p.receipt_no, 'amount', p.amount, 'reason', p_reason));
  RETURN p;
END $$;

-- ---------------------------------------------------------------------
-- إيصالات الإيداع من العملاء
-- ---------------------------------------------------------------------
CREATE FUNCTION app.submit_deposit(
  p_actor uuid, p_meter uuid, p_amount numeric, p_channel text,
  p_reference text DEFAULT NULL, p_receipt_path text DEFAULT NULL)
RETURNS app.deposit_submissions
LANGUAGE plpgsql AS $$
DECLARE
  d app.deposit_submissions;
BEGIN
  -- العميل يرفع إيصالاً لعداده فقط
  IF NOT EXISTS (
    SELECT 1 FROM app.meters m
    JOIN app.customers c ON c.id = m.customer_id
    JOIN app.users u ON u.id = c.user_id AND u.is_active
    WHERE m.id = p_meter AND u.id = p_actor
  ) AND NOT app.has_permission(p_actor, 'payments.record') THEN
    RAISE EXCEPTION 'لا يمكنك رفع إيصال لهذا العداد' USING ERRCODE = '42501';
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 OR p_amount <> round(p_amount, 2) THEN
    RAISE EXCEPTION 'المبلغ غير صالح' USING ERRCODE = '22023';
  END IF;
  -- حد لعدد الإيصالات المعلّقة لكل عداد (منع الإغراق)
  IF (SELECT count(*) FROM app.deposit_submissions
      WHERE meter_id = p_meter AND status = 'pending') >= 5 THEN
    RAISE EXCEPTION 'يوجد عدد كبير من الإيصالات قيد المراجعة لهذا العداد' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO app.deposit_submissions (meter_id, submitted_by, amount, channel, reference, receipt_path)
  VALUES (p_meter, p_actor, p_amount, p_channel, p_reference, p_receipt_path)
  RETURNING * INTO d;
  PERFORM app.write_audit(p_actor, 'deposit.submit', 'deposit', d.id::text,
    jsonb_build_object('meter_id', p_meter, 'amount', p_amount, 'channel', p_channel));
  RETURN d;
END $$;

CREATE FUNCTION app.review_deposit(
  p_actor uuid, p_deposit uuid, p_approve boolean, p_note text DEFAULT NULL)
RETURNS app.deposit_submissions
LANGUAGE plpgsql AS $$
DECLARE
  d  app.deposit_submissions;
  p  app.payments;
BEGIN
  PERFORM app.assert_permission(p_actor, 'deposits.review');
  SELECT * INTO d FROM app.deposit_submissions WHERE id = p_deposit FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'الإيصال غير موجود' USING ERRCODE = 'P0002';
  END IF;
  IF d.status <> 'pending' THEN
    RAISE EXCEPTION 'تمت مراجعة هذا الإيصال مسبقاً' USING ERRCODE = 'P0001';
  END IF;

  IF p_approve THEN
    -- يُسجَّل باسم المراجِع؛ مفتاح منع التكرار مربوط بالإيصال
    IF NOT app.has_permission(p_actor, 'payments.record') THEN
      RAISE EXCEPTION 'اعتماد الإيصال يتطلب صلاحية تسجيل الدفعات' USING ERRCODE = '42501';
    END IF;
    p := app.record_payment(p_actor, d.meter_id, d.amount, 'bank_transfer',
                            coalesce(d.reference, d.channel),
                            'إيصال إيداع معتمد', 'deposit:' || d.id::text);
    UPDATE app.deposit_submissions
       SET status = 'approved', reviewed_by = p_actor, reviewed_at = now(),
           review_note = p_note, payment_id = p.id
     WHERE id = p_deposit RETURNING * INTO d;
  ELSE
    IF coalesce(trim(p_note), '') = '' THEN
      RAISE EXCEPTION 'سبب الرفض مطلوب' USING ERRCODE = '22023';
    END IF;
    UPDATE app.deposit_submissions
       SET status = 'rejected', reviewed_by = p_actor, reviewed_at = now(), review_note = p_note
     WHERE id = p_deposit RETURNING * INTO d;
  END IF;

  PERFORM app.write_audit(p_actor, CASE WHEN p_approve THEN 'deposit.approve' ELSE 'deposit.reject' END,
    'deposit', d.id::text, jsonb_build_object('amount', d.amount, 'note', p_note));
  RETURN d;
END $$;

-- ---------------------------------------------------------------------
-- تغيير حالة العداد (تعليق/إغلاق/أرشفة/إعادة تنشيط)
-- ---------------------------------------------------------------------
CREATE FUNCTION app.set_meter_status(
  p_actor uuid, p_meter uuid, p_status app.meter_status, p_reason text)
RETURNS app.meters
LANGUAGE plpgsql AS $$
DECLARE
  m      app.meters;
  v_old  app.meter_status;
BEGIN
  PERFORM app.assert_permission(p_actor, 'meters.archive');
  IF coalesce(trim(p_reason), '') = '' THEN
    RAISE EXCEPTION 'سبب تغيير الحالة مطلوب' USING ERRCODE = '22023';
  END IF;
  m := app.lock_meter(p_meter);
  v_old := m.status;
  UPDATE app.meters
     SET status = p_status, status_reason = trim(p_reason),
         status_changed_by = p_actor, status_changed_at = now()
   WHERE id = p_meter RETURNING * INTO m;
  PERFORM app.write_audit(p_actor, 'meter.status', 'meter', p_meter::text,
    jsonb_build_object('from', v_old, 'to', p_status, 'reason', p_reason));
  RETURN m;
END $$;

COMMIT;
