// Tools the advisor bot can call. Read tools answer straight away using the
// app's own calculations, so the bot's numbers match the screens. Change
// tools never save anything themselves: they return a proposal that the user
// confirms on a card in the chat.

import 'dart:convert';
import 'dart:math' as math;

import '../finance.dart';
import '../models.dart';
import '../pay.dart';
import '../state.dart';
import 'llm.dart' show ToolSpec;

/// A change the bot proposed; applied only when the user taps Confirm.
class Proposal {
  final String summary; // shown on the card, e.g. "Add A$45.00 Groceries…"
  final void Function(AppState s) apply;
  const Proposal(this.summary, this.apply);
}

class BotTool {
  final ToolSpec spec;
  final bool changes; // true: returns a Proposal; false: returns text
  final String Function(AppState s, Map<String, dynamic> a)? read;
  final Proposal Function(AppState s, Map<String, dynamic> a)? propose;
  const BotTool.read(this.spec, String Function(AppState, Map<String, dynamic>) f)
      : changes = false,
        read = f,
        propose = null;
  const BotTool.change(
      this.spec, Proposal Function(AppState, Map<String, dynamic>) f)
      : changes = true,
        read = null,
        propose = f;
}

/// A bad argument: the message goes back to the model so it can fix it.
class ToolError implements Exception {
  final String message;
  ToolError(this.message);
  @override
  String toString() => message;
}

// ------------------------------------------------------------------ helpers

double? _num(Map<String, dynamic> a, String k) {
  final v = a[k];
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.replaceAll(RegExp(r'[^0-9.\-]'), ''));
  return null;
}

String? _str(Map<String, dynamic> a, String k) {
  final v = a[k];
  if (v == null) return null;
  final s = '$v'.trim();
  return s.isEmpty ? null : s;
}

DateTime? _date(String? s) {
  if (s == null) return null;
  final d = DateTime.tryParse(s);
  return d == null ? null : DateTime(d.year, d.month, d.day);
}

String _ymd(DateTime d) => d.toIso8601String().substring(0, 10);
String _aud(double v) => formatMoney(v, 'AUD');
String _inr(double v) => formatMoney(v, 'INR');

/// Money with cents when there are any (A\$82.50), for exact amounts.
String _exact(double v, String currency) =>
    v == v.roundToDouble() || currency == 'INR'
        ? formatMoney(v, currency)
        : '${currency == 'AUD' ? 'A\$' : '$currency '}${v.toStringAsFixed(2)}';

String _category(String? raw) {
  if (raw == null) throw ToolError('category is required');
  for (final c in kCategories) {
    if (c.toLowerCase() == raw.toLowerCase()) return c;
  }
  throw ToolError(
      'Unknown category "$raw". Use one of: ${kCategories.join(', ')}');
}

BudgetPeriod _period(String? raw, BudgetPeriod fallback) {
  if (raw == null) return fallback;
  for (final p in BudgetPeriod.values) {
    if (p.name == raw.toLowerCase() || p.label.toLowerCase() == raw.toLowerCase()) {
      return p;
    }
  }
  throw ToolError('period must be weekly, fortnightly or monthly');
}

String _json(Object o) => const JsonEncoder.withIndent(' ').convert(o);

const _categoryEnum = {'type': 'string', 'enum': kCategories};
const _periodEnum = {
  'type': 'string',
  'enum': ['weekly', 'fortnightly', 'monthly']
};

// --------------------------------------------------------------- read tools

