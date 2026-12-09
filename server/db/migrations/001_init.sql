-- =====================================================================
-- نظام مياه الداودية — مخطط قاعدة البيانات (PostgreSQL 16+)
-- Migration 001: الجداول الأساسية، القيود، وقواعد عدم التلاعب بالسجلات المالية
--
-- مبادئ التصميم:
--   * كل المبالغ NUMERIC(14,2) — لا أرقام عشرية تقريبية (float) للمال.
--   * الفواتير والمدفوعات لا تُحذف ولا تُعدَّل: الإلغاء يتم بـ "إبطال" أو "عكس"
--     مع سبب ومنفّذ، والأثر يبقى محفوظاً.
--   * العمليات المالية تتم فقط عبر دوال (functions) داخل القاعدة، تقفل سجل
--     العداد أثناء التنفيذ لمنع تكرار الدفع أو التعارض بين جهازين.
--   * سجل التدقيق (audit_log) للإضافة فقط.
-- =====================================================================

BEGIN;

CREATE SCHEMA IF NOT EXISTS app;
SET search_path = app, public;

-- ---------------------------------------------------------------------
-- الأنواع
-- ---------------------------------------------------------------------
CREATE TYPE app.user_role AS ENUM ('admin', 'staff', 'customer');

CREATE TYPE app.staff_permission AS ENUM (
  'meters.view',
  'meters.create',
  'meters.edit',
  'meters.archive',
  'readings.record',
  'invoices.issue',
  'invoices.void',
  'payments.record',
  'payments.reverse',
  'deposits.review',
  'maintenance.manage',
  'audit.view'
);

CREATE TYPE app.meter_status   AS ENUM ('active', 'suspended', 'closed', 'archived');
CREATE TYPE app.invoice_status AS ENUM ('issued', 'void');
CREATE TYPE app.payment_method AS ENUM ('cash', 'bank_transfer', 'wallet', 'card', 'other');
CREATE TYPE app.deposit_status AS ENUM ('pending', 'approved', 'rejected');

-- ---------------------------------------------------------------------
-- دالة مساعدة: تحديث updated_at تلقائياً
-- ---------------------------------------------------------------------
CREATE FUNCTION app.touch_updated_at() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END $$;

-- ---------------------------------------------------------------------
-- المستخدمون (مسؤول، موظف، عميل)
-- كلمات المرور تُخزَّن كـ hash فقط (يُولَّد في الخادم بخوارزمية scrypt).
-- ---------------------------------------------------------------------
CREATE TABLE app.users (
  id                    uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  role                  app.user_role NOT NULL,
  username              text NOT NULL,
  display_name          text NOT NULL,
  phone                 text,
  email                 text,
  employee_number       text,
  password_hash         text NOT NULL,
  must_change_password  boolean NOT NULL DEFAULT true,
  is_active             boolean NOT NULL DEFAULT true,
  failed_login_count    integer NOT NULL DEFAULT 0 CHECK (failed_login_count >= 0),
  locked_until          timestamptz,
  password_changed_at   timestamptz,
  last_login_at         timestamptz,
  created_at            timestamptz NOT NULL DEFAULT now(),
  updated_at            timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT users_username_format CHECK (username ~ '^[A-Za-z0-9؀-ۿ@._-]{3,64}$'),
  CONSTRAINT users_password_hash_format CHECK (password_hash LIKE 'scrypt$%'),
  CONSTRAINT users_email_format CHECK (email IS NULL OR email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$')
);
CREATE UNIQUE INDEX users_username_uq ON app.users (lower(username));
CREATE UNIQUE INDEX users_email_uq    ON app.users (lower(email)) WHERE email IS NOT NULL;
CREATE TRIGGER users_touch BEFORE UPDATE ON app.users
  FOR EACH ROW EXECUTE FUNCTION app.touch_updated_at();

CREATE TABLE app.staff_permissions (
  user_id     uuid NOT NULL REFERENCES app.users(id) ON DELETE CASCADE,
  permission  app.staff_permission NOT NULL,
  granted_by  uuid REFERENCES app.users(id),
  granted_at  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, permission)
);

