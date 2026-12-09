# سيرفر مياه الداودية

سيرفر Dart + PostgreSQL. يستخدم **نفس النواة** (`packages/dawadiya_core`) اللي في التطبيق،
فالحسابات واحدة بالضبط في الجوال والسيرفر.

## الحماية
- كل عملية تغيّر البيانات تُنفَّذ داخل معاملة واحدة مع قفل العداد.
- كل عملية لها رقم فريد `opId`: لو انرسلت مرتين (ضعف الشبكة) ما تتكرر.
- سجل العمليات `events` متسلسل بالبصمة (SHA-256) ولا يقبل تعديل أو حذف،
  وأي تلاعب مباشر في القاعدة يُكشف من `GET /api/events/verify`.
- كل نسخة من كل عداد تُحفظ في `meter_history` (للمراجعة والاسترجاع).
- قفل لكل حساب بعد 5 محاولات خاطئة.

## التشغيل
```bash
cd server
cp .env.example .env   # عدّل القيم
docker compose up -d --build
curl http://localhost:8080/health
```
النسخ الاحتياطية اليومية تُحفظ في `server/backups/` (آخر 14 نسخة).

## الواجهات
| الطلب | من يستخدمه |
|---|---|
| `POST /api/auth/login` | الكل (`type`: admin / staff / client) |
| `POST /api/auth/logout`, `GET /api/me` | الكل |
| `GET /api/settings` | الكل (العميل والموظف يرون الإعدادات العامة فقط) |
| `GET /api/meters?since=rev` | المسؤول والموظف (مزامنة: المتغير فقط) |
| `GET /api/meters/{id}` | المسؤول والموظف، والعميل لعداده فقط |
| `POST /api/commands/create_meter` | المسؤول |
| `POST /api/commands/record_reading` | الموظف والمسؤول |
| `POST /api/commands/pay` | المسؤول |
| `POST /api/commands/set_month_fees` | المسؤول |
| `POST /api/commands/set_unit_price` | المسؤول |
| `POST /api/commands/archive_meter` | المالك |
| `POST /api/commands/change_password` | الكل (لحسابه) |
| `GET /api/events` | المسؤول |
| `GET /api/events/verify` | المالك |

## الاختبارات
تعمل تلقائياً في GitHub Actions (`.github/workflows/server.yml`) على PostgreSQL 16 حقيقي.
