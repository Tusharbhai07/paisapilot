import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../finance.dart';
import '../main.dart' show ProfileMenu;
import '../models.dart';
import '../services/categorizer.dart';
import '../services/csv_import.dart';
import '../state.dart';
import '../widgets/category_style.dart';
import '../widgets/txn_tile.dart';

/// Opens the add/edit sheet. [category] pre-selects a category for new ones.
Future<void> openTxnEditor(BuildContext context,
    {Txn? existing, String? category}) async {
  final s = AppScope.of(context);
  if (s.p.accounts.isEmpty) return;
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => TxnEditor(existing: existing, initialCategory: category),
  );
}

/// Result of picking and importing a statement.
typedef StatementImport = ({
  String fileName,
  String accountId,
  List<Txn> txns,
  int added,
});

/// Pick a bank statement CSV and import it into an account.
Future<void> importStatement(BuildContext context) async {
  final r = await pickAndImportStatement(context);
  if (r == null || !context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(
          'Imported ${r.added} transactions (${r.txns.length - r.added} duplicates skipped). Tap any row to fix its category.')));
}

/// Shared by the Money tab and the AI advisor. Returns null if cancelled.
Future<StatementImport?> pickAndImportStatement(BuildContext context) async {
  final s = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  if (s.p.accounts.isEmpty) return null;
  final res = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: ['csv', 'txt'],
    withData: true,
  );
  if (res == null || res.files.isEmpty) return null;
  final f = res.files.first;
  String text;
  try {
    if (f.bytes != null) {
      text = utf8.decode(f.bytes!, allowMalformed: true);
    } else if (f.path != null) {
      text = await File(f.path!).readAsString();
    } else {
      return null;
    }
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Could not read file: $e')));
    return null;
  }
  if (!context.mounted) return null;
  final accountId = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text('Import into which account?',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        ),
        for (final a in s.p.accounts.where((a) => a.kind != AccountKind.loan))
          ListTile(
            leading: const Icon(Icons.account_balance_wallet_outlined),
            title: Text(a.name),
            subtitle: Text('${a.kind.label} · ${a.currency}'),
            onTap: () => Navigator.pop(ctx, a.id),
          ),
        const SizedBox(height: 12),
      ]),
    ),
  );
  if (accountId == null) return null;
  final txns = CsvImporter.toTxns(text, accountId);
  if (txns.isEmpty) {
    messenger.showSnackBar(const SnackBar(
        content: Text(
            'No transactions found. Make sure the file has date and amount columns. For SBI, download the statement as Excel, open it in Google Sheets and save as CSV.')));
    return null;
  }
  final added = s.importTxns(txns);
  return (fileName: f.name, accountId: accountId, txns: txns, added: added);
}

class TransactionsScreen extends StatefulWidget {
  const TransactionsScreen({super.key});
  @override
  State<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends State<TransactionsScreen> {
  String? _accountFilter;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.p;
    final t = Theme.of(context);
    if (_accountFilter != null && p.accountById(_accountFilter!) == null) {
      _accountFilter = null;
    }
    final list = p.txns
        .where((x) => _accountFilter == null || x.accountId == _accountFilter)
        .where((x) =>
            _query.isEmpty ||
            x.description.toLowerCase().contains(_query) ||
            x.category.toLowerCase().contains(_query))
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));

    // Group by day.
    final groups = <String, List<Txn>>{};
    for (final x in list) {
      final k = x.date.toIso8601String().substring(0, 10);
      groups.putIfAbsent(k, () => []).add(x);
    }

    // This month's totals (AUD) for the header.
    final now = DateTime.now();
    double inAud = 0, outAud = 0;
    for (final x in p.txns) {
      if (x.date.year != now.year || x.date.month != now.month) continue;
      final cur = p.accountById(x.accountId)?.currency ?? 'AUD';
      final v = s.toAud(x.amount, cur);
      if (v >= 0) {
        inAud += v;
      } else {
        outAud += -v;
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Money'),
        actions: [
          IconButton(
            tooltip: 'Import bank statement (CSV)',
            icon: const Icon(Icons.upload_file_rounded),
            onPressed: () => importStatement(context),
          ),
          const ProfileMenu(),
          const SizedBox(width: 8),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: p.accounts.isEmpty ? null : () => openTxnEditor(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
        children: [
          Row(children: [
            Expanded(
                child: _MiniStat(
                    label: 'In this month',
                    value: formatMoney(inAud, 'AUD'),
                    icon: Icons.south_west_rounded,
                    color: const Color(0xFF2E7D32))),
            const SizedBox(width: 12),
            Expanded(
                child: _MiniStat(
                    label: 'Out this month',
                    value: formatMoney(outAud, 'AUD'),
                    icon: Icons.north_east_rounded,
                    color: t.colorScheme.error)),
          ]),
          const SizedBox(height: 12),
          TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search_rounded),
              hintText: 'Search description or category',
              isDense: true,
            ),
            onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: const Text('All'),
                    selected: _accountFilter == null,
                    onSelected: (_) => setState(() => _accountFilter = null),
                  ),
                ),
                for (final a in p.accounts)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(a.name),
                      selected: _accountFilter == a.id,
                      onSelected: (_) => setState(() => _accountFilter = a.id),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          if (list.isEmpty)
            const _Empty()
          else
            for (final e in groups.entries) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
                child: Row(children: [
                  Expanded(
                    child: Text(dayLabel(e.value.first.date),
                        style: t.textTheme.titleSmall
                            ?.copyWith(fontWeight: FontWeight.w700)),
                  ),
                  Text(_dayNet(s, e.value),
                      style: t.textTheme.bodySmall
                          ?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                ]),
              ),
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Column(children: [
                    for (final x in e.value)
                      Dismissible(
                        key: ValueKey(x.id),
                        direction: DismissDirection.endToStart,
                        background: Container(
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.only(right: 16),
                          child: Icon(Icons.delete_rounded,
                              color: t.colorScheme.error),
                        ),
                        onDismissed: (_) => s.deleteTxn(x.id),
                        child: TxnTile(x,
                            onTap: () => openTxnEditor(context, existing: x)),
                      ),
                  ]),
                ),
              ),
            ],
        ],
      ),
    );
  }

  static String _dayNet(AppState s, List<Txn> txns) {
    double net = 0;
    for (final x in txns) {
      final cur = s.p.accountById(x.accountId)?.currency ?? 'AUD';
      net += s.toAud(x.amount, cur);
    }
    return '${net >= 0 ? '+' : '−'}${formatMoney(net.abs(), 'AUD')}';
  }
}