-- رموز التحديث (refresh tokens) — يُخزَّن الـ hash فقط، مع تدوير وكشف إعادة الاستخدام
CREATE TABLE app.refresh_tokens (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id       uuid NOT NULL REFERENCES app.users(id) ON DELETE CASCADE,
  family_id     uuid NOT NULL,
  token_hash    text NOT NULL UNIQUE,
  device_label  text,
  ip            inet,
  issued_at     timestamptz NOT NULL DEFAULT now(),
  expires_at    timestamptz NOT NULL,
  revoked_at    timestamptz,
  replaced_by   uuid REFERENCES app.refresh_tokens(id)
);
CREATE INDEX refresh_tokens_user_idx   ON app.refresh_tokens (user_id) WHERE revoked_at IS NULL;
CREATE INDEX refresh_tokens_family_idx ON app.refresh_tokens (family_id);

-- رموز إعادة تعيين كلمة المرور (تُرسل بالبريد/الرسائل — يُخزَّن الـ hash فقط)
CREATE TABLE app.password_reset_tokens (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     uuid NOT NULL REFERENCES app.users(id) ON DELETE CASCADE,
  token_hash  text NOT NULL UNIQUE,
  created_at  timestamptz NOT NULL DEFAULT now(),
  expires_at  timestamptz NOT NULL,
  used_at     timestamptz,
  attempts    integer NOT NULL DEFAULT 0
);

-- ---------------------------------------------------------------------
-- الإعدادات العامة (سعر الوحدة الافتراضي، حسابات الدفع، الدعم ...)
-- ---------------------------------------------------------------------
CREATE TABLE app.settings (
  key         text PRIMARY KEY,
  value       jsonb NOT NULL,
  updated_by  uuid REFERENCES app.users(id),
  updated_at  timestamptz NOT NULL DEFAULT now()
);
INSERT INTO app.settings (key, value) VALUES
  ('default_unit_price', '3.5'),
  ('currency',           '"SAR"'),
  ('payment_accounts',   '{"kuraimi": "", "jaib_wallet": "", "custom": ""}'),
  ('support',            '{"phone": "", "whatsapp": ""}');

