// Data models with JSON (de)serialisation.

import 'pay.dart' show exampleEmployer;

String newId() =>
    DateTime.now().microsecondsSinceEpoch.toRadixString(36) +
    (DateTime.now().hashCode & 0xffff).toRadixString(36);

double _d(dynamic v, [double fallback = 0]) =>
    v is num ? v.toDouble() : (double.tryParse('$v') ?? fallback);
int _i(dynamic v, [int fallback = 0]) =>
    v is num ? v.toInt() : (int.tryParse('$v') ?? fallback);

/// Average annual budgeting periods, not a calendar of actual pay dates.
enum BudgetPeriod {
  weekly('Weekly', 'week', 52),
  fortnightly('Fortnightly', 'fortnight', 26),
  monthly('Monthly', 'month', 12);

  const BudgetPeriod(this.label, this.unit, this.perYear);
  final String label;
  final String unit;
  final int perYear;

  double fromMonthly(double value) => value * 12 / perYear;
  double toMonthly(double value) => value * perYear / 12;

  static BudgetPeriod parse(dynamic value, BudgetPeriod fallback) =>
      values.firstWhere((p) => p.name == value, orElse: () => fallback);
}

enum AccountKind { auBank, nre, nro, loan, savings, other }

extension AccountKindX on AccountKind {
  String get label => switch (this) {
        AccountKind.auBank => 'Australian bank',
        AccountKind.nre => 'NRE (India)',
        AccountKind.nro => 'NRO (India)',
        AccountKind.loan => 'Loan',
        AccountKind.savings => 'Savings / FD',
        AccountKind.other => 'Other',
      };
}

class Account {
  String id;
  String name;
  AccountKind kind;
  String currency; // AUD / INR
  double openingBalance;

  Account({
    String? id,
    required this.name,
    required this.kind,
    required this.currency,
    this.openingBalance = 0,
  }) : id = id ?? newId();

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'kind': kind.name,
        'currency': currency,
        'openingBalance': openingBalance,
      };

  factory Account.fromJson(Map<String, dynamic> j) => Account(
        id: j['id'] as String?,
        name: (j['name'] ?? 'Account') as String,
        kind: AccountKind.values.firstWhere((k) => k.name == j['kind'],
            orElse: () => AccountKind.other),
        currency: (j['currency'] ?? 'AUD') as String,
        openingBalance: _d(j['openingBalance']),
      );
}

const List<String> kCategories = [
  'Income',
  'Rent',
  'Groceries',
  'Eating out',
  'Transport',
  'Utilities',
  'Phone & internet',
  'Health',
  'Shopping',
  'Entertainment',
  'Subscriptions',
  'Travel',
  'Education',
  'Remittance to India',
  'Loan repayment',
  'Savings / investment',
  'Fees & charges',
  'Other',
];

/// Categories that move money to goals rather than being "spending".
const Set<String> kNonSpending = {
  'Income',
  'Remittance to India',
  'Loan repayment',
  'Savings / investment',
};

class Txn {
  String id;
  DateTime date;
  String description;
  double amount; // negative = money out, positive = money in (account currency)
  String accountId;
  String category;
  String note;
  double? counterAmount; // e.g. INR received for an AUD remittance
  double? midRate; // live AUD->INR when recorded, to measure transfer cost

  Txn({
    String? id,
    required this.date,
    required this.description,
    required this.amount,
    required this.accountId,
    required this.category,
    this.note = '',
    this.counterAmount,
    this.midRate,
  }) : id = id ?? newId();

