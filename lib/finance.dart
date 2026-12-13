// Pure-Dart finance engine. No Flutter imports, so it is easy to unit test.
import 'dart:math' as math;

import 'rules.dart';

// ---------------------------------------------------------------------------
// Australian resident income tax (excludes offsets such as LITO).
// ---------------------------------------------------------------------------

class TaxBracket {
  final double from; // exclusive lower bound
  final double to; // inclusive upper bound (double.infinity for top)
  final double rate;
  const TaxBracket(this.from, this.to, this.rate);
}

/// Returns resident brackets for the financial year that starts in [fyStartYear]
/// (e.g. 2026 for FY 2026-27).
List<TaxBracket> auBrackets(int fyStartYear) {
  final t = activeRules.auFor(fyStartYear);
  final out = <TaxBracket>[];
  double prev = 0;
  for (int i = 0; i < t.rates.length; i++) {
    final upTo = i < t.thresholds.length ? t.thresholds[i] : double.infinity;
    out.add(TaxBracket(prev, upTo, t.rates[i]));
    prev = upTo;
  }
  return out;
}

int fyStartYearFor(DateTime d) => d.month >= 7 ? d.year : d.year - 1;

class TakeHome {
  final double taxable;
  final double incomeTax;
  final double medicare;
  final double net;
  const TakeHome(this.taxable, this.incomeTax, this.medicare, this.net);
  double get monthlyNet => net / 12;
  double get fortnightlyNet => net / 26;
}

/// Gross tax on [taxable] for the financial year starting [fyStartYear].
double auGrossTax(double taxable, int fyStartYear) {
  double tax = 0;
  for (final b in auBrackets(fyStartYear)) {
    if (taxable > b.from) {
      tax += (math.min(taxable, b.to) - b.from) * b.rate;
    }
  }
  return tax;
}

/// One tax band's share of the bill: (from, to, rate, income in band, tax).
typedef TaxBand = (double, double, double, double, double);

/// How [taxable] is split across the brackets for the FY starting [fy].
List<TaxBand> auBandBreakdown(double taxable, int fy) {
  final out = <TaxBand>[];
  for (final b in auBrackets(fy)) {
    if (taxable <= b.from) break;
    final inBand = math.min(taxable, b.to) - b.from;
    out.add((b.from, b.to, b.rate, inBand, inBand * b.rate));
  }
  return out;
}

/// Low income tax offset.
double auLito(double taxable) {
  final r = activeRules;
  if (taxable <= r.litoT1) return r.litoMax;
  if (taxable <= r.litoT2) return r.litoMax - (taxable - r.litoT1) * r.litoR1;
  final mid = r.litoMax - (r.litoT2 - r.litoT1) * r.litoR1;
  return math.max(0.0, mid - (taxable - r.litoT2) * r.litoR2);
}

double get superDivisor => 1 + activeRules.superRate;

/// [gross] is annual base salary in AUD. If [includesSuper] is true the figure
/// is a total package and the 12% Superannuation Guarantee is stripped out.
TakeHome auTakeHome(double gross,
    {bool includesSuper = false,
    DateTime? on,
    bool medicareExempt = false}) {
  final base = includesSuper ? gross / superDivisor : gross;
  final fy = fyStartYearFor(on ?? DateTime.now());
  final tax = math.max(0.0, auGrossTax(base, fy) - auLito(base));
  final medicare = medicareExempt ? 0.0 : base * activeRules.medicareRate;
  return TakeHome(base, tax, medicare, base - tax - medicare);
}

class AuYearEstimate {
  final int fyStartYear;
  final double salaryIncome; // salary actually earned this FY
  final double otherIncome; // tutoring, AU bank interest, etc.
  final double foreignIncome; // Indian interest/rent counted in AU (non-temp residents)
  final double deductions;
  final double taxable;
  final double grossTax;
  final double lito;
  final double medicare;
  final double foreignTaxOffset;
  final double liability;
  final double withheld; // PAYG withheld by employers (actual + projected)
  final bool usesActual; // built from payslip / myGov year-to-date figures
  final bool fromEmployers; // pay so far + each job's paydays left
  final double ytdIncome;
  final double ytdWithheld;
  const AuYearEstimate({
    required this.fyStartYear,
    required this.salaryIncome,
    required this.otherIncome,
    required this.foreignIncome,
    required this.deductions,
    required this.taxable,
    required this.grossTax,
    required this.lito,
    required this.medicare,
    required this.foreignTaxOffset,
    required this.liability,
    required this.withheld,
    this.usesActual = false,
    this.fromEmployers = false,
    this.ytdIncome = 0,
    this.ytdWithheld = 0,
  });
  double get refund => withheld - liability; // negative = you owe
}

