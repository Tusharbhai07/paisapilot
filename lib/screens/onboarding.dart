import 'package:flutter/material.dart';

import '../finance.dart';
import '../models.dart';
import '../state.dart';
import '../widgets/common.dart';

/// First-run setup: a few questions instead of editing a demo profile.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});
  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _name = TextEditingController();
  bool _loan = false;
  bool _home = false;
  bool _tempVisa = true;
  bool _medicareCard = false;
  bool _working = true;
  DateTime _start = DateTime(DateTime.now().year, DateTime.now().month + 2, 1);
  double _salary = 0;
  double _other = 0;
  double _living = 2600;
  double _loanBalance = 8600000;
  double _loanRate = 11.75;
  double _homePrice = 8000000;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _finish(AppState s, {bool examples = false}) {
    final accounts = <Account>[
      Account(name: 'Everyday (AU)', kind: AccountKind.auBank, currency: 'AUD'),
      Account(name: 'SBI NRE', kind: AccountKind.nre, currency: 'INR'),
      Account(name: 'SBI NRO', kind: AccountKind.nro, currency: 'INR'),
      if (_loan)
        Account(
            name: 'Education loan',
            kind: AccountKind.loan,
            currency: 'INR',
            openingBalance: -_loanBalance),
    ];
    final p = Profile(
      name: _name.text.trim().isEmpty ? 'Me' : _name.text.trim(),
      grossSalaryAud: _salary,
      monthlyExpenseEstimateAud: _living,
      salaryStart: _working ? null : _start,
      otherMonthlyIncomeAud: _other,
      accounts: accounts,
      loan: LoanGoal(
          enabled: _loan, balanceInr: _loanBalance, annualRate: _loanRate / 100),
      home: HomeGoal(enabled: _home, priceInr: _homePrice),
      tax: TaxProfile(
        auTempResident: _tempVisa,
        medicareExempt: _tempVisa && !_medicareCard,
        eduLoanInterestInr: _loan ? _loanBalance * _loanRate / 100 * 0.9 : 0,
      ),
    );
    s.finishOnboarding(p, addExamples: examples);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final t = Theme.of(context);
    final preview = auTakeHome(_salary + _other * 12,
        medicareExempt: _tempVisa && !_medicareCard);

    return Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('PaisaPilot',
                  style: t.textTheme.headlineMedium
                      ?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              const Text(
                  'Earning in Australia, with money goals in India? Answer a few questions and the app sets up your accounts, plans and tax checklist. You can change everything later.'),
            ]),
          ),
          SectionCard(
            title: 'About you',
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextField(
                controller: _name,
                decoration: const InputDecoration(
                    labelText: 'Your name', border: OutlineInputBorder(), isDense: true),
              ),
              const SizedBox(height: 12),
              const Text('What are you working towards?'),
              const SizedBox(height: 6),
              Wrap(spacing: 8, children: [
                FilterChip(
                  label: const Text('Paying off an education loan'),
                  selected: _loan,
                  onSelected: (v) => setState(() => _loan = v),
                ),
                FilterChip(
                  label: const Text('Buying a home in India'),
                  selected: _home,
                  onSelected: (v) => setState(() => _home = v),
                ),
              ]),
            ]),
          ),
          SectionCard(
            title: 'Visa and Medicare',
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('Temporary visa')),
                  ButtonSegment(value: false, label: Text('PR / citizen')),
                ],
                selected: {_tempVisa},
                onSelectionChanged: (v) => setState(() => _tempVisa = v.first),
              ),
              if (_tempVisa)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('I have a Medicare card or have applied for PR'),
                  value: _medicareCard,
                  onChanged: (v) => setState(() => _medicareCard = v),
                ),
              Text(
                _tempVisa
                    ? (_medicareCard
                        ? 'You will pay the 2% Medicare levy. Indian income is still not declared in Australia while you are a temporary resident.'
                        : 'You can probably skip the 2% Medicare levy with a yearly Medicare Entitlement Statement, and you do not declare Indian income in Australia.')
                    : 'Australia taxes your worldwide income, so Indian interest and rent go on your Australian return too.',
                style: t.textTheme.bodySmall,
              ),
            ]),
          ),
          SectionCard(
            title: 'Income',
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              NumField(
                  label: 'Annual salary (gross, excl. super)',
                  prefix: 'A\$ ',
                  value: _salary,
                  onChanged: (v) => setState(() => _salary = v)),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Already being paid this salary'),
                value: _working,
                onChanged: (v) => setState(() => _working = v),
              ),
              if (!_working)
                OutlinedButton.icon(
                  icon: const Icon(Icons.event),
                  label: Text(
                      'Salary starts ${_start.day}/${_start.month}/${_start.year}'),
                  onPressed: () async {
                    final d = await showDatePicker(
                      context: context,
                      initialDate: _start,
                      firstDate: DateTime.now(),
                      lastDate: DateTime(2100),
                    );
                    if (d != null) setState(() => _start = d);
                  },
                ),
              NumField(
                  label: 'Other monthly income (tutoring, casual work)',
                  prefix: 'A\$ ',
                  value: _other,
                  onChanged: (v) => setState(() => _other = v)),
              NumField(
                  label: 'Monthly living costs (rent, food, transport…)',
                  prefix: 'A\$ ',
                  value: _living,
                  onChanged: (v) => setState(() => _living = v)),
              if (_salary > 0)
                KV('Take-home after tax',
                    '${formatMoney(preview.monthlyNet, 'AUD')}/month',
                    bold: true),
              if (_salary > 0)
                KV('Tax + Medicare',
                    '${formatMoney((preview.incomeTax + preview.medicare) / 12, 'AUD')}/month'),
            ]),
          ),
          if (_loan)
            SectionCard(
              title: 'Education loan',
              child: Column(children: [
                NumField(
                    label: 'Outstanding balance',
                    prefix: '₹ ',
                    value: _loanBalance,
                    onChanged: (v) => setState(() => _loanBalance = v)),
                NumField(
                    label: 'Interest rate',
                    suffix: '% p.a.',
                    decimals: 2,
                    value: _loanRate,
                    onChanged: (v) => setState(() => _loanRate = v)),
              ]),
            ),
          if (_home)
            SectionCard(
              title: 'Home in India',
              child: NumField(
                  label: 'Expected property price',
                  prefix: '₹ ',
                  value: _homePrice,
                  onChanged: (v) => setState(() => _homePrice = v)),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              FilledButton(
                onPressed: () => _finish(s),
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('Set up my plan'),
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: s.loadExamples,
                child: const Text('Skip: load the two example profiles'),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