  String get dedupeKey =>
      '$accountId|${date.toIso8601String().substring(0, 10)}|${amount.toStringAsFixed(2)}|${description.trim().toLowerCase()}';

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date.toIso8601String(),
        'description': description,
        'amount': amount,
        'accountId': accountId,
        'category': category,
        'note': note,
        if (counterAmount != null) 'counterAmount': counterAmount,
        if (midRate != null) 'midRate': midRate,
      };

  factory Txn.fromJson(Map<String, dynamic> j) => Txn(
        id: j['id'] as String?,
        date: DateTime.tryParse('${j['date']}') ?? DateTime.now(),
        description: (j['description'] ?? '') as String,
        amount: _d(j['amount']),
        accountId: (j['accountId'] ?? '') as String,
        category: (j['category'] ?? 'Other') as String,
        note: (j['note'] ?? '') as String,
        counterAmount: j['counterAmount'] is num
            ? (j['counterAmount'] as num).toDouble()
            : null,
        midRate: j['midRate'] is num ? (j['midRate'] as num).toDouble() : null,
      );
}

class LoanGoal {
  bool enabled;
  String lender;
  double balanceInr;
  double annualRate; // e.g. 0.1175
  int targetMonths;
  double plannedMonthlyAud; // what the user can actually send each month
  double lumpSumInr;
  int lumpSumMonth;

  LoanGoal({
    this.enabled = false,
    this.lender = 'Credila (HDFC Credila)',
    this.balanceInr = 8600000,
    this.annualRate = 0.1175,
    this.targetMonths = 24,
    this.plannedMonthlyAud = 3000,
    this.lumpSumInr = 0,
    this.lumpSumMonth = 12,
  });

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'lender': lender,
        'balanceInr': balanceInr,
        'annualRate': annualRate,
        'targetMonths': targetMonths,
        'plannedMonthlyAud': plannedMonthlyAud,
        'lumpSumInr': lumpSumInr,
        'lumpSumMonth': lumpSumMonth,
      };

  factory LoanGoal.fromJson(Map<String, dynamic> j) => LoanGoal(
        enabled: j['enabled'] == true,
        lender: (j['lender'] ?? 'Lender') as String,
        balanceInr: _d(j['balanceInr'], 8600000),
        annualRate: _d(j['annualRate'], 0.1175),
        targetMonths: _i(j['targetMonths'], 24),
        plannedMonthlyAud: _d(j['plannedMonthlyAud'], 3000),
        lumpSumInr: _d(j['lumpSumInr']),
        lumpSumMonth: _i(j['lumpSumMonth'], 12),
      );
}

class HomeGoal {
  bool enabled;
  String label;
  double priceInr;
  double downPct; // 1.0 = buy outright
  double costsPct; // stamp duty + registration
  int monthsToBuy;
  double savingsReturn; // NRE FD rate
  double savedInr; // already saved towards it
  double loanRate; // NRI home loan
  int loanYears;

  HomeGoal({
    this.enabled = false,
    this.label = 'Home for parents',
    this.priceInr = 8000000,
    this.downPct = 0.20,
    this.costsPct = 0.07,
    this.monthsToBuy = 24,
    this.savingsReturn = 0.07,
    this.savedInr = 0,
    this.loanRate = 0.085,
    this.loanYears = 15,
  });

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'label': label,
        'priceInr': priceInr,
        'downPct': downPct,
        'costsPct': costsPct,
        'monthsToBuy': monthsToBuy,
        'savingsReturn': savingsReturn,
        'savedInr': savedInr,
        'loanRate': loanRate,
        'loanYears': loanYears,
      };

  factory HomeGoal.fromJson(Map<String, dynamic> j) => HomeGoal(
        enabled: j['enabled'] == true,
        label: (j['label'] ?? 'Home') as String,
        priceInr: _d(j['priceInr'], 8000000),
        downPct: _d(j['downPct'], 0.2),
        costsPct: _d(j['costsPct'], 0.07),
        monthsToBuy: _i(j['monthsToBuy'], 24),
        savingsReturn: _d(j['savingsReturn'], 0.07),
        savedInr: _d(j['savedInr']),
        loanRate: _d(j['loanRate'], 0.085),
        loanYears: _i(j['loanYears'], 15),
      );
}