/// Full-year Australian estimate. Salary is pro-rated for the months worked in
/// the FY (part-year workers are over-withheld because PAYG assumes a full
/// year, which usually produces a refund).
AuYearEstimate auYearEstimate({
  required int fyStartYear,
  required double annualSalary, // base, excl. super
  required double monthsWorkedInFy,
  required double otherTaxedIncome, // already PAYG-withheld (e.g. tutoring)
  required double otherUntaxedIncome, // e.g. AU bank interest
  required double foreignIncomeAud,
  required double foreignTaxPaidAud,
  required double workExpenses,
  required bool medicareExempt,
  // Actual year-to-date figures from payslips / myGov. When given, the
  // estimate = actual so far + projection for the rest of the FY.
  double? ytdTaxedIncome,
  double? ytdWithheld,
  double remainingSalaryMonths = 0,
  double remainingMonths = 0,
  // Rest-of-year pay and withholding worked out from each employer's usual
  // pay and paydays left. When given, replaces the salary-based projection.
  double? projectedTaxedIncome,
  double? projectedWithheld,
}) {
  final fromEmployers = projectedTaxedIncome != null;
  final useActual =
      fromEmployers || (ytdTaxedIncome != null && ytdTaxedIncome > 0);
  final salaryMonths = fromEmployers
      ? 0.0
      : useActual
          ? remainingSalaryMonths.clamp(0, 12).toDouble()
          : monthsWorkedInFy.clamp(0, 12).toDouble();
  final salary = annualSalary * salaryMonths / 12;
  final double otherPortion = fromEmployers
      ? (projectedTaxedIncome ?? 0.0)
      : useActual
          ? otherTaxedIncome / 12 * remainingMonths.clamp(0, 12)
          : otherTaxedIncome;
  final taxedOther = (useActual ? (ytdTaxedIncome ?? 0.0) : 0.0) + otherPortion;
  // Standard $1,000 work deduction from 2026-27 unless actual is higher.
  final standard = fyStartYear >= activeRules.standardDeductionFromFy
      ? activeRules.standardDeduction
      : 0.0;
  final hasWorkIncome = salary + taxedOther > 0;
  final deductions =
      hasWorkIncome ? math.max(workExpenses, standard) : workExpenses;
  final taxable = math.max(
      0.0,
      salary +
          taxedOther +
          otherUntaxedIncome +
          foreignIncomeAud -
          deductions);
  final gross = auGrossTax(taxable, fyStartYear);
  final lito = math.min(auLito(taxable), gross);
  final medicare = medicareExempt ? 0.0 : taxable * activeRules.medicareRate;
  // Foreign income tax offset: up to $1,000 can be claimed without working out
  // the limit; above that it is capped at the Australian tax on that income
  // (approximated with the marginal rate).
  double marginal = 0;
  for (final b in auBrackets(fyStartYear)) {
    if (taxable > b.from) marginal = b.rate;
  }
  final fitoLimit = foreignIncomeAud > 0
      ? math.max(1000.0, foreignIncomeAud * marginal)
      : 0.0;
  final fito = math.min(foreignTaxPaidAud, fitoLimit);
  final liability = math.max(0.0, gross - lito - fito) + medicare;

  // PAYG withholding: employers withhold as if the pay rate continued all
  // year (and include Medicare unless a variation is lodged).
  double withheld = useActual ? (ytdWithheld ?? 0.0) : 0.0;
  if (fromEmployers) {
    withheld += projectedWithheld ?? 0.0;
  } else if (annualSalary > 0 && salaryMonths > 0) {
    final full = auTakeHome(annualSalary,
        on: DateTime(fyStartYear, 7, 1), medicareExempt: false);
    withheld += (full.incomeTax + full.medicare) * salaryMonths / 12;
  }
  if (!fromEmployers && otherPortion > 0) {
    if (annualSalary > 0 && salaryMonths > 0) {
      // Second job: withheld without the tax-free threshold (approximation).
      withheld += otherPortion * 0.17;
    } else {
      // Only job: withheld with the tax-free threshold.
      final only = auTakeHome(otherTaxedIncome,
          on: DateTime(fyStartYear, 7, 1), medicareExempt: false);
      withheld += (only.incomeTax + only.medicare) *
          (useActual ? remainingMonths.clamp(0, 12) / 12 : 1);
    }
  }
  return AuYearEstimate(
    fyStartYear: fyStartYear,
    salaryIncome: salary,
    otherIncome: taxedOther + otherUntaxedIncome,
    foreignIncome: foreignIncomeAud,
    deductions: deductions,
    taxable: taxable,
    grossTax: gross,
    lito: lito,
    medicare: medicare,
    foreignTaxOffset: fito,
    liability: liability,
    withheld: withheld,
    usesActual: useActual,
    fromEmployers: fromEmployers,
    ytdIncome: useActual ? (ytdTaxedIncome ?? 0.0) : 0.0,
    ytdWithheld: useActual ? (ytdWithheld ?? 0.0) : 0.0,
  );
}