class _MiniStat extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  const _MiniStat(
      {required this.label,
      required this.value,
      required this.icon,
      required this.color});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label,
                  style: t.textTheme.bodySmall
                      ?.copyWith(color: t.colorScheme.onSurfaceVariant)),
              Text(value,
                  style: t.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w800)),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
      child: Column(children: [
        Icon(Icons.receipt_long_rounded,
            size: 56, color: t.colorScheme.primary.withValues(alpha: 0.5)),
        const SizedBox(height: 12),
        Text('No transactions yet', style: t.textTheme.titleMedium),
        const SizedBox(height: 6),
        const Text(
          'Tap Add, or import a CSV statement from CommBank, ANZ, NAB, Westpac, ING, SBI or HDFC with the upload icon.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          icon: const Icon(Icons.upload_file_rounded),
          label: const Text('Import statement'),
          onPressed: () => importStatement(context),
        ),
      ]),
    );
  }
}

class TxnEditor extends StatefulWidget {
  final Txn? existing;
  final String? initialCategory;
  const TxnEditor({super.key, this.existing, this.initialCategory});
  @override
  State<TxnEditor> createState() => _TxnEditorState();
}

class _TxnEditorState extends State<TxnEditor> {
  late TextEditingController _desc;
  late TextEditingController _amount;
  late TextEditingController _note;
  late TextEditingController _counter;
  String _creditAccountId = ''; // '' = don't record
  late DateTime _date;
  late String _accountId;
  late String _category;
  bool _isExpense = true;
  bool _categoryTouched = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _desc = TextEditingController(text: e?.description ?? '');
    _amount = TextEditingController(
        text: e == null ? '' : e.amount.abs().toStringAsFixed(2));
    _note = TextEditingController(text: e?.note ?? '');
    _counter = TextEditingController(
        text: e?.counterAmount == null ? '' : e!.counterAmount!.toStringAsFixed(0));
    _date = e?.date ?? DateTime.now();
    _category = e?.category ?? widget.initialCategory ?? 'Other';
    _isExpense = e == null ? _category != 'Income' : e.amount < 0;
    _categoryTouched = e != null || widget.initialCategory != null;
    _accountId = e?.accountId ?? '';
  }

  @override
  void dispose() {
    _desc.dispose();
    _amount.dispose();
    _note.dispose();
    _counter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final t = Theme.of(context);
    final accounts = s.p.accounts;
    if (_accountId.isEmpty || s.p.accountById(_accountId) == null) {
      _accountId = accounts.first.id;
    }
    final cur = s.p.accountById(_accountId)!.currency;
    final isTransfer = _isExpense &&
        cur == 'AUD' &&
        (_category == 'Remittance to India' || _category == 'Loan repayment');
    final inrAccounts = accounts
        .where((a) => a.currency == 'INR' && a.kind != AccountKind.loan)
        .toList();
    final audVal = double.tryParse(_amount.text.replaceAll(',', ''));
    final inrVal = double.tryParse(_counter.text.replaceAll(',', ''));
    final cats = kCategories
        .where((c) => _isExpense ? c != 'Income' : true)
        .toList();
    final amountColor =
        _isExpense ? t.colorScheme.onSurface : const Color(0xFF2E7D32);

    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 0, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(
                    value: true,
                    icon: Icon(Icons.north_east_rounded),
                    label: Text('Expense')),
                ButtonSegment(
                    value: false,
                    icon: Icon(Icons.south_west_rounded),
                    label: Text('Income')),
              ],
              selected: {_isExpense},
              onSelectionChanged: (v) => setState(() {
                _isExpense = v.first;
                if (!_isExpense && !_categoryTouched) _category = 'Income';
                if (_isExpense && _category == 'Income') _category = 'Other';
              }),
            ),
            const SizedBox(height: 16),
            // Big amount entry
            TextField(
              controller: _amount,
              autofocus: widget.existing == null,
              textAlign: TextAlign.center,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              style: t.textTheme.displaySmall
                  ?.copyWith(fontWeight: FontWeight.w800, color: amountColor),
              decoration: InputDecoration(
                hintText: '0',
                prefixText: cur == 'INR' ? '₹ ' : 'A\$ ',
                prefixStyle: t.textTheme.headlineSmall
                    ?.copyWith(color: t.colorScheme.onSurfaceVariant),
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _desc,
              decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.edit_note_rounded),
                  hintText: 'What was it? e.g. Woolworths, Wise to SBI NRE'),
              onChanged: (v) {
                if (!_categoryTouched) {
                  setState(() => _category =
                      Categorizer.categorize(v, _isExpense ? -1 : 1));
                }
              },
            ),
            const SizedBox(height: 16),
            Text('Category',
                style: t.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final c in cats)
                ChoiceChip(
                  avatar: Icon(catStyle(c).icon,
                      size: 18,
                      color: _category == c ? null : catStyle(c).color),
                  label: Text(c),
                  selected: _category == c,
                  showCheckmark: false,
                  onSelected: (_) => setState(() {
                    _category = c;
                    _categoryTouched = true;
                  }),
                ),
            ]),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: _accountId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                      labelText: 'Account', isDense: true),
                  items: [
                    for (final a in accounts)
                      DropdownMenuItem(
                          value: a.id,
                          child: Text('${a.name} (${a.currency})',
                              overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (v) => setState(() => _accountId = v ?? _accountId),
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                icon: const Icon(Icons.event_rounded),
                label: Text(dayLabel(_date)),
                onPressed: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: _date,
                    firstDate: DateTime(2015),
                    lastDate: DateTime(2100),
                  );
                  if (d != null) setState(() => _date = d);
                },
              ),
            ]),
            if (isTransfer) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _counter,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'INR received in India',
                  prefixText: '₹ ',
                  helperText: audVal != null && inrVal != null && audVal > 0
                      ? 'Your rate ₹${(inrVal / audVal).toStringAsFixed(2)} vs live ₹${s.audInr.toStringAsFixed(2)} · cost ${formatMoney(audVal * s.audInr - inrVal, 'INR')}'
                      : 'Optional: tracks what transfers really cost you',
                ),
              ),
              if (widget.existing == null && inrAccounts.isNotEmpty) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: _creditAccountId,
                  decoration: const InputDecoration(
                      labelText: 'Also record the ₹ arriving in'),
                  items: [
                    const DropdownMenuItem<String>(
                        value: '', child: Text('Don\'t record')),
                    for (final a in inrAccounts)
                      DropdownMenuItem<String>(value: a.id, child: Text(a.name)),
                  ],
                  onChanged: (v) => setState(() => _creditAccountId = v ?? ''),
                ),
              ],
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.sticky_note_2_outlined),
                  hintText: 'Note (optional)'),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () {
                final v = double.tryParse(_amount.text.replaceAll(',', ''));
                if (v == null || v == 0) {
                  ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Enter an amount first.')));
                  return;
                }
                final counter = isTransfer
                    ? double.tryParse(_counter.text.replaceAll(',', ''))
                    : null;
                final txn = Txn(
                  id: widget.existing?.id,
                  date: _date,
                  description:
                      _desc.text.trim().isEmpty ? _category : _desc.text.trim(),
                  amount: _isExpense ? -v.abs() : v.abs(),
                  accountId: _accountId,
                  category: _category,
                  note: _note.text.trim(),
                  counterAmount: counter,
                  midRate: counter == null
                      ? null
                      : (widget.existing?.midRate ?? s.audInr),
                );
                if (widget.existing == null) {
                  s.addTxn(txn);
                  if (counter != null && _creditAccountId.isNotEmpty) {
                    s.addTxn(Txn(
                      date: _date,
                      description: 'Received: ${txn.description}',
                      amount: counter,
                      accountId: _creditAccountId,
                      category: 'Remittance to India',
                    ));
                  }
                } else {
                  s.updateTxn(txn);
                }
                Navigator.pop(context);
              },
              child: Text(widget.existing == null ? 'Save' : 'Update'),
            ),
            if (widget.existing != null) ...[
              const SizedBox(height: 8),
              TextButton.icon(
                icon: Icon(Icons.delete_outline_rounded, color: t.colorScheme.error),
                label: Text('Delete', style: TextStyle(color: t.colorScheme.error)),
                onPressed: () {
                  s.deleteTxn(widget.existing!.id);
                  Navigator.pop(context);
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}
