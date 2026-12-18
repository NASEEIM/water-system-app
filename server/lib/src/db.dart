// قاعدة البيانات: الاتصال، والجداول، والسجل غير القابل للتعديل.

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:postgres/postgres.dart';

class DbConfig {
  final String host;
  final int port;
  final String database;
  final String username;
  final String password;
  // اتصال مشفّر بقاعدة البيانات (مطلوب في الخدمات السحابية مثل Neon)
  final bool ssl;

  const DbConfig({
    required this.host,
    required this.port,
    required this.database,
    required this.username,
    required this.password,
    this.ssl = false,
  });

  /// من رابط اتصال كامل، مثل الذي تعطيه Neon:
  /// postgresql://user:pass@host/dbname?sslmode=require
  factory DbConfig.fromUrl(String url) {
    final u = Uri.parse(url.trim());
    if (u.scheme != 'postgres' && u.scheme != 'postgresql') {
      throw FormatException('DATABASE_URL غير صالح: $url');
    }
    final info = u.userInfo.split(':');
    final mode = u.queryParameters['sslmode'] ?? 'disable';
    return DbConfig(
      host: u.host,
      port: u.hasPort ? u.port : 5432,
      database: u.pathSegments.isEmpty ? 'postgres' : u.pathSegments.first,
      username: Uri.decodeComponent(info.first),
      password: info.length > 1 ? Uri.decodeComponent(info.sublist(1).join(':')) : '',
      ssl: mode != 'disable',
    );
  }

  factory DbConfig.fromEnv([Map<String, String>? env]) {
    final e = env ?? Platform.environment;
    final url = e['DATABASE_URL'] ?? '';
    if (url.trim().isNotEmpty) return DbConfig.fromUrl(url);
    return DbConfig(
      host: e['DB_HOST'] ?? 'localhost',
      port: int.tryParse(e['DB_PORT'] ?? '') ?? 5432,
      database: e['DB_NAME'] ?? 'dawadiya',
      username: e['DB_USER'] ?? 'dawadiya',
      password: e['DB_PASSWORD'] ?? '',
      ssl: (e['DB_SSL'] ?? '') == 'require',
    );
  }

  Endpoint get endpoint => Endpoint(
        host: host,
        port: port,
        database: database,
        username: username,
        password: password,
      );
}

Pool<void> openPool(DbConfig cfg, {int maxConnections = 8}) {
  return Pool.withEndpoints(
    [cfg.endpoint],
    settings: PoolSettings(
      maxConnectionCount: maxConnections,
      sslMode: cfg.ssl ? SslMode.require : SslMode.disable,
    ),
  );
}