/// Residency and tax inputs for both countries.
class TaxProfile {
  // Australia
  bool auTempResident; // temporary visa, not PR/citizen, spouse not PR/citizen
  bool medicareExempt; // holds a Medicare Entitlement Statement (no Medicare)
  double workExpensesAud; // actual work-related expenses for the year
  double auBankInterestAud; // interest from Australian accounts
  // India (non-resident)
  double nroInterestInr;
  double nreInterestInr; // exempt in India
  double rentInr; // rent received from Indian property
  double otherIndiaIncomeInr;
  double tdsInr; // TDS already deducted in India
  double eduLoanInterestInr; // interest paid on the education loan this tax year
  bool hasTrc; // TRC from ATO + Form 10F given to the bank
  Map<String, bool> checklist;

  TaxProfile({
    this.auTempResident = true,
    this.medicareExempt = false,
    this.workExpensesAud = 0,
    this.auBankInterestAud = 0,
    this.nroInterestInr = 0,
    this.nreInterestInr = 0,
    this.rentInr = 0,
    this.otherIndiaIncomeInr = 0,
    this.tdsInr = 0,
    this.eduLoanInterestInr = 0,
    this.hasTrc = false,
    Map<String, bool>? checklist,
  }) : checklist = checklist ?? {};

  Map<String, dynamic> toJson() => {
        'auTempResident': auTempResident,
        'medicareExempt': medicareExempt,
        'workExpensesAud': workExpensesAud,
        'auBankInterestAud': auBankInterestAud,
        'nroInterestInr': nroInterestInr,
        'nreInterestInr': nreInterestInr,
        'rentInr': rentInr,
        'otherIndiaIncomeInr': otherIndiaIncomeInr,
        'tdsInr': tdsInr,
        'eduLoanInterestInr': eduLoanInterestInr,
        'hasTrc': hasTrc,
        'checklist': checklist,
      };

  factory TaxProfile.fromJson(Map<String, dynamic> j) => TaxProfile(
        auTempResident: j['auTempResident'] != false,
        medicareExempt: j['medicareExempt'] == true,
        workExpensesAud: _d(j['workExpensesAud']),
        auBankInterestAud: _d(j['auBankInterestAud']),
        nroInterestInr: _d(j['nroInterestInr']),
        nreInterestInr: _d(j['nreInterestInr']),
        rentInr: _d(j['rentInr']),
        otherIndiaIncomeInr: _d(j['otherIndiaIncomeInr']),
        tdsInr: _d(j['tdsInr']),
        eduLoanInterestInr: _d(j['eduLoanInterestInr']),
        hasTrc: j['hasTrc'] == true,
        checklist: ((j['checklist'] ?? {}) as Map)
            .map((k, v) => MapEntry('$k', v == true)),
      );
}

// ------------------------------------------------------------- pay and super
enum PayFrequency { weekly, fortnightly, monthly }

extension PayFrequencyX on PayFrequency {
  String get label => switch (this) {
        PayFrequency.weekly => 'Weekly',
        PayFrequency.fortnightly => 'Fortnightly',
        PayFrequency.monthly => 'Monthly',
      };

  /// Number of pays in a year.
  double get perYear => switch (this) {
        PayFrequency.weekly => 52,
        PayFrequency.fortnightly => 26,
        PayFrequency.monthly => 12,
      };
}

/// A job, or another regular income such as a scholarship stipend. Mirrors an
/// employer on the ATO's income statements in myGov.
class Employer {
  String id;
  String name;
  String abn; // optional; matches payslips and the ATO income statement
  PayFrequency frequency;
  DateTime? payDate; // any known payday; the others follow from [frequency]
  DateTime? startDate; // first day of a job that starts later; null = started
  bool remind; // reminder to upload the payslip on payday
  bool active; // false = no longer working here (history is kept)
  bool taxFree; // e.g. a scholarship stipend: no tax, not taxable income
  bool claimsThreshold; // tax-free threshold claimed here (usually main job only)
  String superFund; // fund this employer pays super into (optional)
  // Usual amounts for one pay. Filled from the latest payslip; editable.
  double grossPerPay;
  double taxPerPay;
  double netPerPay;
  double superPerPay;
  // Year-to-date figures copied from myGov (ATO income statement).
  double atoGross;
  double atoTax;
  double atoSuper; // from myGov → ATO → Super, optional
  DateTime? atoAsOf;
  int atoFy; // FY start year the myGov figures belong to