String _findTransactions(AppState s, Map<String, dynamic> a) {
  final from = _date(_str(a, 'from'));
  final to = _date(_str(a, 'to'));
  final cat = _str(a, 'category');
  final text = _str(a, 'text')?.toLowerCase();
  final limit = (_num(a, 'limit') ?? 30).clamp(1, 60).toInt();
  final list = s.p.txns.where((t) {
    if (from != null && t.date.isBefore(from)) return false;
    if (to != null && t.date.isAfter(to.add(const Duration(days: 1)))) return false;
    if (cat != null && t.category.toLowerCase() != cat.toLowerCase()) return false;
    if (text != null &&
        !'${t.description} ${t.note}'.toLowerCase().contains(text)) {
      return false;
    }
    return true;
  }).toList()
    ..sort((x, y) => y.date.compareTo(x.date));
  if (list.isEmpty) return 'No matching transactions.';
  var total = 0.0;
  final rows = <String>[];
  for (final t in list) {
    final acc = s.p.accountById(t.accountId);
    final cur = acc?.currency ?? 'AUD';
    total += s.toAud(t.amount, cur);
    if (rows.length < limit) {
      rows.add(
          '${_ymd(t.date)} | ${formatMoney(t.amount, cur)} | ${t.category} | ${t.description}${t.note.isEmpty ? '' : ' (${t.note})'} | ${acc?.name ?? '?'}');
    }
  }
  return '${list.length} transactions, net ${_aud(total)} (money out is negative).'
      '${list.length > limit ? ' Showing the latest $limit.' : ''}\n${rows.join('\n')}';
}

String _spendingForMonth(AppState s, Map<String, dynamic> a) {
  final now = DateTime.now();
  final raw = _str(a, 'month');
  var month = DateTime(now.year, now.month, 1);
  if (raw != null) {
    final d = DateTime.tryParse(raw.length == 7 ? '$raw-01' : raw);
    if (d == null) throw ToolError('month must look like 2026-11');
    month = DateTime(d.year, d.month, 1);
  }
  final spend = s.spendByCategory(month);
  final cats = {...spend.keys, ...s.p.budgets.keys}.toList()..sort();
  final rows = <Map<String, dynamic>>[];
  for (final c in cats) {
    final spent = spend[c] ?? 0.0;
    final budget = s.p.budgets[c];
    rows.add({
      'category': c,
      'spent_aud': double.parse(spent.toStringAsFixed(2)),
      if (budget != null) 'monthly_budget_aud': double.parse(budget.toStringAsFixed(2)),
      if (budget != null && budget > 0) 'used_pct': (spent / budget * 100).round(),
    });
  }
  final total = spend.values.fold(0.0, (x, y) => x + y);
  final isNow = month.year == now.year && month.month == now.month;
  return _json({
    'month': '${month.year}-${month.month.toString().padLeft(2, '0')}',
    if (isNow) 'note': 'Month in progress: day ${now.day}',
    'total_spending_aud': double.parse(total.toStringAsFixed(2)),
    'average_monthly_spending_aud': double.parse(s.avgMonthlySpend.toStringAsFixed(2)),
    'monthly_take_home_aud': double.parse(s.monthlyPay.toStringAsFixed(2)),
    'categories': rows,
  });
}

String _loanScenario(AppState s, Map<String, dynamic> a) {
  final l = s.p.loan;
  if (!l.enabled && _num(a, 'balance_inr') == null) {
    return 'No loan is set up. Ask the user to turn it on in Plan → Loan, or pass balance_inr.';
  }
  final balance = _num(a, 'balance_inr') ?? l.balanceInr;
  final rate = (_num(a, 'annual_rate_percent') ?? l.annualRate * 100) / 100;
  final monthlyAud = _num(a, 'monthly_aud') ?? l.plannedMonthlyAud;
  final extraAud = _num(a, 'extra_monthly_aud') ?? 0;
  final lump = _num(a, 'lump_sum_inr') ?? l.lumpSumInr;
  final lumpMonth = (_num(a, 'lump_sum_month') ?? l.lumpSumMonth.toDouble()).toInt();
  Map<String, dynamic> run(double monthly, double extra) {
    final r = simulatePayoff(
        balance: balance,
        annualRate: rate,
        monthlyPayment: monthly * s.audInr,
        extraMonthly: extra * s.audInr,
        lumpSum: lump,
        lumpSumMonth: lumpMonth);
    if (r.neverPaysOff || r.rows.isEmpty) {
      return {
        'pays_off': false,
        'note': 'The payment does not cover the monthly interest (${_inr(balance * rate / 12)}).'
      };
    }
    final now = DateTime.now();
    final end = DateTime(now.year, now.month + r.rows.length, 1);
    final interest = r.rows.fold(0.0, (x, y) => x + y.interest);
    return {
      'pays_off': true,
      'months': r.rows.length,
      'time': formatMonths(r.rows.length),
      'paid_off_by': '${end.year}-${end.month.toString().padLeft(2, '0')}',
      'total_interest_inr': interest.round(),
      'total_interest': _inr(interest),
    };
  }

  return _json({
    'inputs': {
      'balance': _inr(balance),
      'rate_percent': double.parse((rate * 100).toStringAsFixed(2)),
      'monthly_payment': '${_aud(monthlyAud)} (${_inr(monthlyAud * s.audInr)})',
      if (extraAud > 0) 'extra_each_month': _aud(extraAud),
      if (lump > 0) 'lump_sum': '${_inr(lump)} in month $lumpMonth',
      'fx': '1 AUD = ${s.audInr.toStringAsFixed(2)} INR',
    },
    'result': run(monthlyAud, extraAud),
    if (extraAud > 0) 'without_extra': run(monthlyAud, 0),
    'target_months_in_plan': l.targetMonths,
    'monthly_surplus_aud': double.parse(s.monthlySurplusAud.toStringAsFixed(2)),
  });
}