/// Fractional months between [from] and the end of the FY starting [fy].
double monthsLeftInFy(int fy, DateTime from) {
  final end = DateTime(fy + 1, 7, 1);
  if (!from.isBefore(end)) return 0;
  final start = DateTime(fy, 7, 1);
  final f = from.isBefore(start) ? start : from;
  return end.difference(f).inDays / 365 * 12;
}

// ---------------------------------------------------------------------------
// India (non-resident individual), tax year 2026-27 under the Income-tax Act
// 2025. Slabs unchanged from FY 2025-26. NRIs do not get the rebate that makes
// income up to ₹12L tax-free for residents.
// ---------------------------------------------------------------------------

enum IndiaRegime { newRegime, oldRegime }

double indiaSlabTax(double income, IndiaRegime r) {
  final slabs =
      r == IndiaRegime.newRegime ? activeRules.indiaNew : activeRules.indiaOld;
  double tax = 0, prev = 0;
  for (int i = 0; i < slabs.rates.length; i++) {
    final upTo =
        i < slabs.thresholds.length ? slabs.thresholds[i] : double.infinity;
    if (income > prev) tax += (math.min(income, upTo) - prev) * slabs.rates[i];
    prev = upTo;
  }
  return tax * (1 + activeRules.cess); // health & education cess
}

/// Income up to which no tax is payable for a non-resident.
double indiaBasicExemption(IndiaRegime r) => (r == IndiaRegime.newRegime
        ? activeRules.indiaNew
        : activeRules.indiaOld)
    .thresholds
    .first;

class IndiaTaxResult {
  final IndiaRegime regime;
  final double grossIncome; // excl. exempt NRE interest
  final double deductions;
  final double taxableIncome;
  final double liability;
  final bool dtaaApplied;
  final double tds;
  final double exemptNreInterest;
  final double basicExemption;
  const IndiaTaxResult({
    required this.regime,
    required this.grossIncome,
    required this.deductions,
    required this.taxableIncome,
    required this.liability,
    required this.dtaaApplied,
    required this.tds,
    required this.exemptNreInterest,
    required this.basicExemption,
  });
  double get refund => tds - liability; // negative = tax due
  bool get mustFile => grossIncome > basicExemption || tds > 0;
}

IndiaTaxResult _indiaFor(
  IndiaRegime regime, {
  required double nroInterest,
  required double rentReceived,
  required double otherIncome,
  required double eduLoanInterest,
  required double tds,
  required double nreInterest,
  required bool hasTrc,
}) {
  final rentNet = rentReceived * (1 - activeRules.rentStandardDeduction);
  final gross = nroInterest + rentNet + otherIncome;
  final ded = regime == IndiaRegime.oldRegime
      ? math.min(eduLoanInterest, gross)
      : 0.0;
  final taxable = math.max(0.0, gross - ded);
  double tax = indiaSlabTax(taxable, regime);
  bool dtaa = false;
  if (hasTrc && nroInterest > 0) {
    // India-Australia DTAA Article 11: interest taxed at max 15% of gross.
    final rest = math.max(0.0, taxable - nroInterest);
    final alt =
        nroInterest * activeRules.dtaaInterestRate + indiaSlabTax(rest, regime);
    if (alt < tax) {
      tax = alt;
      dtaa = true;
    }
  }
  return IndiaTaxResult(
    regime: regime,
    grossIncome: gross,
    deductions: ded,
    taxableIncome: taxable,
    liability: tax,
    dtaaApplied: dtaa,
    tds: tds,
    exemptNreInterest: nreInterest,
    basicExemption: indiaBasicExemption(regime),
  );
}

/// Returns (new regime, old regime, better one).
(IndiaTaxResult, IndiaTaxResult, IndiaTaxResult) indiaTaxCompare({
  required double nroInterest,
  required double rentReceived,
  required double otherIncome,
  required double eduLoanInterest,
  required double tds,
  required double nreInterest,
  required bool hasTrc,
}) {
  IndiaTaxResult f(IndiaRegime r) => _indiaFor(r,
      nroInterest: nroInterest,
      rentReceived: rentReceived,
      otherIncome: otherIncome,
      eduLoanInterest: eduLoanInterest,
      tds: tds,
      nreInterest: nreInterest,
      hasTrc: hasTrc);
  final n = f(IndiaRegime.newRegime);
  final o = f(IndiaRegime.oldRegime);
  return (n, o, o.liability < n.liability ? o : n);
}

