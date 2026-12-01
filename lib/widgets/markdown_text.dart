import 'package:flutter/material.dart';

/// Small markdown renderer for AI answers: headings, bold/italic/code,
/// bullet and numbered lists, quotes, dividers and tables.
class MarkdownText extends StatelessWidget {
  final String text;
  const MarkdownText(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final base = t.textTheme.bodyMedium!.copyWith(height: 1.45);
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    final out = <Widget>[];
    int i = 0;

    while (i < lines.length) {
      final raw = lines[i];
      final line = raw.trimRight();
      final trimmed = line.trimLeft();

      // Table: consecutive lines starting with '|'
      if (trimmed.startsWith('|')) {
        final rows = <List<String>>[];
        while (i < lines.length && lines[i].trimLeft().startsWith('|')) {
          final l = lines[i].trim();
          final isSeparator = RegExp(r'^\|?[\s:\-|]+\|?$').hasMatch(l) && l.contains('-');
          if (!isSeparator) {
            var cells = l.split('|');
            if (cells.isNotEmpty && cells.first.trim().isEmpty) cells = cells.sublist(1);
            if (cells.isNotEmpty && cells.last.trim().isEmpty) {
              cells = cells.sublist(0, cells.length - 1);
            }
            rows.add(cells.map((c) => c.trim()).toList());
          }
          i++;
        }
        if (rows.isNotEmpty) out.add(_table(context, rows, base));
        continue;
      }

      if (trimmed.isEmpty) {
        out.add(const SizedBox(height: 6));
      } else if (RegExp(r'^(-{3,}|\*{3,}|_{3,})$').hasMatch(trimmed)) {
        out.add(const Divider(height: 18));
      } else if (trimmed.startsWith('#')) {
        final level = RegExp(r'^#+').firstMatch(trimmed)!.group(0)!.length;
        final content = trimmed.substring(level).trim();
        final style = level <= 1
            ? t.textTheme.titleLarge
            : level == 2
                ? t.textTheme.titleMedium
                : t.textTheme.titleSmall;
        out.add(Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 4),
          child: Text.rich(
              _inline(content, style!.copyWith(fontWeight: FontWeight.w800))),
        ));
      } else if (trimmed.startsWith('>')) {
        out.add(Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          decoration: BoxDecoration(
            color: t.colorScheme.primaryContainer.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(12),
            border: Border(left: BorderSide(color: t.colorScheme.primary, width: 3)),
          ),
          child: Text.rich(_inline(trimmed.substring(1).trim(), base)),
        ));
      } else if (RegExp(r'^([-*•])\s+').hasMatch(trimmed)) {
        final indent = (line.length - line.trimLeft().length) ~/ 2;
        final content = trimmed.replaceFirst(RegExp(r'^([-*•])\s+'), '');
        out.add(_listItem('•', content, base, indent));
      } else if (RegExp(r'^\d+[.)]\s+').hasMatch(trimmed)) {
        final m = RegExp(r'^(\d+)[.)]\s+').firstMatch(trimmed)!;
        final content = trimmed.substring(m.end);
        out.add(_listItem('${m.group(1)}.', content, base, 0));
      } else {
        out.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Text.rich(_inline(trimmed, base)),
        ));
      }
      i++;
    }

    return SelectionArea(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: out),
    );
  }

  Widget _listItem(String bullet, String content, TextStyle base, int indent) =>
      Padding(
        padding: EdgeInsets.only(left: 4.0 + indent * 14, top: 2, bottom: 2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
              width: 22,
              child: Text(bullet,
                  style: base.copyWith(fontWeight: FontWeight.w700))),
          Expanded(child: Text.rich(_inline(content, base))),
        ]),
      );

  Widget _table(BuildContext context, List<List<String>> rows, TextStyle base) {
    final t = Theme.of(context);
    final cols = rows.map((r) => r.length).fold(0, (a, b) => a > b ? a : b);
    final border = t.colorScheme.outlineVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Table(
          defaultColumnWidth: const IntrinsicColumnWidth(),
          border: TableBorder.all(color: border, borderRadius: BorderRadius.circular(10)),
          children: [
            for (int r = 0; r < rows.length; r++)
              TableRow(
                decoration: r == 0
                    ? BoxDecoration(
                        color: t.colorScheme.primaryContainer.withValues(alpha: 0.6))
                    : null,
                children: [
                  for (int c = 0; c < cols; c++)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 220),
                        child: Text.rich(_inline(
                            c < rows[r].length ? rows[r][c] : '',
                            r == 0
                                ? base.copyWith(fontWeight: FontWeight.w700)
                                : base)),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  /// Inline **bold**, *italic* / _italic_ and `code`.
  static TextSpan _inline(String s, TextStyle style) {
    final spans = <InlineSpan>[];
    final re = RegExp(r'(\*\*[^*]+\*\*|__[^_]+__|`[^`]+`|\*[^*\s][^*]*\*|_[^_\s][^_]*_)');
    int pos = 0;
    for (final m in re.allMatches(s)) {
      if (m.start > pos) spans.add(TextSpan(text: s.substring(pos, m.start)));
      final tok = m.group(0)!;
      if (tok.startsWith('**') || tok.startsWith('__')) {
        spans.add(TextSpan(
            text: tok.substring(2, tok.length - 2),
            style: const TextStyle(fontWeight: FontWeight.w700)));
      } else if (tok.startsWith('`')) {
        spans.add(TextSpan(
            text: tok.substring(1, tok.length - 1),
            style: const TextStyle(fontFamily: 'monospace')));
      } else {
        spans.add(TextSpan(
            text: tok.substring(1, tok.length - 1),
            style: const TextStyle(fontStyle: FontStyle.italic)));
      }
      pos = m.end;
    }
    if (pos < s.length) spans.add(TextSpan(text: s.substring(pos)));
    return TextSpan(style: style, children: spans);
  }
}