String _homeScenario(AppState s, Map<String, dynamic> a) {
  final h = s.p.home;
  final price = _num(a, 'price_inr') ?? h.priceInr;
  final months = (_num(a, 'months_to_buy') ?? h.monthsToBuy.toDouble()).toInt();
  final down = (_num(a, 'down_payment_percent') ?? h.downPct * 100) / 100;
  final saved = _num(a, 'saved_inr') ?? h.savedInr;
  final plan = planHome(
      price: price,
      downPct: down,
      costsPct: h.costsPct,
      monthsToBuy: math.max(1, months - s.monthsUntilSalary),
      savingsReturn: h.savingsReturn,
      currentSaved: saved,
      loanRate: h.loanRate,
      loanYears: h.loanYears);
  return _json({
    'goal': h.label,
    'enabled_in_plan': h.enabled,
    'price': _inr(plan.price),
    'down_payment': _inr(plan.downPayment),
    'stamp_duty_and_costs': _inr(plan.purchaseCosts),
    'cash_needed': _inr(plan.cashNeeded),
    'already_saved': _inr(saved),
    'months_to_buy': months,
    'save_each_month': '${_inr(plan.monthlySaving)} (${_aud(plan.monthlySaving / s.audInr)})',
    'home_loan': plan.loanAmount > 0
        ? '${_inr(plan.loanAmount)}, EMI ${_inr(plan.loanEmi)}/month over ${h.loanYears} years at ${(h.loanRate * 100).toStringAsFixed(2)}%'
        : 'none (buying outright)',
    'monthly_surplus_aud': double.parse(s.monthlySurplusAud.toStringAsFixed(2)),
  });
}

String _taxYear(AppState s, Map<String, dynamic> a) {
  final e = s.auEstimate();
  final diff = e.withheld - e.liability;
  return _json({
    'financial_year': '${e.fyStartYear}-${(e.fyStartYear + 1) % 100}',
    'salary_income': _aud(e.salaryIncome),
    'other_income': _aud(e.otherIncome),
    'deductions': _aud(e.deductions),
    'taxable_income': _aud(e.taxable),
    'tax_you_owe_for_year': _aud(e.liability),
    'medicare_levy': _aud(e.medicare),
    'tax_taken_from_pay': _aud(e.withheld),
    'likely_result': diff >= 0
        ? 'refund of about ${_aud(diff)}'
        : 'about ${_aud(-diff)} to pay',
    'based_on': e.fromEmployers
        ? 'payslips so far plus the rest of the year\'s pays'
        : 'estimate',
  });
}