// ---------------------------------------------------------------------------
// Tax calendar
// ---------------------------------------------------------------------------

class Deadline {
  final DateTime date;
  final String country; // AU / IN
  final String title;
  final String detail;
  const Deadline(this.date, this.country, this.title, this.detail);
  int daysFrom(DateTime now) =>
      DateTime(date.year, date.month, date.day)
          .difference(DateTime(now.year, now.month, now.day))
          .inDays;
}

DateTime _nextBusinessDay(DateTime d) {
  var x = d;
  while (x.weekday == DateTime.saturday || x.weekday == DateTime.sunday) {
    x = x.add(const Duration(days: 1));
  }
  return x;
}

/// Upcoming deadlines over the next ~12 months, from the active rules.
List<Deadline> upcomingDeadlines(DateTime now,
    {bool indiaAdvanceTax = false, bool medicareExempt = false}) {
  final out = <Deadline>[];
  final today = DateTime(now.year, now.month, now.day);
  for (final y in [now.year - 1, now.year, now.year + 1]) {
    // y = calendar year in which the AU FY / Indian tax year ends.
    final label = '${y - 1}-${y.toString().substring(2)}';
    for (final r in activeRules.deadlines) {
      if (r.when == 'medicareExempt' && !medicareExempt) continue;
      if (r.when == 'advanceTax' && !indiaAdvanceTax) continue;
      var date = DateTime(y + r.yearOffset, r.month, r.day);
      if (r.rollWeekend) date = _nextBusinessDay(date);
      String fill(String t) =>
          t.replaceAll('{auFy}', label).replaceAll('{inTy}', label);
      out.add(Deadline(date, r.country, fill(r.title), fill(r.detail)));
    }
  }
  final horizon = today.add(const Duration(days: 370));
  final list = out
      .where((d) => !d.date.isBefore(today) && d.date.isBefore(horizon))
      .toList()
    ..sort((a, b) => a.date.compareTo(b.date));
  return list;
}

/// Months of salary in the FY that starts [fyStartYear], given a start date.
double monthsWorkedInFy(int fyStartYear, DateTime? salaryStart) {
  final fyStart = DateTime(fyStartYear, 7, 1);
  final fyEnd = DateTime(fyStartYear + 1, 7, 1);
  if (salaryStart == null || !salaryStart.isAfter(fyStart)) return 12;
  if (!salaryStart.isBefore(fyEnd)) return 0;
  final days = fyEnd.difference(salaryStart).inDays;
  return days / 365 * 12;
}

// ---------------------------------------------------------------------------
// Loans
// ---------------------------------------------------------------------------

/// Standard reducing-balance EMI.
double emi(double principal, double annualRate, int months) {
  if (months <= 0) return principal;
  final r = annualRate / 12;
  if (r == 0) return principal / months;
  return principal * r / (1 - math.pow(1 + r, -months));
}

class AmortRow {
  final int month;
  final double payment;
  final double interest;
  final double principal;
  final double balance;
  const AmortRow(
      this.month, this.payment, this.interest, this.principal, this.balance);
}

class PayoffResult {
  final List<AmortRow> rows;
  final bool neverPaysOff; // payment does not cover interest
  const PayoffResult(this.rows, this.neverPaysOff);
  int get months => rows.length;
  double get totalInterest => rows.fold(0.0, (s, r) => s + r.interest);
  double get totalPaid => rows.fold(0.0, (s, r) => s + r.payment);
}

/// Simulates paying [monthlyPayment] (+ optional [extraMonthly]) each month,
/// with an optional one-off [lumpSum] at [lumpSumMonth].
PayoffResult simulatePayoff({
  required double balance,
  required double annualRate,
  required double monthlyPayment,
  double extraMonthly = 0,
  double lumpSum = 0,
  int lumpSumMonth = 0,
  int maxMonths = 600,
}) {
  final r = annualRate / 12;
  final rows = <AmortRow>[];
  double bal = balance;
  final pay = monthlyPayment + extraMonthly;
  if (pay <= bal * r && lumpSum <= 0) {
    return const PayoffResult([], true);
  }
  for (int m = 1; m <= maxMonths && bal > 0.005; m++) {
    final interest = bal * r;
    double p = pay;
    if (lumpSum > 0 && m == lumpSumMonth) p += lumpSum;
    if (p > bal + interest) p = bal + interest;
    final principal = p - interest;
    bal -= principal;
    rows.add(AmortRow(m, p, interest, principal, bal < 0 ? 0.0 : bal));
  }
  return PayoffResult(rows, bal > 0.005);
}

