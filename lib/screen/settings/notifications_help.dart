// ignore_for_file: invalid_use_of_protected_member, unused_element
part of '../../main.dart';

/// شرح إعدادات البطارية: بعض الجوالات توقف إشعارات التطبيقات الجديدة لتوفير البطارية
/// (واتساب وتيليجرام مستثنين من المصنع). الخطوات تطلع حسب شركة الجوال.
extension _NotificationsHelpPart on _DawadiyaControllerScreenState {
  static const _common = [
    'تأكد إنك ما سجّلت خروج من التطبيق (الإشعارات توصل للحساب المسجّل بس).',
    'إعدادات الجوال ← التطبيقات ← مياه الداودية ← الإشعارات: فعّلها كلها.',
    'إعدادات الجوال ← التطبيقات ← مياه الداودية ← البطارية: اختر «غير مقيّد» أو «بدون قيود».',
  ];

  static const _byBrand = <String, (String, List<String>)>{
    'huawei': ('هواوي', [
      'الإعدادات ← البطارية ← تشغيل التطبيقات ← مياه الداودية: اقفل «إدارة تلقائية».',
      'وفعّل الثلاثة: التشغيل التلقائي، التشغيل الثانوي، التشغيل في الخلفية.',
    ]),
    'honor': ('هونر', [
      'الإعدادات ← البطارية ← تشغيل التطبيقات ← مياه الداودية: اقفل «إدارة تلقائية».',
      'وفعّل الثلاثة: التشغيل التلقائي، التشغيل الثانوي، التشغيل في الخلفية.',
    ]),
    'xiaomi': ('شاومي', [
      'الإعدادات ← التطبيقات ← مياه الداودية ← التشغيل التلقائي: فعّله.',
      'ونفس الصفحة ← توفير البطارية: اختر «بلا قيود».',
    ]),
    'redmi': ('ريدمي', [
      'الإعدادات ← التطبيقات ← مياه الداودية ← التشغيل التلقائي: فعّله.',
      'ونفس الصفحة ← توفير البطارية: اختر «بلا قيود».',
    ]),
    'poco': ('بوكو', [
      'الإعدادات ← التطبيقات ← مياه الداودية ← التشغيل التلقائي: فعّله.',
      'ونفس الصفحة ← توفير البطارية: اختر «بلا قيود».',
    ]),
    'oppo': ('أوبو', [
      'الإعدادات ← البطارية ← مياه الداودية: فعّل «السماح بالنشاط في الخلفية» و«التشغيل التلقائي».',
    ]),
    'realme': ('ريلمي', [
      'الإعدادات ← البطارية ← مياه الداودية: فعّل «السماح بالنشاط في الخلفية» و«التشغيل التلقائي».',
    ]),
    'vivo': ('فيفو', [
      'الإعدادات ← البطارية ← استهلاك الطاقة في الخلفية: اسمح لمياه الداودية.',
      'وفي «التشغيل التلقائي» فعّل مياه الداودية.',
    ]),
    'samsung': ('سامسونج', [
      'الإعدادات ← البطارية ← حدود استخدام الخلفية: تأكد إن مياه الداودية مو في «التطبيقات النائمة».',
    ]),
    'infinix': ('إنفنكس', [
      'إدارة الهاتف ← إدارة التشغيل التلقائي: فعّل مياه الداودية.',
      'والإعدادات ← البطارية ← مياه الداودية: اسمح بالعمل في الخلفية.',
    ]),
    'tecno': ('تكنو', [
      'إدارة الهاتف ← إدارة التشغيل التلقائي: فعّل مياه الداودية.',
      'والإعدادات ← البطارية ← مياه الداودية: اسمح بالعمل في الخلفية.',
    ]),
  };

  Future<void> _openNotificationsHelp() async {
    final maker = await DeviceIdentity.manufacturer();
    (String, List<String>)? brand;
    for (final e in _byBrand.entries) {
      if (maker.contains(e.key)) brand = e.value;
    }
    if (!mounted) return;
    final steps = [..._common, ...?brand?.$2];
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.battery_alert_rounded, size: 38, color: DawadiyaColors.blue),
        title: const Text('الإشعارات ما توصل؟'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                brand == null
                    ? 'بعض الجوالات توقف إشعارات التطبيقات لتوفير البطارية. سوّ هذي الخطوات مرة وحدة:'
                    : 'جوالك ${brand.$1}، وهذا النوع يوقف إشعارات التطبيقات لتوفير البطارية. سوّ هذي الخطوات مرة وحدة:',
                style: const TextStyle(fontSize: 14),
              ),
              const SizedBox(height: 10),
              for (var i = 0; i < steps.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('${i + 1}. ${steps[i]}', style: const TextStyle(fontSize: 13.5, height: 1.5)),
                ),
              const SizedBox(height: 4),
              const Text('أسماء القوائم تختلف شوي حسب إصدار الجوال.',
                  style: TextStyle(fontSize: 12, color: Colors.grey)),
            ],
          ),
        ),
        actions: [
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('تمام')),
        ],
      ),
    );
  }
}