String _takeHome(AppState s, Map<String, dynamic> a) {
  final annual = _num(a, 'annual_salary_aud');
  if (annual == null || annual <= 0) throw ToolError('annual_salary_aud is required');
  final withSuper = a['includes_super'] == true;
  final f = PayFrequency.values.firstWhere(
      (x) => x.name == (_str(a, 'frequency') ?? 'fortnightly'),
      orElse: () => PayFrequency.fortnightly);
  final per = estimatePerPay(annual, f, includesSuper: withSuper);
  final year = auTakeHome(annual,
      includesSuper: withSuper, medicareExempt: s.p.tax.medicareExempt);
  return _json({
    'per_pay': {
      'frequency': f.name,
      'gross': _aud(per.gross),
      'tax_taken_from_pay': _aud(per.tax),
      'in_hand': _aud(per.net),
      'employer_super': _aud(per.superAmt),
    },
    'per_year': {
      'taxable': _aud(year.taxable),
      'income_tax': _aud(year.incomeTax),
      'medicare': _aud(year.medicare),
      'take_home': _aud(year.net),
    },
    'note': s.p.tax.medicareExempt
        ? 'Medicare exempt: the levy is still taken from pay but comes back at tax time.'
        : '',
  });
}

String _paydayPlan(AppState s, Map<String, dynamic> a) {
  final period = _period(_str(a, 'period'), s.p.payPeriod);
  final k = period.fromMonthly(1) / s.p.payPeriod.fromMonthly(1);
  return _json({
    'per': period.unit,
    for (final e in s.paydayPlan.entries) e.key: _aud(e.value * k),
  });
}

// ------------------------------------------------------------- change tools

Account _account(AppState s, String? name) {
  final accs = s.p.accounts;
  if (name != null) {
    for (final a in accs) {
      if (a.name.toLowerCase() == name.toLowerCase()) return a;
    }
    for (final a in accs) {
      if (a.name.toLowerCase().contains(name.toLowerCase())) return a;
    }
    throw ToolError(
        'No account called "$name". Accounts: ${accs.map((a) => a.name).join(', ')}');
  }
  for (final a in accs) {
    if (a.kind == AccountKind.auBank) return a;
  }
  for (final a in accs) {
    if (a.currency == 'AUD') return a;
  }
  if (accs.isNotEmpty) return accs.first;
  throw ToolError('There are no accounts yet. Ask the user to add one in Settings → Accounts.');
}

Proposal _addTransaction(AppState s, Map<String, dynamic> a) {
  final amount = _num(a, 'amount');
  if (amount == null || amount == 0) throw ToolError('amount is required');
  final category = _category(_str(a, 'category'));
  final into = _str(a, 'direction') == 'in' || category == 'Income';
  final acc = _account(s, _str(a, 'account'));
  final date = _date(_str(a, 'date')) ?? DateTime.now();
  final desc = _str(a, 'description') ?? category;
  final signed = into ? amount.abs() : -amount.abs();
  return Proposal(
      '${into ? 'Add income' : 'Add spending'}: ${_exact(amount.abs(), acc.currency)} · $category · "$desc" · ${_ymd(date)} · ${acc.name}',
      (s) => s.p.txns.add(Txn(
          date: DateTime(date.year, date.month, date.day, 12),
          description: desc,
          amount: signed,
          accountId: acc.id,
          category: category,
          note: 'Added by the advisor')));
}

Proposal _setBudget(AppState s, Map<String, dynamic> a) {
  final category = _category(_str(a, 'category'));
  if (kNonSpending.contains(category)) {
    throw ToolError('$category is not spending, so it has no budget.');
  }
  final amount = _num(a, 'amount');
  if (amount == null || amount < 0) throw ToolError('amount is required');
  final period = _period(_str(a, 'period'), BudgetPeriod.monthly);
  final monthly = period.toMonthly(amount);
  return Proposal(
      amount == 0
          ? 'Remove the $category budget'
          : 'Set the $category budget to ${_exact(amount, 'AUD')} a ${period.unit}${period == BudgetPeriod.monthly ? '' : ' (${_aud(monthly)} a month)'}',
      (s) {
    if (amount == 0) {
      s.p.budgets.remove(category);
      s.p.budgetPeriods.remove(category);
    } else {
      s.p.budgets[category] = monthly;
      s.p.budgetPeriods[category] = period;
    }
  });
}