/// الجداول. كل خطوة تُنفَّذ مرة واحدة (IF NOT EXISTS) فيمكن تشغيلها عند كل تشغيل.
const List<String> kMigrations = [
  '''
  CREATE TABLE IF NOT EXISTS store_settings (
    id INT PRIMARY KEY CHECK (id = 1),
    doc JSONB NOT NULL,
    version BIGINT NOT NULL DEFAULT 1,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
  )
  ''',
  'CREATE SEQUENCE IF NOT EXISTS meter_rev_seq',
  '''
  CREATE TABLE IF NOT EXISTS meters (
    id TEXT PRIMARY KEY,
    meter_number TEXT NOT NULL UNIQUE,
    doc JSONB NOT NULL,
    version BIGINT NOT NULL DEFAULT 1,
    rev BIGINT NOT NULL DEFAULT nextval('meter_rev_seq'),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
  )
  ''',
  'CREATE INDEX IF NOT EXISTS meters_rev_idx ON meters (rev)',
  // كل نسخة من كل عداد تُحفظ (للمراجعة والاسترجاع) ولا تُعدّل
  '''
  CREATE TABLE IF NOT EXISTS meter_history (
    id BIGSERIAL PRIMARY KEY,
    meter_id TEXT NOT NULL,
    version BIGINT NOT NULL,
    doc JSONB NOT NULL,
    event_id BIGINT,
    at TIMESTAMPTZ NOT NULL DEFAULT now()
  )
  ''',
  // سجل العمليات: متسلسل بالبصمة (hash chain) ولا يقبل تعديل أو حذف
  '''
  CREATE TABLE IF NOT EXISTS events (
    id BIGSERIAL PRIMARY KEY,
    at TIMESTAMPTZ NOT NULL DEFAULT now(),
    at_text TEXT NOT NULL,
    actor TEXT NOT NULL,
    role TEXT NOT NULL,
    type TEXT NOT NULL,
    meter_id TEXT,
    payload JSONB NOT NULL,
    payload_text TEXT NOT NULL,
    prev_hash TEXT NOT NULL,
    hash TEXT NOT NULL UNIQUE
  )
  ''',
  // منع العمليات المكررة (إعادة الإرسال عند ضعف الشبكة لا تكرر الدفع)
  '''
  CREATE TABLE IF NOT EXISTS processed_ops (
    op_id TEXT PRIMARY KEY,
    actor TEXT NOT NULL,
    result JSONB NOT NULL,
    at TIMESTAMPTZ NOT NULL DEFAULT now()
  )
  ''',
  // طلبات شحن المحفظة (مع صورة الإيصال)
  '''
  CREATE TABLE IF NOT EXISTS deposits (
    id TEXT PRIMARY KEY,
    meter_id TEXT NOT NULL,
    doc JSONB NOT NULL,
    image BYTEA,
    status TEXT NOT NULL DEFAULT 'pending',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    rev BIGINT NOT NULL DEFAULT nextval('meter_rev_seq')
  )
  ''',
  // صور الصيانة (قطع الغيار والفواتير) — يرجع لها المسؤول والمالك من أي جوال
  '''
  CREATE TABLE IF NOT EXISTS expense_images (
    id TEXT PRIMARY KEY,
    expense_id TEXT NOT NULL,
    image BYTEA NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
  )
  ''',
  'CREATE INDEX IF NOT EXISTS expense_images_expense ON expense_images (expense_id)',
  // عدادات انحذفت نهائياً: الجوالات تعرف تشيلها عند المزامنة
  '''
  CREATE TABLE IF NOT EXISTS deleted_meters (
    id TEXT PRIMARY KEY,
    rev BIGINT NOT NULL DEFAULT nextval('meter_rev_seq'),
    deleted_at TIMESTAMPTZ NOT NULL DEFAULT now()
  )
  ''',
  // بلاغات العملاء (انقطاع، تسريب، عطل عداد، اعتراض فاتورة، نسيت كلمة المرور)
  '''
  CREATE TABLE IF NOT EXISTS reports (
    id TEXT PRIMARY KEY,
    meter_id TEXT NOT NULL,
    doc JSONB NOT NULL,
    status TEXT NOT NULL DEFAULT 'new',
    image BYTEA,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
  )
  ''',
  // طلبات موافقة المالك (المسؤول يطلب، المالك يوافق من جواله)
  '''
  CREATE TABLE IF NOT EXISTS approval_requests (
    id TEXT PRIMARY KEY,
    doc JSONB NOT NULL,
    status TEXT NOT NULL DEFAULT 'pending',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
  )
  ''',
  // تنبيهات العملاء (عطل، صيانة، إعلان)
  '''
  CREATE TABLE IF NOT EXISTS announcements (
    id TEXT PRIMARY KEY,
    doc JSONB NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
  )
  ''',
  // نسخ التطبيق للتحديث من داخل التطبيق
  '''
  CREATE TABLE IF NOT EXISTS app_releases (
    version_code INTEGER PRIMARY KEY,
    version_name TEXT NOT NULL,
    apk BYTEA NOT NULL,
    sha256 TEXT NOT NULL,
    size INTEGER NOT NULL,
    status TEXT NOT NULL DEFAULT 'ready',
    forced BOOLEAN NOT NULL DEFAULT false,
    notes TEXT NOT NULL DEFAULT '',
    uploaded_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    published_at TIMESTAMPTZ
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS sessions (
    id TEXT PRIMARY KEY,
    username TEXT NOT NULL,
    role TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    expires_at TIMESTAMPTZ NOT NULL,
    revoked BOOLEAN NOT NULL DEFAULT false
  )
  ''',
  '''
  CREATE OR REPLACE FUNCTION dawadiya_append_only() RETURNS trigger AS \$\$
  BEGIN
    RAISE EXCEPTION 'هذا السجل للإضافة فقط ولا يمكن تعديله أو حذفه';
  END;
  \$\$ LANGUAGE plpgsql
  ''',
  'DROP TRIGGER IF EXISTS events_append_only ON events',
  '''
  CREATE TRIGGER events_append_only BEFORE UPDATE OR DELETE ON events
  FOR EACH ROW EXECUTE FUNCTION dawadiya_append_only()
  ''',
  'DROP TRIGGER IF EXISTS history_append_only ON meter_history',
  '''
  CREATE TRIGGER history_append_only BEFORE UPDATE OR DELETE ON meter_history
  FOR EACH ROW EXECUTE FUNCTION dawadiya_append_only()
  ''',
  // الجلسات: الجهاز وآخر نشاط (صفحة «الجلسات» تقرأ منها)
  "ALTER TABLE sessions ADD COLUMN IF NOT EXISTS device_id TEXT NOT NULL DEFAULT ''",
  "ALTER TABLE sessions ADD COLUMN IF NOT EXISTS device_label TEXT NOT NULL DEFAULT ''",
  "ALTER TABLE sessions ADD COLUMN IF NOT EXISTS display_name TEXT NOT NULL DEFAULT ''",
  "ALTER TABLE sessions ADD COLUMN IF NOT EXISTS ip TEXT NOT NULL DEFAULT ''",
  'ALTER TABLE sessions ADD COLUMN IF NOT EXISTS last_seen TIMESTAMPTZ NOT NULL DEFAULT now()',
  // عميل على كلمة مؤقتة (مثل 1111): ما يشوف بياناته لين يغيّرها
  'ALTER TABLE sessions ADD COLUMN IF NOT EXISTS must_change BOOLEAN NOT NULL DEFAULT false',
  "ALTER TABLE sessions ADD COLUMN IF NOT EXISTS app_version TEXT NOT NULL DEFAULT ''",
  "ALTER TABLE sessions ADD COLUMN IF NOT EXISTS country TEXT NOT NULL DEFAULT ''",
  "ALTER TABLE sessions ADD COLUMN IF NOT EXISTS city TEXT NOT NULL DEFAULT ''",
  'CREATE TABLE IF NOT EXISTS ops_state (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
  '''
  CREATE TABLE IF NOT EXISTS mail_queue (
    id BIGSERIAL PRIMARY KEY,
    to_addr TEXT NOT NULL,
    subject TEXT NOT NULL,
    body TEXT NOT NULL,
    meter_id TEXT NOT NULL DEFAULT '',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    sent_at TIMESTAMPTZ
  )
  ''',
  // محاولات الدخول الفاشلة (للقفل على الجهاز والشبكة، وللعرض للمالك)
  '''
  CREATE TABLE IF NOT EXISTS login_failures (
    id BIGSERIAL PRIMARY KEY,
    at TIMESTAMPTZ NOT NULL DEFAULT now(),
    kind TEXT NOT NULL,
    account TEXT NOT NULL,
    known BOOLEAN NOT NULL DEFAULT false,
    device_id TEXT NOT NULL DEFAULT '',
    device_label TEXT NOT NULL DEFAULT '',
    ip TEXT NOT NULL DEFAULT ''
  )
  ''',
  'CREATE INDEX IF NOT EXISTS login_failures_at ON login_failures (at)',
  // نسخة الويندوز (ملف التثبيت): ترتفع من GitHub وتنزل من صفحة التحميل. آخر 3 نسخ بس.
  '''
  CREATE TABLE IF NOT EXISTS desktop_releases (
    version_code INTEGER PRIMARY KEY,
    version_name TEXT NOT NULL,
    file BYTEA NOT NULL,
    sha256 TEXT NOT NULL,
    size INTEGER NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
  )
  ''',
  // نسخ الويندوز: المالك ينشرها بنفسه (مثل الأندرويد)، ومعها ختم رقمي من GitHub.
  // النسخ اللي قبل هالتعديل تبقى منشورة عشان ما ينقطع التحميل.
  "ALTER TABLE desktop_releases ADD COLUMN IF NOT EXISTS status TEXT NOT NULL DEFAULT 'published'",
  "ALTER TABLE desktop_releases ADD COLUMN IF NOT EXISTS sig TEXT NOT NULL DEFAULT ''",
  // نسخة لكل نوع معالج (أصغر بكثير من النسخة الشاملة)
  'ALTER TABLE app_releases ALTER COLUMN apk DROP NOT NULL',
  '''
  CREATE TABLE IF NOT EXISTS app_release_files (
    version_code INTEGER NOT NULL REFERENCES app_releases(version_code) ON DELETE CASCADE,
    abi TEXT NOT NULL,
    apk BYTEA NOT NULL,
    sha256 TEXT NOT NULL,
    size INTEGER NOT NULL,
    PRIMARY KEY (version_code, abi)
  )
  ''',
  // محادثات المساعد: لكل حساب، تنمسح بعد 12 ساعة من آخر رسالة، وما تدخل النسخ الاحتياطية
  '''
  CREATE TABLE IF NOT EXISTS assistant_chats (
    id BIGSERIAL PRIMARY KEY,
    role TEXT NOT NULL,
    username TEXT NOT NULL,
    at TIMESTAMPTZ NOT NULL DEFAULT now(),
    mine BOOLEAN NOT NULL,
    text TEXT NOT NULL,
    device_id TEXT NOT NULL DEFAULT '',
    device_label TEXT NOT NULL DEFAULT ''
  )
  ''',
  'CREATE INDEX IF NOT EXISTS assistant_chats_acc ON assistant_chats (role, username, at)',
  // جوالات موثّقة: دخلت مرة برمز التحقق، فما ينطلب الرمز منها كل مرة
  '''
  CREATE TABLE IF NOT EXISTS trusted_devices (
    token_hash TEXT PRIMARY KEY,
    role TEXT NOT NULL,
    username TEXT NOT NULL,
    device_id TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    last_used TIMESTAMPTZ NOT NULL DEFAULT now()
  )
  ''',
  'CREATE INDEX IF NOT EXISTS trusted_devices_acc ON trusted_devices (role, lower(username))',
  // المبالغ اللي استلمها المحصّل من العملاء ولسا ما سلّمها للإدارة (العُهدة)
  '''
  CREATE TABLE IF NOT EXISTS cash_custody (
    id TEXT PRIMARY KEY,
    collector TEXT NOT NULL,
    collector_name TEXT NOT NULL DEFAULT '',
    collector_role TEXT NOT NULL,
    meter_id TEXT NOT NULL,
    meter_number TEXT NOT NULL DEFAULT '',
    client_name TEXT NOT NULL DEFAULT '',
    halalas BIGINT NOT NULL,
    at TIMESTAMPTZ NOT NULL DEFAULT now(),
    status TEXT NOT NULL DEFAULT 'held',
    handed_at TIMESTAMPTZ,
    handed_by TEXT NOT NULL DEFAULT '',
    note TEXT NOT NULL DEFAULT '',
    event_id BIGINT
  )
  ''',
  'CREATE INDEX IF NOT EXISTS cash_custody_held ON cash_custody (status, collector_role, collector)',
  // الزايد عن دين العميل اللي راح لمحفظته (المبلغ كامل عند المحصّل)
  'ALTER TABLE cash_custody ADD COLUMN IF NOT EXISTS wallet_halalas BIGINT NOT NULL DEFAULT 0',
  // أجهزة العملاء لإشعارات الجوال (Firebase)
  '''CREATE TABLE IF NOT EXISTS push_tokens (
    token TEXT PRIMARY KEY,
    role TEXT NOT NULL,
    username TEXT NOT NULL,
    meter_id TEXT NOT NULL DEFAULT '',
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
  )''',
  'CREATE INDEX IF NOT EXISTS push_tokens_meter ON push_tokens (meter_id)',
  // أكواد البريد (تأكيد البريد واستعادة كلمة المرور): نحفظ بصمة الكود بس
  '''CREATE TABLE IF NOT EXISTS email_codes (
    id BIGSERIAL PRIMARY KEY,
    meter_id TEXT NOT NULL,
    purpose TEXT NOT NULL,
    email TEXT NOT NULL,
    code_hash TEXT NOT NULL,
    attempts INT NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    expires_at TIMESTAMPTZ NOT NULL
  )''',
  'CREATE INDEX IF NOT EXISTS email_codes_meter ON email_codes (meter_id, purpose)',
];

