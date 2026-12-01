import 'package:flutter/material.dart';

class SectionCard extends StatelessWidget {
  final String? title;
  final Widget child;
  final Widget? trailing;
  const SectionCard({super.key, this.title, required this.child, this.trailing});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(children: [
                  Expanded(
                      child: Text(title!,
                          style: t.textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w600))),
                  if (trailing != null) trailing!,
                ]),
              ),
            child,
          ],
        ),
      ),
    );
  }
}

class Stat extends StatelessWidget {
  final String label;
  final String value;
  final String? sub;
  final Color? color;
  const Stat(this.label, this.value, {super.key, this.sub, this.color});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: t.textTheme.bodySmall
                ?.copyWith(color: t.colorScheme.onSurfaceVariant)),
        const SizedBox(height: 2),
        Text(value,
            style: t.textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w700, color: color)),
        if (sub != null)
          Text(sub!,
              style: t.textTheme.bodySmall
                  ?.copyWith(color: t.colorScheme.onSurfaceVariant)),
      ],
    );
  }
}

class StatRow extends StatelessWidget {
  final List<Widget> children;
  const StatRow(this.children, {super.key});
  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (int i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(width: 12),
            Expanded(child: children[i]),
          ]
        ],
      );
}

class KV extends StatelessWidget {
  final String k;
  final String v;
  final bool bold;
  const KV(this.k, this.v, {super.key, this.bold = false});
  @override
  Widget build(BuildContext context) {
    final style = bold
        ? const TextStyle(fontWeight: FontWeight.w700)
        : const TextStyle();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: [
        Expanded(child: Text(k, style: style)),
        Text(v, style: style),
      ]),
    );
  }
}

class Callout extends StatelessWidget {
  final String text;
  final bool warning;
  const Callout(this.text, {super.key, this.warning = false});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bg = warning ? cs.errorContainer : cs.secondaryContainer;
    final fg = warning ? cs.onErrorContainer : cs.onSecondaryContainer;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration:
          BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(warning ? Icons.warning_amber_rounded : Icons.lightbulb_outline,
            color: fg, size: 20),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: TextStyle(color: fg))),
      ]),
    );
  }
}

/// Number input that commits on change. Shows [suffix] e.g. "%", "₹", "A$".
class NumField extends StatefulWidget {
  final String label;
  final double value;
  final ValueChanged<double> onChanged;
  final String? prefix;
  final String? suffix;
  final int decimals;
  const NumField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.prefix,
    this.suffix,
    this.decimals = 0,
  });

  @override
  State<NumField> createState() => _NumFieldState();
}

class _NumFieldState extends State<NumField> {
  late final TextEditingController _c;
  final FocusNode _focus = FocusNode();

  String _fmt(double v) => widget.decimals == 0
      ? v.round().toString()
      : v.toStringAsFixed(widget.decimals);

  @override
  void initState() {
    super.initState();
    _c = TextEditingController(text: _fmt(widget.value));
  }

  @override
  void didUpdateWidget(covariant NumField old) {
    super.didUpdateWidget(old);
    final current = double.tryParse(_c.text.replaceAll(',', ''));
    if (current == null || (current - widget.value).abs() > 1e-9) {
      if (!_focus.hasFocus) _c.text = _fmt(widget.value);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: TextField(
        controller: _c,
        focusNode: _focus,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: widget.label,
          prefixText: widget.prefix,
          suffixText: widget.suffix,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
        onChanged: (s) {
          final v = double.tryParse(s.replaceAll(',', ''));
          if (v != null) widget.onChanged(v);
        },
      ),
    );
  }
}