Proposal _setLivingCosts(AppState s, Map<String, dynamic> a) {
  final amount = _num(a, 'amount');
  if (amount == null || amount < 0) throw ToolError('amount is required');
  final period = _period(_str(a, 'period'), BudgetPeriod.monthly);
  return Proposal(
      'Set estimated living costs to ${_aud(amount)} a ${period.unit}',
      (s) {
    s.p.livingCostPeriod = period;
    s.p.monthlyExpenseEstimateAud = period.toMonthly(amount);
  });
}

Proposal _updateLoan(AppState s, Map<String, dynamic> a) {
  final balance = _num(a, 'balance_inr');
  final rate = _num(a, 'annual_rate_percent');
  final monthly = _num(a, 'monthly_aud');
  final target = _num(a, 'target_months');
  final parts = <String>[
    if (balance != null) 'balance ${_inr(balance)}',
    if (rate != null) 'interest ${rate.toStringAsFixed(2)}%',
    if (monthly != null) 'payment ${_aud(monthly)} a month',
    if (target != null) 'target ${target.round()} months',
  ];
  if (parts.isEmpty) throw ToolError('Give at least one value to change.');
  if (rate != null && (rate <= 0 || rate > 40)) {
    throw ToolError('annual_rate_percent looks wrong: give it as a percent, e.g. 10.5');
  }
  return Proposal('Update loan: ${parts.join(', ')}', (s) {
    final l = s.p.loan;
    l.enabled = true;
    if (balance != null) l.balanceInr = math.max(0.0, balance);
    if (rate != null) l.annualRate = rate / 100;
    if (monthly != null) l.plannedMonthlyAud = math.max(0.0, monthly);
    if (target != null) l.targetMonths = math.max(1, target.round());
    if (balance != null) s.syncLoanAccount();
  });
}

Proposal _setEmergencyFund(AppState s, Map<String, dynamic> a) {
  final amount = _num(a, 'amount_aud');
  if (amount == null || amount < 0) throw ToolError('amount_aud is required');
  return Proposal('Set the emergency fund held in Australia to ${_aud(amount)}',
      (s) => s.p.emergencyFundAud = amount);
}

// ------------------------------------------------------------------ registry

