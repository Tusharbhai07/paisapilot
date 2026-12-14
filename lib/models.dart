// Data models with JSON (de)serialisation.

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
  // Actual figures from payslips / myGov income statement (this FY so far)
  double auYtdIncome; // gross taxable pay to date, all employers
  double auYtdWithheld; // PAYG tax withheld to date, all employers
  DateTime? auYtdAsOf;
  int auYtdFy; // FY start year the figures belong to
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
    this.auYtdIncome = 0,
    this.auYtdWithheld = 0,
    this.auYtdAsOf,
    this.auYtdFy = 0,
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
        'auYtdIncome': auYtdIncome,
        'auYtdWithheld': auYtdWithheld,
        'auYtdAsOf': auYtdAsOf?.toIso8601String(),
        'auYtdFy': auYtdFy,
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
        auYtdIncome: _d(j['auYtdIncome']),
        auYtdWithheld: _d(j['auYtdWithheld']),
        auYtdAsOf: j['auYtdAsOf'] == null
            ? null
            : DateTime.tryParse('${j['auYtdAsOf']}'),
        auYtdFy: _i(j['auYtdFy']),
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

class Profile {
  String id;
  String name;
  double grossSalaryAud;
  bool salaryIncludesSuper;
  double monthlyExpenseEstimateAud; // used until real transactions exist
  DateTime? salaryStart; // null = already earning
  double otherMonthlyIncomeAud; // tutoring/casual work (gross, taxed via PAYG)
  double emergencyFundAud; // cash buffer held in Australia
  double payslipMonthlyAud; // take-home from payslip per month; 0 = use estimate
  BudgetPeriod payPeriod;
  BudgetPeriod livingCostPeriod;
  TaxProfile tax;
  Map<String, double> budgets; // category -> monthly AUD budget
  Map<String, BudgetPeriod> budgetPeriods;
  List<Account> accounts;
  List<Txn> txns;
  LoanGoal loan;
  HomeGoal home;

  Profile({
    String? id,
    required this.name,
    this.grossSalaryAud = 0,
    this.salaryIncludesSuper = false,
    this.monthlyExpenseEstimateAud = 2800,
    this.salaryStart,
    this.otherMonthlyIncomeAud = 0,
    this.emergencyFundAud = 0,
    this.payslipMonthlyAud = 0,
    this.payPeriod = BudgetPeriod.fortnightly,
    this.livingCostPeriod = BudgetPeriod.monthly,
    TaxProfile? tax,
    Map<String, double>? budgets,
    Map<String, BudgetPeriod>? budgetPeriods,
    List<Account>? accounts,
    List<Txn>? txns,
    LoanGoal? loan,
    HomeGoal? home,
  })  : id = id ?? newId(),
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

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'grossSalaryAud': grossSalaryAud,
        'salaryIncludesSuper': salaryIncludesSuper,
        'monthlyExpenseEstimateAud': monthlyExpenseEstimateAud,
        'salaryStart': salaryStart?.toIso8601String(),
        'otherMonthlyIncomeAud': otherMonthlyIncomeAud,
        'emergencyFundAud': emergencyFundAud,
        'payslipMonthlyAud': payslipMonthlyAud,
        'payPeriod': payPeriod.name,
        'livingCostPeriod': livingCostPeriod.name,
        'tax': tax.toJson(),
        'budgets': budgets,
        'budgetPeriods': budgetPeriods.map((k, v) => MapEntry(k, v.name)),
        'accounts': accounts.map((a) => a.toJson()).toList(),
        'txns': txns.map((t) => t.toJson()).toList(),
        'loan': loan.toJson(),
        'home': home.toJson(),
      };

  factory Profile.fromJson(Map<String, dynamic> j) => Profile(
        id: j['id'] as String?,
        name: (j['name'] ?? 'Me') as String,
        grossSalaryAud: _d(j['grossSalaryAud']),
        salaryIncludesSuper: j['salaryIncludesSuper'] == true,
        monthlyExpenseEstimateAud: _d(j['monthlyExpenseEstimateAud'], 2800),
        salaryStart: j['salaryStart'] == null
            ? null
            : DateTime.tryParse('${j['salaryStart']}'),
        otherMonthlyIncomeAud: _d(j['otherMonthlyIncomeAud']),
        emergencyFundAud: _d(j['emergencyFundAud']),
        payslipMonthlyAud: _d(j['payslipMonthlyAud']),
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
      grossSalaryAud: 85000,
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
      grossSalaryAud: 0,
      monthlyExpenseEstimateAud: 2400,
      salaryStart: DateTime(2027, 2, 1),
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

class ChatMsg {
  final String role; // user / assistant
  final String text; // what the user sees
  final String? attachment; // label shown on the bubble, e.g. file name
  final String? context; // extra text sent to the AI (statement summary)
  const ChatMsg(this.role, this.text, {this.attachment, this.context});

  /// What the AI receives for this message.
  String get forModel =>
      context == null || context!.isEmpty ? text : '$text\n\n$context';

  ChatMsg withoutContext() => ChatMsg(role, text, attachment: attachment);

  Map<String, dynamic> toJson() => {
        'role': role,
        'text': text,
        if (attachment != null) 'attachment': attachment,
        if (context != null) 'context': context,
      };
  factory ChatMsg.fromJson(Map<String, dynamic> j) => ChatMsg(
        '${j['role']}',
        '${j['text']}',
        attachment: j['attachment'] as String?,
        context: j['context'] as String?,
      );
}
