part of 'assistant_screen.dart';

// عرض جواب المساعد المنسّق (جداول، أرقام، أزرار)

/// يحوّل رد المساعد لعناصر مرتبة: **عريض**، قوائم، أرقام، ومبالغ بارزة
class _RichAnswer {
  static const _navy = Color(0xFF0A2A66);
  static const _blue = Color(0xFF1565C0);
  static final _money = RegExp(r'[\d٠-٩][\d٠-٩,٬.]*\s*(?:ر\.ي|ريال)');
  static final _numbered = RegExp(r'^(\d+)[\.\)\-]\s+');

  static List<Widget> build(String text) {
    final out = <Widget>[];
    final lines = text.trim().split('\n');
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trimRight();
      final t = line.trim();
      // جدول ماركداون: سطور متتالية تبدأ بـ |
      if (t.startsWith('|')) {
        final block = <String>[];
        while (i < lines.length && lines[i].trim().startsWith('|')) {
          block.add(lines[i].trim());
          i++;
        }
        i--;
        final table = _table(block);
        if (table != null) {
          out.add(table);
          continue;
        }
      }
      if (t.isEmpty) {
        out.add(const SizedBox(height: 6));
        continue;
      }
      if (t.startsWith('#')) {
        out.add(Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 4),
          child: Text.rich(TextSpan(children: _spans(t.replaceFirst(RegExp(r'^#+\s*'), ''), bold: true)),
              style: const TextStyle(fontSize: 15.5, color: _navy)),
        ));
        continue;
      }
      final isTotal = t.contains('مجموع') || t.contains('الإجمالي') || t.contains('المجموع');
      final num = _numbered.firstMatch(t);
      if (num != null) {
        out.add(_listRow(
          lead: Container(
            width: 22,
            height: 22,
            margin: const EdgeInsets.only(top: 1),
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: Color(0xFFE3F0FD), shape: BoxShape.circle),
            child: Text(num.group(1)!,
                style: const TextStyle(color: _blue, fontWeight: FontWeight.w900, fontSize: 12)),
          ),
          text: t.substring(num.end),
        ));
        continue;
      }
      if (t.startsWith('- ') || t.startsWith('• ') || t.startsWith('* ')) {
        out.add(_listRow(
          lead: Container(
            width: 7,
            height: 7,
            margin: const EdgeInsets.only(top: 9, left: 7, right: 7),
            decoration: const BoxDecoration(color: _blue, shape: BoxShape.circle),
          ),
          text: t.substring(2),
        ));
        continue;
      }
      final para = Text.rich(TextSpan(children: _spans(t)),
          style: const TextStyle(fontSize: 15, height: 1.55, color: _navy));
      out.add(isTotal
          ? Container(
              margin: const EdgeInsets.only(top: 6, bottom: 2),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: const Color(0xFFEAF3FD),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFC9DDF4)),
              ),
              child: para,
            )
          : Padding(padding: const EdgeInsets.only(bottom: 2), child: para));
    }
    return out;
  }

  static List<String> _cells(String row) {
    var r = row.trim();
    if (r.startsWith('|')) r = r.substring(1);
    if (r.endsWith('|')) r = r.substring(0, r.length - 1);
    return [for (final c in r.split('|')) c.trim()];
  }

  /// جدول بنفس ألوان الشاشة: رأس أزرق متدرّج، صفوف بالتناوب، وسطر الإجمالي مميز
  static Widget? _table(List<String> block) {
    final rows = <List<String>>[];
    for (final r in block) {
      final cells = _cells(r);
      // سطر الفاصل |---|:---:|
      if (cells.every((c) => RegExp(r'^:?-{2,}:?$').hasMatch(c.replaceAll(' ', '')))) continue;
      rows.add(cells);
    }
    if (rows.length < 2) return null;
    final cols = rows.map((r) => r.length).reduce((a, b) => a > b ? a : b);
    List<String> pad(List<String> r) => [...r, for (var k = r.length; k < cols; k++) ''];
    bool isTotal(List<String> r) =>
        r.any((c) => c.contains('الإجمالي') || c.contains('المجموع') || c.contains('إجمالي'));
    Widget cell(String txt, {bool head = false, bool total = false, bool first = false}) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Text.rich(
            TextSpan(children: _spans(txt, bold: head || total)),
            textAlign: first ? TextAlign.start : TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              height: 1.35,
              color: head ? Colors.white : (total ? _blue : _navy),
            ),
          ),
        );
    final header = pad(rows.first);
    final body = rows.skip(1).map(pad).toList();
    return Container(
      margin: const EdgeInsets.only(top: 4, bottom: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFC9DDF4)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Table(
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        columnWidths: {0: const FlexColumnWidth(1.35)},
        children: [
          TableRow(
            decoration: const BoxDecoration(
              gradient: LinearGradient(colors: [Color(0xFF1E88E5), Color(0xFF1565C0), _navy]),
            ),
            children: [
              for (var k = 0; k < cols; k++) cell(header[k], head: true, first: k == 0)
            ],
          ),
          for (var r = 0; r < body.length; r++)
            TableRow(
              decoration: BoxDecoration(
                color: isTotal(body[r])
                    ? const Color(0xFFE3F0FD)
                    : (r.isEven ? Colors.white : const Color(0xFFF3F8FE)),
                border: isTotal(body[r])
                    ? const Border(top: BorderSide(color: Color(0xFF90CAF9), width: 1.2))
                    : null,
              ),
              children: [
                for (var k = 0; k < cols; k++)
                  cell(body[r][k], total: isTotal(body[r]), first: k == 0)
              ],
            ),
        ],
      ),
    );
  }

  static Widget _listRow({required Widget lead, required String text}) => Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFFF6FAFE),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          lead,
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(TextSpan(children: _spans(text)),
                style: const TextStyle(fontSize: 14.5, height: 1.5, color: _navy)),
          ),
        ]),
      );

  /// **عريض** والمبالغ بلون بارز
  static List<InlineSpan> _spans(String s, {bool bold = false}) {
    final out = <InlineSpan>[];
    final parts = s.split('**');
    for (var i = 0; i < parts.length; i++) {
      final isBold = bold || i.isOdd;
      final p = parts[i];
      if (p.isEmpty) continue;
      var last = 0;
      for (final m in _money.allMatches(p)) {
        if (m.start > last) {
          out.add(TextSpan(
              text: p.substring(last, m.start),
              style: TextStyle(fontWeight: isBold ? FontWeight.w900 : FontWeight.w500)));
        }
        out.add(TextSpan(
            text: m.group(0),
            style: const TextStyle(fontWeight: FontWeight.w900, color: _blue)));
        last = m.end;
      }
      if (last < p.length) {
        out.add(TextSpan(
            text: p.substring(last),
            style: TextStyle(fontWeight: isBold ? FontWeight.w900 : FontWeight.w500)));
      }
    }
    return out;
  }
}