final List<BotTool> botTools = [
  BotTool.read(
      const ToolSpec(
          'find_transactions',
          'Search the user\'s recorded transactions. Money out is negative. Use for "what did I spend on X", "show my Uber trips", etc.',
          {
            'type': 'object',
            'properties': {
              'from': {'type': 'string', 'description': 'Start date YYYY-MM-DD'},
              'to': {'type': 'string', 'description': 'End date YYYY-MM-DD'},
              'category': _categoryEnum,
              'text': {'type': 'string', 'description': 'Words in the description or note'},
              'limit': {'type': 'integer', 'description': 'Rows to list, max 60'},
            },
          }),
      _findTransactions),
  BotTool.read(
      const ToolSpec(
          'spending_for_month',
          'Spending by category for one month against the user\'s budgets (monthly equivalents), plus average spending and take-home.',
          {
            'type': 'object',
            'properties': {
              'month': {'type': 'string', 'description': 'YYYY-MM; default this month'},
            },
          }),
      _spendingForMonth),
  BotTool.read(
      const ToolSpec(
          'loan_scenario',
          'Runs the app\'s loan payoff calculator. With no arguments it uses the plan in Plan → Loan; pass values to try a what-if (e.g. extra_monthly_aud).',
          {
            'type': 'object',
            'properties': {
              'balance_inr': {'type': 'number'},
              'annual_rate_percent': {'type': 'number', 'description': 'e.g. 11.75'},
              'monthly_aud': {'type': 'number', 'description': 'Monthly payment in AUD'},
              'extra_monthly_aud': {'type': 'number'},
              'lump_sum_inr': {'type': 'number'},
              'lump_sum_month': {'type': 'integer', 'description': 'Month number from now'},
            },
          }),
      _loanScenario),
  BotTool.read(
      const ToolSpec(
          'home_scenario',
          'Runs the app\'s home-buying planner (cash needed, monthly saving, home loan EMI). Pass values to try a what-if.',
          {
            'type': 'object',
            'properties': {
              'price_inr': {'type': 'number'},
              'months_to_buy': {'type': 'integer'},
              'down_payment_percent': {'type': 'number', 'description': '100 = buy outright'},
              'saved_inr': {'type': 'number'},
            },
          }),
      _homeScenario),
  BotTool.read(
      const ToolSpec(
          'tax_year_estimate',
          'Australian tax for this financial year from the user\'s jobs and payslips: tax owed, tax taken from pay, likely refund.',
          {'type': 'object', 'properties': {}}),
      _taxYear),
  BotTool.read(
      const ToolSpec(
          'take_home_for_salary',
          'Take-home pay for an annual Australian salary, per pay and per year, using the ATO tables. Use for job offers and pay rises.',
          {
            'type': 'object',
            'properties': {
              'annual_salary_aud': {'type': 'number'},
              'includes_super': {'type': 'boolean', 'description': 'Salary is a package including super'},
              'frequency': {
                'type': 'string',
                'enum': ['weekly', 'fortnightly', 'monthly']
              },
            },
            'required': ['annual_salary_aud'],
          }),
      _takeHome),
  BotTool.read(
      const ToolSpec(
          'payday_plan',
          'How each pay splits between living costs, loan, home savings, emergency fund and free money.',
          {
            'type': 'object',
            'properties': {'period': _periodEnum},
          }),
      _paydayPlan),
  BotTool.change(
      const ToolSpec(
          'add_transaction',
          'Propose recording a transaction. The user confirms it before it is saved.',
          {
            'type': 'object',
            'properties': {
              'amount': {'type': 'number', 'description': 'Positive amount in the account currency'},
              'direction': {
                'type': 'string',
                'enum': ['out', 'in'],
                'description': 'out = spending (default), in = money received'
              },
              'category': _categoryEnum,
              'description': {'type': 'string', 'description': 'e.g. "Coles"'},
              'date': {'type': 'string', 'description': 'YYYY-MM-DD; default today'},
              'account': {'type': 'string', 'description': 'Account name; default the main Australian bank account'},
            },
            'required': ['amount', 'category'],
          }),
      _addTransaction),
  BotTool.change(
      const ToolSpec(
          'set_budget',
          'Propose setting (or, with amount 0, removing) a category budget. The user confirms it before it is saved.',
          {
            'type': 'object',
            'properties': {
              'category': _categoryEnum,
              'amount': {'type': 'number', 'description': 'AUD'},
              'period': _periodEnum,
            },
            'required': ['category', 'amount'],
          }),
      _setBudget),
  BotTool.change(
      const ToolSpec(
          'set_living_costs',
          'Propose changing the estimated living costs used until enough transactions are recorded. The user confirms it.',
          {
            'type': 'object',
            'properties': {
              'amount': {'type': 'number', 'description': 'AUD'},
              'period': _periodEnum,
            },
            'required': ['amount'],
          }),
      _setLivingCosts),
  BotTool.change(
      const ToolSpec(
          'update_loan',
          'Propose changing the education loan in Plan → Loan. Only pass the values that change. The user confirms it.',
          {
            'type': 'object',
            'properties': {
              'balance_inr': {'type': 'number'},
              'annual_rate_percent': {'type': 'number', 'description': 'e.g. 10.5'},
              'monthly_aud': {'type': 'number', 'description': 'Planned payment each month in AUD'},
              'target_months': {'type': 'integer'},
            },
          }),
      _updateLoan),
  BotTool.change(
      const ToolSpec(
          'set_emergency_fund',
          'Propose updating how much emergency money the user holds in Australia. The user confirms it.',
          {
            'type': 'object',
            'properties': {'amount_aud': {'type': 'number'}},
            'required': ['amount_aud'],
          }),
      _setEmergencyFund),
];

BotTool? toolNamed(String name) {
  for (final t in botTools) {
    if (t.spec.name == name) return t;
  }
  return null;
}