-- ---------------------------------------------------------------------
-- العملاء والعدادات
-- ---------------------------------------------------------------------
CREATE TABLE app.customers (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  full_name   text NOT NULL CHECK (length(trim(full_name)) > 0),
  phone       text,
  email       text,
  user_id     uuid UNIQUE REFERENCES app.users(id),
  notes       text,
  created_at  timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX customers_name_idx ON app.customers (lower(full_name));
CREATE TRIGGER customers_touch BEFORE UPDATE ON app.customers
  FOR EACH ROW EXECUTE FUNCTION app.touch_updated_at();

CREATE TABLE app.meters (
  id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  meter_number      text NOT NULL,                -- رقم حساب/هوية العداد (لا يتغير)
  account_number    text,
  customer_id       uuid NOT NULL REFERENCES app.customers(id),
  device_serial     text,                         -- الرقم التسلسلي للجهاز المركّب حالياً
  zone_name         text,
  square_name       text,
  collector_id      uuid REFERENCES app.users(id),
  unit_price        numeric(10,3) CHECK (unit_price IS NULL OR unit_price >= 0), -- NULL = السعر الافتراضي
  subscription_fee  numeric(14,2) NOT NULL DEFAULT 0 CHECK (subscription_fee >= 0),
  other_fees        numeric(14,2) NOT NULL DEFAULT 0 CHECK (other_fees >= 0),
  initial_reading   numeric(14,3) NOT NULL DEFAULT 0 CHECK (initial_reading >= 0),
  opening_arrears   numeric(14,2) NOT NULL DEFAULT 0 CHECK (opening_arrears >= 0), -- متأخرات مُرحّلة من النظام القديم
  status            app.meter_status NOT NULL DEFAULT 'active',
  disconnection_warning boolean NOT NULL DEFAULT false,
  status_reason     text,
  status_changed_by uuid REFERENCES app.users(id),
  status_changed_at timestamptz,
  created_by        uuid REFERENCES app.users(id),
  created_at        timestamptz NOT NULL DEFAULT now(),
  updated_at        timestamptz NOT NULL DEFAULT now(),
  row_version       integer NOT NULL DEFAULT 1
);
CREATE UNIQUE INDEX meters_number_uq  ON app.meters (meter_number);
CREATE UNIQUE INDEX meters_account_uq ON app.meters (account_number) WHERE account_number IS NOT NULL;
CREATE INDEX meters_customer_idx  ON app.meters (customer_id);
CREATE INDEX meters_collector_idx ON app.meters (collector_id);
CREATE INDEX meters_zone_idx      ON app.meters (zone_name, square_name);

CREATE FUNCTION app.meters_bump_version() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  NEW.updated_at  := now();
  NEW.row_version := OLD.row_version + 1;
  RETURN NEW;
END $$;
CREATE TRIGGER meters_version BEFORE UPDATE ON app.meters
  FOR EACH ROW EXECUTE FUNCTION app.meters_bump_version();

-- سجل استبدال الجهاز الفيزيائي (تلف/تغيير) — لا يمس تاريخ الفواتير
CREATE TABLE app.meter_device_changes (
  id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  meter_id          uuid NOT NULL REFERENCES app.meters(id),
  old_serial        text,
  new_serial        text NOT NULL,
  start_reading     numeric(14,3) NOT NULL CHECK (start_reading >= 0),
  effective_period  date NOT NULL CHECK (extract(day FROM effective_period) = 1),
  changed_by        uuid NOT NULL REFERENCES app.users(id),
  changed_at        timestamptz NOT NULL DEFAULT now(),
  UNIQUE (meter_id, effective_period)
);

-- ---------------------------------------------------------------------
-- القراءات الشهرية
-- period = أول يوم من الشهر (مثال 2026-12-01)
-- ---------------------------------------------------------------------
CREATE TABLE app.readings (
  id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  meter_id          uuid NOT NULL REFERENCES app.meters(id),
  period            date NOT NULL CHECK (extract(day FROM period) = 1),
  previous_reading  numeric(14,3) NOT NULL CHECK (previous_reading >= 0),
  current_reading   numeric(14,3) NOT NULL CHECK (current_reading >= 0),
  consumption       numeric(14,3) GENERATED ALWAYS AS (current_reading - previous_reading) STORED,
  photo_path        text,
  note              text,
  read_by           uuid NOT NULL REFERENCES app.users(id),
  read_at           timestamptz NOT NULL DEFAULT now(),
  updated_at        timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT readings_not_backwards CHECK (current_reading >= previous_reading),
  UNIQUE (meter_id, period)
);
CREATE INDEX readings_period_idx ON app.readings (period);
CREATE TRIGGER readings_touch BEFORE UPDATE ON app.readings
  FOR EACH ROW EXECUTE FUNCTION app.touch_updated_at();

-- ---------------------------------------------------------------------
-- الفواتير — لا تُحذف. الإبطال فقط مع سبب.
-- ---------------------------------------------------------------------
CREATE SEQUENCE app.invoice_no_seq START 100001;

CREATE TABLE app.invoices (
  id                  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  invoice_no          bigint NOT NULL UNIQUE DEFAULT nextval('app.invoice_no_seq'),
  meter_id            uuid NOT NULL REFERENCES app.meters(id),
  period              date NOT NULL CHECK (extract(day FROM period) = 1),
  reading_id          uuid REFERENCES app.readings(id),
  consumption         numeric(14,3) NOT NULL DEFAULT 0 CHECK (consumption >= 0),
  unit_price          numeric(10,3) NOT NULL CHECK (unit_price >= 0),
  consumption_amount  numeric(14,2) NOT NULL CHECK (consumption_amount >= 0),
  subscription_fee    numeric(14,2) NOT NULL DEFAULT 0 CHECK (subscription_fee >= 0),
  other_fees          numeric(14,2) NOT NULL DEFAULT 0 CHECK (other_fees >= 0),
  total               numeric(14,2) GENERATED ALWAYS AS
                        (consumption_amount + subscription_fee + other_fees) STORED,
  is_manual_amount    boolean NOT NULL DEFAULT false,
  note                text,
  status              app.invoice_status NOT NULL DEFAULT 'issued',
  issued_by           uuid NOT NULL REFERENCES app.users(id),
  issued_at           timestamptz NOT NULL DEFAULT now(),
  void_reason         text,
  voided_by           uuid REFERENCES app.users(id),
  voided_at           timestamptz,
  CONSTRAINT invoices_void_complete CHECK (
    (status = 'issued' AND voided_at IS NULL AND voided_by IS NULL)
    OR (status = 'void' AND voided_at IS NOT NULL AND voided_by IS NOT NULL
        AND length(trim(coalesce(void_reason, ''))) > 0)
  )
);
-- فاتورة واحدة سارية لكل عداد في كل شهر
CREATE UNIQUE INDEX invoices_one_active_per_period
  ON app.invoices (meter_id, period) WHERE status = 'issued';
CREATE INDEX invoices_meter_idx  ON app.invoices (meter_id, period);
CREATE INDEX invoices_period_idx ON app.invoices (period);

-- ---------------------------------------------------------------------
-- المدفوعات — لا تُحذف. الإلغاء "عكس" مع سبب.
-- ---------------------------------------------------------------------
CREATE SEQUENCE app.receipt_no_seq START 500001;

CREATE TABLE app.payments (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  receipt_no       bigint NOT NULL UNIQUE DEFAULT nextval('app.receipt_no_seq'),
  meter_id         uuid NOT NULL REFERENCES app.meters(id),
  amount           numeric(14,2) NOT NULL CHECK (amount > 0),
  method           app.payment_method NOT NULL,
  reference        text,
  note             text,
  idempotency_key  text UNIQUE,   -- يمنع تسجيل نفس الدفعة مرتين عند إعادة الإرسال
  collected_by     uuid NOT NULL REFERENCES app.users(id),
  received_at      timestamptz NOT NULL DEFAULT now(),
  reversed_by      uuid REFERENCES app.users(id),
  reversed_at      timestamptz,
  reversal_reason  text,
  CONSTRAINT payments_reversal_complete CHECK (
    (reversed_at IS NULL AND reversed_by IS NULL AND reversal_reason IS NULL)
    OR (reversed_at IS NOT NULL AND reversed_by IS NOT NULL
        AND length(trim(coalesce(reversal_reason, ''))) > 0)
  )
);
CREATE INDEX payments_meter_idx ON app.payments (meter_id, received_at);
CREATE INDEX payments_date_idx  ON app.payments (received_at);

-- توزيع الدفعة على الفواتير (الأقدم أولاً)
CREATE TABLE app.payment_allocations (
  id          bigserial PRIMARY KEY,
  payment_id  uuid NOT NULL REFERENCES app.payments(id),
  invoice_id  uuid NOT NULL REFERENCES app.invoices(id),
  amount      numeric(14,2) NOT NULL CHECK (amount > 0),
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX payment_allocations_invoice_idx ON app.payment_allocations (invoice_id);
CREATE INDEX payment_allocations_payment_idx ON app.payment_allocations (payment_id);

-- تخصيص على "المتأخرات المرحّلة" (opening_arrears) — invoice_id فارغ
CREATE TABLE app.arrears_allocations (
  id          bigserial PRIMARY KEY,
  payment_id  uuid NOT NULL REFERENCES app.payments(id),
  meter_id    uuid NOT NULL REFERENCES app.meters(id),
  amount      numeric(14,2) NOT NULL CHECK (amount > 0),
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX arrears_allocations_meter_idx ON app.arrears_allocations (meter_id);

-- ---------------------------------------------------------------------
-- إيصالات الإيداع المرفوعة من العملاء (تحويل بنكي/محفظة) — تحتاج مراجعة
-- ---------------------------------------------------------------------
CREATE TABLE app.deposit_submissions (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  meter_id      uuid NOT NULL REFERENCES app.meters(id),
  submitted_by  uuid NOT NULL REFERENCES app.users(id),
  amount        numeric(14,2) NOT NULL CHECK (amount > 0),
  channel       text NOT NULL,
  reference     text,
  receipt_path  text,
  status        app.deposit_status NOT NULL DEFAULT 'pending',
  reviewed_by   uuid REFERENCES app.users(id),
  reviewed_at   timestamptz,
  review_note   text,
  payment_id    uuid UNIQUE REFERENCES app.payments(id),
  created_at    timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT deposit_review_complete CHECK (
    (status = 'pending' AND reviewed_at IS NULL)
    OR (status = 'approved' AND reviewed_at IS NOT NULL AND payment_id IS NOT NULL)
    OR (status = 'rejected' AND reviewed_at IS NOT NULL AND payment_id IS NULL)
  )
);
CREATE INDEX deposit_submissions_status_idx ON app.deposit_submissions (status, created_at);

-- ---------------------------------------------------------------------
-- مصروفات الصيانة والمرفقات
-- ---------------------------------------------------------------------
CREATE TABLE app.maintenance_expenses (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  item_name     text NOT NULL CHECK (length(trim(item_name)) > 0),
  amount        numeric(14,2) NOT NULL CHECK (amount >= 0),
  period        date NOT NULL CHECK (extract(day FROM period) = 1),
  performed_by  text,
  notes         text,
  created_by    uuid NOT NULL REFERENCES app.users(id),
  created_at    timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE app.attachments (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_type   text NOT NULL CHECK (owner_type IN ('reading', 'deposit', 'maintenance', 'meter')),
  owner_id     uuid NOT NULL,
  kind         text NOT NULL,
  storage_path text NOT NULL,
  mime_type    text NOT NULL CHECK (mime_type IN ('image/jpeg', 'image/png', 'image/webp', 'application/pdf')),
  size_bytes   integer NOT NULL CHECK (size_bytes > 0 AND size_bytes <= 10485760),
  sha256       text NOT NULL,
  uploaded_by  uuid NOT NULL REFERENCES app.users(id),
  uploaded_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX attachments_owner_idx ON app.attachments (owner_type, owner_id);

-- ---------------------------------------------------------------------
-- سجل التدقيق — إضافة فقط
-- ---------------------------------------------------------------------
CREATE TABLE app.audit_log (
  id           bigserial PRIMARY KEY,
  at           timestamptz NOT NULL DEFAULT now(),
  actor_id     uuid REFERENCES app.users(id),
  action       text NOT NULL,
  entity_type  text,
  entity_id    text,
  details      jsonb NOT NULL DEFAULT '{}'::jsonb,
  ip           inet
);
CREATE INDEX audit_log_at_idx     ON app.audit_log (at DESC);
CREATE INDEX audit_log_entity_idx ON app.audit_log (entity_type, entity_id);
CREATE INDEX audit_log_actor_idx  ON app.audit_log (actor_id, at DESC);

-- =====================================================================
-- حماية السجلات المالية من التعديل/الحذف
-- =====================================================================
CREATE FUNCTION app.forbid_change() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'السجل % غير قابل للتعديل أو الحذف', TG_TABLE_NAME
    USING ERRCODE = 'P0001';
END $$;

CREATE TRIGGER audit_log_immutable BEFORE UPDATE OR DELETE ON app.audit_log
  FOR EACH ROW EXECUTE FUNCTION app.forbid_change();
CREATE TRIGGER payment_allocations_immutable BEFORE UPDATE OR DELETE ON app.payment_allocations
  FOR EACH ROW EXECUTE FUNCTION app.forbid_change();
CREATE TRIGGER arrears_allocations_immutable BEFORE UPDATE OR DELETE ON app.arrears_allocations
  FOR EACH ROW EXECUTE FUNCTION app.forbid_change();
CREATE TRIGGER meter_device_changes_immutable BEFORE UPDATE OR DELETE ON app.meter_device_changes
  FOR EACH ROW EXECUTE FUNCTION app.forbid_change();

-- الفواتير: يُسمح فقط بالانتقال issued -> void مرة واحدة، دون تغيير المبالغ
CREATE FUNCTION app.invoices_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'لا يمكن حذف فاتورة — استخدم الإبطال' USING ERRCODE = 'P0001';
  END IF;
  IF OLD.status = 'void' THEN
    RAISE EXCEPTION 'الفاتورة مُبطلة ولا يمكن تعديلها' USING ERRCODE = 'P0001';
  END IF;
  IF NEW.status <> 'void'
     OR NEW.meter_id IS DISTINCT FROM OLD.meter_id
     OR NEW.period IS DISTINCT FROM OLD.period
     OR NEW.reading_id IS DISTINCT FROM OLD.reading_id
     OR NEW.consumption IS DISTINCT FROM OLD.consumption
     OR NEW.unit_price IS DISTINCT FROM OLD.unit_price
     OR NEW.consumption_amount IS DISTINCT FROM OLD.consumption_amount
     OR NEW.subscription_fee IS DISTINCT FROM OLD.subscription_fee
     OR NEW.other_fees IS DISTINCT FROM OLD.other_fees
     OR NEW.invoice_no IS DISTINCT FROM OLD.invoice_no
     OR NEW.issued_by IS DISTINCT FROM OLD.issued_by
     OR NEW.issued_at IS DISTINCT FROM OLD.issued_at THEN
    RAISE EXCEPTION 'تعديل بيانات الفاتورة غير مسموح — أبطلها وأصدر فاتورة جديدة'
      USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER invoices_guard BEFORE UPDATE OR DELETE ON app.invoices
  FOR EACH ROW EXECUTE FUNCTION app.invoices_guard();

-- المدفوعات: يُسمح فقط بتعبئة حقول العكس مرة واحدة
CREATE FUNCTION app.payments_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'لا يمكن حذف دفعة — استخدم العكس' USING ERRCODE = 'P0001';
  END IF;
  IF OLD.reversed_at IS NOT NULL THEN
    RAISE EXCEPTION 'تم عكس هذه الدفعة مسبقاً' USING ERRCODE = 'P0001';
  END IF;
  IF NEW.reversed_at IS NULL
     OR NEW.meter_id IS DISTINCT FROM OLD.meter_id
     OR NEW.amount IS DISTINCT FROM OLD.amount
     OR NEW.method IS DISTINCT FROM OLD.method
     OR NEW.reference IS DISTINCT FROM OLD.reference
     OR NEW.receipt_no IS DISTINCT FROM OLD.receipt_no
     OR NEW.idempotency_key IS DISTINCT FROM OLD.idempotency_key
     OR NEW.collected_by IS DISTINCT FROM OLD.collected_by
     OR NEW.received_at IS DISTINCT FROM OLD.received_at THEN
    RAISE EXCEPTION 'تعديل بيانات الدفعة غير مسموح — اعكسها وسجّل دفعة جديدة'
      USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER payments_guard BEFORE UPDATE OR DELETE ON app.payments
  FOR EACH ROW EXECUTE FUNCTION app.payments_guard();

-- القراءات: لا تُحذف، ولا تُعدَّل إذا صدرت عليها فاتورة سارية
CREATE FUNCTION app.readings_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'لا يمكن حذف قراءة' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM app.invoices i
             WHERE i.reading_id = OLD.id AND i.status = 'issued') THEN
    RAISE EXCEPTION 'لا يمكن تعديل قراءة صدرت عليها فاتورة — أبطل الفاتورة أولاً'
      USING ERRCODE = 'P0001';
  END IF;
  IF NEW.meter_id IS DISTINCT FROM OLD.meter_id OR NEW.period IS DISTINCT FROM OLD.period THEN
    RAISE EXCEPTION 'لا يمكن نقل القراءة لعداد أو شهر آخر' USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER readings_guard BEFORE UPDATE OR DELETE ON app.readings
  FOR EACH ROW EXECUTE FUNCTION app.readings_guard();

-- العدادات والعملاء والمستخدمون: لا حذف فعلي (أرشفة/تعطيل بدلاً منه)
CREATE TRIGGER meters_no_delete BEFORE DELETE ON app.meters
  FOR EACH ROW EXECUTE FUNCTION app.forbid_change();
CREATE TRIGGER customers_no_delete BEFORE DELETE ON app.customers
  FOR EACH ROW EXECUTE FUNCTION app.forbid_change();
CREATE TRIGGER users_no_delete BEFORE DELETE ON app.users
  FOR EACH ROW EXECUTE FUNCTION app.forbid_change();

COMMIT;