  Employer({
    String? id,
    required this.name,
    this.abn = '',
    this.frequency = PayFrequency.fortnightly,
    this.payDate,
    this.startDate,
    this.remind = true,
    this.active = true,
    this.taxFree = false,
    this.claimsThreshold = true,
    this.superFund = '',
    this.grossPerPay = 0,
    this.taxPerPay = 0,
    this.netPerPay = 0,
    this.superPerPay = 0,
    this.atoGross = 0,
    this.atoTax = 0,
    this.atoSuper = 0,
    this.atoAsOf,
    this.atoFy = 0,
  }) : id = id ?? newId();

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'abn': abn,
        'frequency': frequency.name,
        'payDate': payDate?.toIso8601String(),
        'startDate': startDate?.toIso8601String(),
        'remind': remind,
        'active': active,
        'taxFree': taxFree,
        'claimsThreshold': claimsThreshold,
        'superFund': superFund,
        'grossPerPay': grossPerPay,
        'taxPerPay': taxPerPay,
        'netPerPay': netPerPay,
        'superPerPay': superPerPay,
        'atoGross': atoGross,
        'atoTax': atoTax,
        'atoSuper': atoSuper,
        'atoAsOf': atoAsOf?.toIso8601String(),
        'atoFy': atoFy,
      };

  factory Employer.fromJson(Map<String, dynamic> j) => Employer(
        id: j['id'] as String?,
        name: '${j['name'] ?? 'Employer'}',
        abn: '${j['abn'] ?? ''}',
        frequency: PayFrequency.values.firstWhere(
            (f) => f.name == j['frequency'],
            orElse: () => PayFrequency.fortnightly),
        payDate: j['payDate'] == null ? null : DateTime.tryParse('${j['payDate']}'),
        startDate:
            j['startDate'] == null ? null : DateTime.tryParse('${j['startDate']}'),
        remind: j['remind'] != false,
        active: j['active'] != false,
        taxFree: j['taxFree'] == true,
        claimsThreshold: j['claimsThreshold'] != false,
        superFund: '${j['superFund'] ?? ''}',
        grossPerPay: _d(j['grossPerPay']),
        taxPerPay: _d(j['taxPerPay']),
        netPerPay: _d(j['netPerPay']),
        superPerPay: _d(j['superPerPay']),
        atoGross: _d(j['atoGross']),
        atoTax: _d(j['atoTax']),
        atoSuper: _d(j['atoSuper']),
        atoAsOf: j['atoAsOf'] == null ? null : DateTime.tryParse('${j['atoAsOf']}'),
        atoFy: _i(j['atoFy']),
      );
}

/// One pay, read from a payslip (by the AI) or typed in.
class Payslip {
  String id;
  String employerId;
  DateTime payDate;
  DateTime? periodStart;
  DateTime? periodEnd;
  double gross; // taxable gross for this pay
  double tax; // PAYG tax withheld
  double net; // paid into your bank
  double superAmt; // employer super for this pay
  double taxFree; // tax-free allowances/reimbursements included in net
  double? ytdGross;
  double? ytdTax;
  double? ytdSuper;
  String fileName;
  bool verified; // every amount was found in the payslip file
  DateTime addedAt;

