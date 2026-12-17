// قوالب رسائل العميل (السداد والفواتير...) وعبارة المناسبة المجدولة.
// المالك يعدّل الصيغة من التطبيق، والتعديل يطبق على الرسائل الجاية بس.
part of '../dawadiya_core.dart';

class MessageTemplate {
  final String key;
  final String label;
  final String title;
  final String body;
  final List<String> vars;
  const MessageTemplate(this.key, this.label, this.title, this.body, this.vars);
}

/// الصيغ الأصلية (نفس الرسائل اللي كانت قبل)
const kMessageTemplates = <MessageTemplate>[
  MessageTemplate('invoice', 'فاتورة الشهر', 'فاتورة {الشهر} 🧾',
      'قراءة العداد {القراءة}، مبلغ الفاتورة {المبلغ} ر.ي. عليكم الآن {المتبقي} ر.ي.{إنذار}',
      ['الاسم', 'الشهر', 'القراءة', 'المبلغ', 'المتبقي', 'إنذار']),
  MessageTemplate('payment', 'استلام دفعة', 'تم استلام دفعتك ✅',
      'سُجّلت دفعة {المبلغ} ر.ي. {حالة_الحساب}{المحفظة}{ملاحظة}',
      ['الاسم', 'المبلغ', 'المتبقي', 'حالة_الحساب', 'المحفظة', 'ملاحظة']),
  MessageTemplate('payment_wallet', 'سداد من المحفظة', 'تم السداد من محفظتك ✅',
      'سُجّلت دفعة {المبلغ} ر.ي. {حالة_الحساب}{المحفظة}{ملاحظة}',
      ['الاسم', 'المبلغ', 'المتبقي', 'حالة_الحساب', 'المحفظة', 'ملاحظة']),
  MessageTemplate('transfer_approved', 'اعتماد تحويل', 'تم سداد فاتورتك ✅',
      'تم اعتماد تحويلك ({الإيصال}) وسداد {المبلغ} ر.ي من فاتورة {الشهر}.{المحفظة}',
      ['الاسم', 'الإيصال', 'المبلغ', 'الشهر', 'المحفظة']),
  MessageTemplate('cash', 'استلام المحصّل', 'استلام مبلغ 💵',
      'استلم المحصّل {المحصل} منك {المبلغ} ر.ي نقداً{التوزيع} (رقم العملية: {رقم_العملية}). '
          'احتفظ بهذا الإشعار.{ملاحظة}',
      ['الاسم', 'المحصل', 'المبلغ', 'التوزيع', 'رقم_العملية', 'ملاحظة']),
];

MessageTemplate? messageTemplateFor(String key) {
  for (final t in kMessageTemplates) {
    if (t.key == key) return t;
  }
  return null;
}

/// يبدّل {الكلمة} بقيمتها، والكلمات غير المعروفة تنشال
String fillMessageVars(String text, Map<String, String> vars) =>
    text.replaceAllMapped(RegExp(r'\{([^{}\s]{1,30})\}'), (m) => vars[m.group(1)!] ?? '');

extension MessageRender on DawadiyaStore {
  /// المناسبة الشغّالة اليوم (أول وحدة تنطبق)
  Map<String, dynamic>? activeOccasion([DateTime? now]) {
    final d = now ?? DateTime.now();
    final today = DateTime(d.year, d.month, d.day);
    for (final o in occasions) {
      final s = DateTime.tryParse('${o['start'] ?? ''}');
      final e = DateTime.tryParse('${o['end'] ?? ''}');
      if (s == null || e == null) continue;
      if (!today.isBefore(DateTime(s.year, s.month, s.day)) && !today.isAfter(DateTime(e.year, e.month, e.day))) {
        if ('${o['text'] ?? ''}'.trim().isNotEmpty) return o;
      }
    }
    return null;
  }

  /// الرسالة جاهزة: صيغة المالك (أو الأصلية) + عبارة المناسبة إن وُجدت
  ({String title, String body}) renderMessage(String key, Map<String, String> vars, {DateTime? now}) {
    final def = messageTemplateFor(key);
    final custom = messageTemplates[key];
    final rawTitle = (custom?['title'] ?? '').trim().isNotEmpty ? custom!['title']! : (def?.title ?? '');
    final rawBody = (custom?['body'] ?? '').trim().isNotEmpty ? custom!['body']! : (def?.body ?? '');
    var body = fillMessageVars(rawBody, vars).trim();
    final occ = activeOccasion(now);
    if (occ != null) body = '${'${occ['text']}'.trim()}\n$body';
    return (title: fillMessageVars(rawTitle, vars).trim(), body: body);
  }
}