// ---------------------------------------------------------------------------
// Savings
// ---------------------------------------------------------------------------

/// Monthly deposit needed to reach [target] in [months] given [currentSaved]
/// and an annual return of [annualReturn] compounded monthly.
double monthlySavingNeeded(
    double target, int months, double annualReturn, double currentSaved) {
  if (months <= 0) return math.max(0.0, target - currentSaved);
  final r = annualReturn / 12;
  final growth = math.pow(1 + r, months).toDouble();
  final fvCurrent = currentSaved * growth;
  final remaining = target - fvCurrent;
  if (remaining <= 0) return 0;
  if (r == 0) return remaining / months;
  return remaining * r / (growth - 1);
}

/// Balance path of a savings plan (month 0..months).
List<double> savingsPath(
    double monthly, int months, double annualReturn, double currentSaved) {
  final r = annualReturn / 12;
  final out = <double>[currentSaved];
  double bal = currentSaved;
  for (int m = 1; m <= months; m++) {
    bal = bal * (1 + r) + monthly;
    out.add(bal);
  }
  return out;
}

class HomePlan {
  final double price;
  final double downPayment;
  final double purchaseCosts; // stamp duty + registration + misc
  final double cashNeeded; // downPayment + purchaseCosts
  final double loanAmount;
  final double loanEmi;
  final double monthlySaving;
  const HomePlan({
    required this.price,
    required this.downPayment,
    required this.purchaseCosts,
    required this.cashNeeded,
    required this.loanAmount,
    required this.loanEmi,
    required this.monthlySaving,
  });
}

HomePlan planHome({
  required double price,
  required double downPct, // 0..1 (1 = buy outright)
  required double costsPct, // stamp duty + registration as fraction of price
  required int monthsToBuy,
  required double savingsReturn,
  required double currentSaved,
  required double loanRate,
  required int loanYears,
}) {
  final down = price * downPct;
  final costs = price * costsPct;
  final cash = down + costs;
  final loan = math.max(0.0, price - down);
  return HomePlan(
    price: price,
    downPayment: down,
    purchaseCosts: costs,
    cashNeeded: cash,
    loanAmount: loan,
    loanEmi: loan > 0 ? emi(loan, loanRate, loanYears * 12) : 0,
    monthlySaving:
        monthlySavingNeeded(cash, monthsToBuy, savingsReturn, currentSaved),
  );
}

// ---------------------------------------------------------------------------
// Formatting
// ---------------------------------------------------------------------------

String _group3(String digits) {
  final b = StringBuffer();
  for (int i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) b.write(',');
    b.write(digits[i]);
  }
  return b.toString();
}

/// Indian grouping: 86,00,000
String _groupIndian(String digits) {
  if (digits.length <= 3) return digits;
  final last3 = digits.substring(digits.length - 3);
  String rest = digits.substring(0, digits.length - 3);
  final parts = <String>[];
  while (rest.length > 2) {
    parts.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) parts.insert(0, rest);
  return '${parts.join(',')},$last3';
}

String formatMoney(double v, String currency, {bool compact = false}) {
  final neg = v < 0;
  final a = v.abs();
  String body;
  if (currency == 'INR') {
    if (compact && a >= 10000000) {
      body = '₹${(a / 10000000).toStringAsFixed(2)} Cr';
    } else if (compact && a >= 100000) {
      body = '₹${(a / 100000).toStringAsFixed(1)}L';
    } else {
      body = '₹${_groupIndian(a.round().toString())}';
    }
  } else {
    final sym = currency == 'AUD' ? 'A\$' : '$currency ';
    if (compact && a >= 1000000) {
      body = '$sym${(a / 1000000).toStringAsFixed(2)}M';
    } else if (compact && a >= 10000) {
      body = '$sym${(a / 1000).toStringAsFixed(1)}k';
    } else {
      body = '$sym${_group3(a.round().toString())}';
    }
  }
  return neg ? '-$body' : body;
}

String formatMonths(int m) {
  if (m <= 0) return '0 months';
  final y = m ~/ 12;
  final r = m % 12;
  if (y == 0) return '$r months';
  if (r == 0) return y == 1 ? '1 year' : '$y years';
  return '${y}y ${r}m';
}