  Payslip({
    String? id,
    required this.employerId,
    required this.payDate,
    this.periodStart,
    this.periodEnd,
    this.gross = 0,
    this.tax = 0,
    this.net = 0,
    this.superAmt = 0,
    this.taxFree = 0,
    this.ytdGross,
    this.ytdTax,
    this.ytdSuper,
    this.fileName = '',
    this.verified = false,
    DateTime? addedAt,
  })  : id = id ?? newId(),
        addedAt = addedAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'id': id,
        'employerId': employerId,
        'payDate': payDate.toIso8601String(),
        'periodStart': periodStart?.toIso8601String(),
        'periodEnd': periodEnd?.toIso8601String(),
        'gross': gross,
        'tax': tax,
        'net': net,
        'superAmt': superAmt,
        'taxFree': taxFree,
        if (ytdGross != null) 'ytdGross': ytdGross,
        if (ytdTax != null) 'ytdTax': ytdTax,
        if (ytdSuper != null) 'ytdSuper': ytdSuper,
        'fileName': fileName,
        'verified': verified,
        'addedAt': addedAt.toIso8601String(),
      };

  factory Payslip.fromJson(Map<String, dynamic> j) {
    double? opt(dynamic v) => v is num ? v.toDouble() : null;
    return Payslip(
      id: j['id'] as String?,
      employerId: '${j['employerId'] ?? ''}',
      payDate: DateTime.tryParse('${j['payDate']}') ?? DateTime.now(),
      periodStart: j['periodStart'] == null ? null : DateTime.tryParse('${j['periodStart']}'),
      periodEnd: j['periodEnd'] == null ? null : DateTime.tryParse('${j['periodEnd']}'),
      gross: _d(j['gross']),
      tax: _d(j['tax']),
      net: _d(j['net']),
      superAmt: _d(j['superAmt']),
      taxFree: _d(j['taxFree']),
      ytdGross: opt(j['ytdGross']),
      ytdTax: opt(j['ytdTax']),
      ytdSuper: opt(j['ytdSuper']),
      fileName: '${j['fileName'] ?? ''}',
      verified: j['verified'] == true,
      addedAt: DateTime.tryParse('${j['addedAt']}'),
    );
  }
}

/// A super fund account and its balance (copied from the fund's app or myGov).
class SuperFund {
  String id;
  String name;
  double balance;
  DateTime? asOf;

  SuperFund({String? id, required this.name, this.balance = 0, this.asOf})
      : id = id ?? newId();

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'balance': balance,
        'asOf': asOf?.toIso8601String(),
      };

  factory SuperFund.fromJson(Map<String, dynamic> j) => SuperFund(
        id: j['id'] as String?,
        name: '${j['name'] ?? 'Super fund'}',
        balance: _d(j['balance']),
        asOf: j['asOf'] == null ? null : DateTime.tryParse('${j['asOf']}'),
      );
}

class Profile {
  String id;
  String name;
  double monthlyExpenseEstimateAud; // used until real transactions exist
  double emergencyFundAud; // cash buffer held in Australia
  BudgetPeriod payPeriod;
  BudgetPeriod livingCostPeriod;
  TaxProfile tax;
  Map<String, double> budgets; // category -> monthly AUD budget
  Map<String, BudgetPeriod> budgetPeriods;
  List<Account> accounts;
  List<Txn> txns;
  LoanGoal loan;
  HomeGoal home;
  List<Employer> employers;
  List<Payslip> payslips;
  List<SuperFund> superFunds;

  Profile({
    String? id,
    required this.name,
    this.monthlyExpenseEstimateAud = 2800,
    this.emergencyFundAud = 0,
    this.payPeriod = BudgetPeriod.fortnightly,
    this.livingCostPeriod = BudgetPeriod.monthly,
    TaxProfile? tax,
    Map<String, double>? budgets,
    Map<String, BudgetPeriod>? budgetPeriods,
    List<Account>? accounts,
    List<Txn>? txns,
    LoanGoal? loan,
    HomeGoal? home,
    List<Employer>? employers,
    List<Payslip>? payslips,
    List<SuperFund>? superFunds,
  })  : id = id ?? newId(),
        employers = employers ?? [],
        payslips = payslips ?? [],
        superFunds = superFunds ?? [],
        tax = tax ?? TaxProfile(),
        budgets = budgets ?? {},
        budgetPeriods = budgetPeriods ?? {},
        accounts = accounts ?? [],
        txns = txns ?? [],
        loan = loan ?? LoanGoal(),
        home = home ?? HomeGoal();

