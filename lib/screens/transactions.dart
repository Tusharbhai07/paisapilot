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
    if (_accountFilter != null && p.accountById(_accountFilter!) == null) {
      _accountFilter = null;
    }
    final list = p.txns
        .where((t) => _accountFilter == null || t.accountId == _accountFilter)
        .where((t) =>
            _query.isEmpty ||
            t.description.toLowerCase().contains(_query) ||
            t.category.toLowerCase().contains(_query))
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));

    // Group by month.
    final groups = <String, List<Txn>>{};
    for (final t in list) {
      final k = '${t.date.year}-${t.date.month.toString().padLeft(2, '0')}';
      groups.putIfAbsent(k, () => []).add(t);
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Money'),
        actions: [
          IconButton(
            tooltip: 'Import bank CSV',
            icon: const Icon(Icons.upload_file),
            onPressed: () => _import(context),
          ),
          const ProfileMenu(),
          const SizedBox(width: 8),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: p.accounts.isEmpty ? null : () => _edit(context, null),
        icon: const Icon(Icons.add),
        label: const Text('Add'),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Search description or category',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
          ),
        ),
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: ChoiceChip(
                  label: const Text('All'),
                  selected: _accountFilter == null,
                  onSelected: (_) => setState(() => _accountFilter = null),
                ),
              ),
              for (final a in p.accounts)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: ChoiceChip(
                    label: Text(a.name),
                    selected: _accountFilter == a.id,
                    onSelected: (_) => setState(() => _accountFilter = a.id),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: list.isEmpty
              ? const _Empty()
              : ListView(
                  padding: const EdgeInsets.only(bottom: 96),
                  children: [
                    for (final e in groups.entries) ...[
                      _MonthHeader(e.key, e.value, s),
                      for (final t in e.value) _row(context, s, t),
                    ]
                  ],
                ),
        ),
      ]),
    );
  }

  Widget _row(BuildContext context, AppState s, Txn t) {
    final acc = s.p.accountById(t.accountId);
    final cur = acc?.currency ?? 'AUD';
    final cs = Theme.of(context).colorScheme;
    return Dismissible(
      key: ValueKey(t.id),
      direction: DismissDirection.endToStart,
      background: Container(
        color: cs.errorContainer,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: Icon(Icons.delete, color: cs.onErrorContainer),
      ),
      onDismissed: (_) => s.deleteTxn(t.id),
      child: ListTile(
        onTap: () => _edit(context, t),
        title: Text(t.description, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
            '${t.date.day}/${t.date.month} · ${t.category} · ${acc?.name ?? '?'}'
            '${t.counterAmount != null && t.amount != 0 ? ' · ${formatMoney(t.counterAmount!, 'INR')} @ ₹${(t.counterAmount! / t.amount.abs()).toStringAsFixed(2)}' : ''}'),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(formatMoney(t.amount, cur),
                style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: t.amount >= 0 ? Colors.green.shade700 : null)),
            if (cur == 'INR')
              Text(formatMoney(s.toAud(t.amount, 'INR'), 'AUD'),
                  style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }

  Future<void> _edit(BuildContext context, Txn? existing) async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => TxnEditor(existing: existing),
    );
  }

  Future<void> _import(BuildContext context) async {
    final s = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (s.p.accounts.isEmpty) return;
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv', 'txt'],
      withData: true,
    );
    if (res == null || res.files.isEmpty) return;
    final f = res.files.first;
    String text;
    try {
      if (f.bytes != null) {
        text = utf8.decode(f.bytes!, allowMalformed: true);
      } else if (f.path != null) {
        text = await File(f.path!).readAsString();
      } else {
        return;
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Could not read file: $e')));
      return;
    }
    if (!context.mounted) return;
    final accountId = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Import into which account?'),
        children: [
          for (final a in s.p.accounts.where((a) => a.kind != AccountKind.loan))
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, a.id),
              child: Text('${a.name} (${a.currency})'),
            ),
        ],
      ),
    );
    if (accountId == null) return;
    final txns = CsvImporter.toTxns(text, accountId);
    if (txns.isEmpty) {
      messenger.showSnackBar(const SnackBar(
          content: Text(
              'No transactions found. Make sure the file has date and amount columns.')));
      return;
    }
    final added = s.importTxns(txns);
    messenger.showSnackBar(SnackBar(
        content: Text(
            'Imported $added transactions (${txns.length - added} duplicates skipped). Tap any row to fix its category.')));
  }
}