Future<void> migrate(Session db) async {
  for (final sql in kMigrations) {
    await db.execute(sql);
  }
}

/// JSON بترتيب ثابت للمفاتيح، حتى تكون البصمة نفسها دائماً.
String canonicalJson(Object? v) {
  if (v is Map) {
    final keys = v.keys.map((k) => k.toString()).toList()..sort();
    return '{${keys.map((k) => '${jsonEncode(k)}:${canonicalJson(v[k])}').join(',')}}';
  }
  if (v is List) return '[${v.map(canonicalJson).join(',')}]';
  return jsonEncode(v);
}

String eventHash({
  required String prevHash,
  required String at,
  required String actor,
  required String role,
  required String type,
  required String? meterId,
  required String payloadText,
}) {
  final body = canonicalJson({
    'prev': prevHash,
    'at': at,
    'actor': actor,
    'role': role,
    'type': type,
    'meter': meterId,
  }) + '|' + payloadText;
  return sha256.convert(utf8.encode(body)).toString();
}

const String kGenesisHash = 'GENESIS';

/// يضيف عملية للسجل داخل المعاملة نفسها. القفل يضمن تسلسل البصمات.
Future<int> appendEvent(
  TxSession tx, {
  required String actor,
  required String role,
  required String type,
  String? meterId,
  required Map<String, dynamic> payload,
}) async {
  await tx.execute('SELECT pg_advisory_xact_lock(7301)');
  final last = await tx.execute(
      'SELECT hash FROM events ORDER BY id DESC LIMIT 1');
  final prev = last.isEmpty ? kGenesisHash : last.first[0] as String;
  final at = DateTime.now().toUtc().toIso8601String();
  final payloadText = canonicalJson(payload);
  final hash = eventHash(
    prevHash: prev,
    at: at,
    actor: actor,
    role: role,
    type: type,
    meterId: meterId,
    payloadText: payloadText,
  );
  final r = await tx.execute(
    Sql.named('''
      INSERT INTO events (at, at_text, actor, role, type, meter_id, payload, payload_text, prev_hash, hash)
      VALUES (@atTs::timestamptz, @atText, @actor, @role, @type, @meter, @payloadJson::jsonb, @payloadText, @prev, @hash)
      RETURNING id
    '''),
    parameters: {
      // كل قيمة بمعاملها الخاص: نفس المعامل بنوعين يغيّر النص المحفوظ
      'atTs': at,
      'atText': at,
      'actor': actor,
      'role': role,
      'type': type,
      'meter': meterId,
      'payloadJson': payloadText,
      'payloadText': payloadText,
      'prev': prev,
      'hash': hash,
    },
  );
  return r.first[0] as int;
}

/// يتحقق من سلامة السجل كاملاً. يرجع رقم أول عملية معدّلة، أو null إذا سليم.
Future<int?> verifyEventChain(Session db) async {
  final rows = await db.execute(
      'SELECT id, at_text, actor, role, type, meter_id, payload_text, prev_hash, hash FROM events ORDER BY id');
  var prev = kGenesisHash;
  for (final r in rows) {
    final id = r[0] as int;
    if (r[7] != prev) return id;
    final h = eventHash(
      prevHash: prev,
      at: r[1] as String,
      actor: r[2] as String,
      role: r[3] as String,
      type: r[4] as String,
      meterId: r[5] as String?,
      payloadText: r[6] as String,
    );
    if (h != r[8]) return id;
    prev = r[8] as String;
  }
  return null;
}