  Account? accountById(String id) {
    for (final a in accounts) {
      if (a.id == id) return a;
    }
    return null;
  }

  Employer? employerById(String id) {
    for (final e in employers) {
      if (e.id == id) return e;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'monthlyExpenseEstimateAud': monthlyExpenseEstimateAud,
        'emergencyFundAud': emergencyFundAud,
        'payPeriod': payPeriod.name,
        'livingCostPeriod': livingCostPeriod.name,
        'tax': tax.toJson(),
        'budgets': budgets,
        'budgetPeriods': budgetPeriods.map((k, v) => MapEntry(k, v.name)),
        'accounts': accounts.map((a) => a.toJson()).toList(),
        'txns': txns.map((t) => t.toJson()).toList(),
        'loan': loan.toJson(),
        'home': home.toJson(),
        'employers': employers.map((e) => e.toJson()).toList(),
        'payslips': payslips.map((e) => e.toJson()).toList(),
        'superFunds': superFunds.map((e) => e.toJson()).toList(),
      };

  factory Profile.fromJson(Map<String, dynamic> j) => Profile(
        id: j['id'] as String?,
        name: (j['name'] ?? 'Me') as String,
        monthlyExpenseEstimateAud: _d(j['monthlyExpenseEstimateAud'], 2800),
        emergencyFundAud: _d(j['emergencyFundAud']),
        payPeriod: BudgetPeriod.parse(j['payPeriod'], BudgetPeriod.fortnightly),
        livingCostPeriod: BudgetPeriod.parse(j['livingCostPeriod'], BudgetPeriod.monthly),
        tax: j['tax'] is Map
            ? TaxProfile.fromJson(Map<String, dynamic>.from(j['tax'] as Map))
            : TaxProfile(),
        budgets: ((j['budgets'] ?? {}) as Map)
            .map((k, v) => MapEntry('$k', _d(v))),
        budgetPeriods: ((j['budgetPeriods'] ?? {}) as Map).map(
            (k, v) => MapEntry('$k', BudgetPeriod.parse(v, BudgetPeriod.monthly))),
        accounts: ((j['accounts'] ?? []) as List)
            .map((e) => Account.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        txns: ((j['txns'] ?? []) as List)
            .map((e) => Txn.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        loan: j['loan'] is Map
            ? LoanGoal.fromJson(Map<String, dynamic>.from(j['loan'] as Map))
            : LoanGoal(),
        home: j['home'] is Map
            ? HomeGoal.fromJson(Map<String, dynamic>.from(j['home'] as Map))
            : HomeGoal(),
        employers: ((j['employers'] ?? []) as List)
            .map((e) => Employer.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        payslips: ((j['payslips'] ?? []) as List)
            .map((e) => Payslip.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        superFunds: ((j['superFunds'] ?? []) as List)
            .map((e) => SuperFund.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );

  /// Starter profile: graduate repaying an Indian education loan.
  factory Profile.loanStarter() {
    final au = Account(
        name: 'Everyday (AU)', kind: AccountKind.auBank, currency: 'AUD');
    final nro =
        Account(name: 'SBI NRO', kind: AccountKind.nro, currency: 'INR');
    final nre =
        Account(name: 'SBI NRE', kind: AccountKind.nre, currency: 'INR');
    final loanAcc = Account(
        name: 'Credila education loan',
        kind: AccountKind.loan,
        currency: 'INR',
        openingBalance: -8600000);
    return Profile(
      name: 'Loan payoff',
      employers: [
        exampleEmployer('Example employer', 85000, payDate: DateTime(2026, 12, 11)),
      ],
      monthlyExpenseEstimateAud: 2600,
      tax: TaxProfile(eduLoanInterestInr: 8600000 * 0.1175 * 0.9),
      accounts: [au, nre, nro, loanAcc],
      loan: LoanGoal(enabled: true),
      home: HomeGoal(enabled: false),
    );
  }

  /// Starter profile: saving to buy a home in India for parents.
  factory Profile.homeStarter() {
    return Profile(
      name: 'Tushar',
      employers: [
        exampleEmployer('New job (starts Feb)', 75000,
            payDate: DateTime(2027, 2, 12), startDate: DateTime(2027, 2, 1)),
      ],
      monthlyExpenseEstimateAud: 2400,
      accounts: [
        Account(name: 'Everyday (AU)', kind: AccountKind.auBank, currency: 'AUD'),
        Account(name: 'SBI NRE', kind: AccountKind.nre, currency: 'INR'),
        Account(name: 'SBI NRO', kind: AccountKind.nro, currency: 'INR'),
      ],
      loan: LoanGoal(enabled: false),
      home: HomeGoal(enabled: true),
    );
  }
}

/// A change the advisor proposed, shown as a card; saved only on Confirm.
class BotAction {
  final String tool;
  final Map<String, dynamic> args;
  final String summary;
  String status; // pending / done / cancelled / failed
  String? error;
  BotAction(this.tool, this.args, this.summary,
      {this.status = 'pending', this.error});

  Map<String, dynamic> toJson() => {
        'tool': tool,
        'args': args,
        'summary': summary,
        'status': status,
        if (error != null) 'error': error,
      };
  factory BotAction.fromJson(Map<String, dynamic> j) => BotAction(
        '${j['tool']}',
        j['args'] is Map ? Map<String, dynamic>.from(j['args'] as Map) : {},
        '${j['summary'] ?? ''}',
        status: '${j['status'] ?? 'pending'}',
        error: j['error'] as String?,
      );
}

class ChatMsg {
  final String role; // user / assistant
  final String text; // what the user sees
  final String? attachment; // label shown on the bubble, e.g. file name
  final String? context; // extra text sent to the AI (statement summary)
  final List<BotAction> actions; // changes proposed in this reply
  final List<String> used; // tools the advisor ran, e.g. "Loan calculator"
  final bool error; // the reply is an error message, not an answer
  const ChatMsg(this.role, this.text,
      {this.attachment,
      this.context,
      this.actions = const [],
      this.used = const [],
      this.error = false});

  /// What the AI receives for this message, including what became of any
  /// changes it proposed.
  String get forModel {
    var t = context == null || context!.isEmpty ? text : '$text\n\n$context';
    if (actions.isNotEmpty) {
      t += '\n\n[Proposed changes: ${actions.map((a) => '${a.summary} → ${a.status}').join('; ')}]';
    }
    return t;
  }

  ChatMsg withoutContext() => ChatMsg(role, text,
      attachment: attachment, actions: actions, used: used, error: error);

  Map<String, dynamic> toJson() => {
        'role': role,
        'text': text,
        if (attachment != null) 'attachment': attachment,
        if (context != null) 'context': context,
        if (actions.isNotEmpty) 'actions': actions.map((a) => a.toJson()).toList(),
        if (used.isNotEmpty) 'used': used,
        if (error) 'error': true,
      };
  factory ChatMsg.fromJson(Map<String, dynamic> j) => ChatMsg(
        '${j['role']}',
        '${j['text']}',
        attachment: j['attachment'] as String?,
        context: j['context'] as String?,
        actions: [
          for (final a in (j['actions'] as List? ?? const []))
            if (a is Map) BotAction.fromJson(Map<String, dynamic>.from(a))
        ],
        used: [for (final u in (j['used'] as List? ?? const [])) '$u'],
        error: j['error'] == true,
      );
}