class _MonthHeader extends StatelessWidget {
  final String ym;
  final List<Txn> txns;
  final AppState s;
  const _MonthHeader(this.ym, this.txns, this.s);
  @override
  Widget build(BuildContext context) {
    final parts = ym.split('-');
    const names = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final label = '${names[int.parse(parts[1]) - 1]} ${parts[0]}';
    double inAud = 0, outAud = 0;
    for (final t in txns) {
      final cur = s.p.accountById(t.accountId)?.currency ?? 'AUD';
      final v = s.toAud(t.amount, cur);
      if (v >= 0) {
        inAud += v;
      } else {
        outAud += -v;
      }
    }
    return Container(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(children: [
        Expanded(
            child: Text(label,
                style: const TextStyle(fontWeight: FontWeight.w700))),
        Text('in ${formatMoney(inAud, 'AUD')}  ·  out ${formatMoney(outAud, 'AUD')}',
            style: Theme.of(context).textTheme.bodySmall),
      ]),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();
  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text(
            'No transactions yet.\n\nTap + to add one, or the upload icon to import a CSV statement from CommBank, ANZ, NAB, Westpac, ING, SBI or HDFC.',
            textAlign: TextAlign.center,
          ),
        ),
      );
}

class TxnEditor extends StatefulWidget {
  final Txn? existing;
  const TxnEditor({super.key, this.existing});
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
    _isExpense = e == null ? true : e.amount < 0;
    _category = e?.category ?? 'Other';
    _categoryTouched = e != null;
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
    final accounts = s.p.accounts;
    if (_accountId.isEmpty || s.p.accountById(_accountId) == null) {
      _accountId = accounts.first.id;
    }
    final cur = s.p.accountById(_accountId)!.currency;
    final isTransfer = _isExpense &&
        cur == 'AUD' &&
        (_category == 'Remittance to India' || _category == 'Loan repayment');
    final inrAccounts =
        accounts.where((a) => a.currency == 'INR' && a.kind != AccountKind.loan).toList();
    final audVal = double.tryParse(_amount.text.replaceAll(',', ''));
    final inrVal = double.tryParse(_counter.text.replaceAll(',', ''));
    return Padding(
      padding: EdgeInsets.fromLTRB(
          16, 0, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.existing == null ? 'Add transaction' : 'Edit transaction',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('Money out')),
                ButtonSegment(value: false, label: Text('Money in')),
              ],
              selected: {_isExpense},
              onSelectionChanged: (v) => setState(() => _isExpense = v.first),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Amount',
                prefixText: cur == 'INR' ? '₹ ' : 'A\$ ',
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _desc,
              decoration: const InputDecoration(
                  labelText: 'Description (e.g. Woolworths, Wise to SBI NRE)',
                  border: OutlineInputBorder()),
              onChanged: (v) {
                if (!_categoryTouched) {
                  setState(() => _category = Categorizer.categorize(
                      v, _isExpense ? -1 : 1));
                }
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: _accountId,
              decoration: const InputDecoration(
                  labelText: 'Account', border: OutlineInputBorder()),
              items: [
                for (final a in accounts)
                  DropdownMenuItem(
                      value: a.id, child: Text('${a.name} (${a.currency})')),
              ],
              onChanged: (v) => setState(() => _accountId = v ?? _accountId),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: kCategories.contains(_category) ? _category : 'Other',
              decoration: const InputDecoration(
                  labelText: 'Category', border: OutlineInputBorder()),
              items: [
                for (final c in kCategories)
                  DropdownMenuItem(value: c, child: Text(c)),
              ],
              onChanged: (v) => setState(() {
                _category = v ?? 'Other';
                _categoryTouched = true;
              }),
            ),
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
                  border: const OutlineInputBorder(),
                ),
              ),
              if (widget.existing == null && inrAccounts.isNotEmpty) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: _creditAccountId,
                  decoration: const InputDecoration(
                      labelText: 'Also record the ₹ arriving in',
                      border: OutlineInputBorder()),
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
            OutlinedButton.icon(
              icon: const Icon(Icons.event),
              label: Text('${_date.day}/${_date.month}/${_date.year}'),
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
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              decoration: const InputDecoration(
                  labelText: 'Note (optional)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () {
                final v = double.tryParse(_amount.text.replaceAll(',', ''));
                if (v == null || v == 0) return;
                final counter = isTransfer
                    ? double.tryParse(_counter.text.replaceAll(',', ''))
                    : null;
                final t = Txn(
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
                  s.addTxn(t);
                  if (counter != null && _creditAccountId.isNotEmpty) {
                    s.addTxn(Txn(
                      date: _date,
                      description: 'Received: ${t.description}',
                      amount: counter,
                      accountId: _creditAccountId,
                      category: 'Remittance to India',
                    ));
                  }
                } else {
                  s.updateTxn(t);
                }
                Navigator.pop(context);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }
}
