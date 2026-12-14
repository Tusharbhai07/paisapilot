// Employers, payslips and super: pure calculations (no Flutter), unit-tested
// in test/pay_test.dart.
import 'dart:convert';
import 'dart:math' as math;

import 'finance.dart';
import 'models.dart';
import 'rules.dart';

// ------------------------------------------------------------------- dates
DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

DateTime addDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);

/// Whole days from [a] to [b] (ignores time of day and daylight saving).
int daysBetween(DateTime a, DateTime b) => DateTime.utc(b.year, b.month, b.day)
    .difference(DateTime.utc(a.year, a.month, a.day))
    .inDays;

bool sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

bool inFy(DateTime d, int fy) =>
    !d.isBefore(DateTime(fy, 7, 1)) && d.isBefore(DateTime(fy + 1, 7, 1));

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// "28 Nov", or "28 Nov 2025" when not in [now]'s year.
String shortDate(DateTime d, [DateTime? now]) {
  final y = (now ?? DateTime.now()).year;
  return d.year == y
      ? '${d.day} ${_months[d.month - 1]}'
      : '${d.day} ${_months[d.month - 1]} ${d.year}';
}

/// "Fri 26 Dec".
String dayDate(DateTime d) =>
    '${_weekdays[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}';

int _daysInMonth(int y, int m) => DateTime(y, m + 1, 0).day;

/// The monthly payday [k] months after [anchor], on the same day of the month
/// (or the month's last day when it is shorter).
DateTime _monthlyPayday(DateTime anchor, int k) {
  final total = anchor.year * 12 + (anchor.month - 1) + k;
  final y = total ~/ 12;
  final m = total % 12 + 1;
  return DateTime(y, m, math.min(anchor.day, _daysInMonth(y, m)));
}

/// Paydays on or after [from] and before [to], counting [f] from [anchor].
List<DateTime> paydaysFrom(
    DateTime? anchor, PayFrequency f, DateTime from, DateTime to) {
  if (anchor == null) return const [];
  final a = dateOnly(anchor);
  final start = dateOnly(from);
  final out = <DateTime>[];
  if (f == PayFrequency.monthly) {
    var k = (start.year * 12 + start.month) - (a.year * 12 + a.month) - 1;
    for (var guard = 0; guard < 600; guard++, k++) {
      final d = _monthlyPayday(a, k);
      if (!d.isBefore(to)) break;
      if (!d.isBefore(start)) out.add(d);
    }
    return out;
  }
  final step = f == PayFrequency.weekly ? 7 : 14;
  var k = (daysBetween(a, start) / step).ceil();
  for (var guard = 0; guard < 2000; guard++, k++) {
    final d = DateTime(a.year, a.month, a.day + k * step);
    if (!d.isBefore(to)) break;
    if (!d.isBefore(start)) out.add(d);
  }
  return out;
}

/// Paydays of [e] on or after [from] and before [to], never before the job
/// starts. Empty without a pay date.
List<DateTime> paydaysBetween(Employer e, DateTime from, DateTime to) {
  final start = e.startDate;
  final f = start != null && start.isAfter(from) ? start : from;
  return paydaysFrom(e.payDate, e.frequency, f, to);
}

/// False for a job that starts later (an accepted offer).
bool hasStarted(Employer e, DateTime now) =>
    e.startDate == null || !dateOnly(e.startDate!).isAfter(dateOnly(now));

/// Next payday of [e] from today (today included).
DateTime? nextPayday(Employer e, DateTime now) {
  final d = paydaysBetween(e, now, addDays(dateOnly(now), 40));
  return d.isEmpty ? null : d.first;
}

/// How far a real payday may sit from the schedule (public holidays, weekends).
int payTolerance(PayFrequency f) => switch (f) {
      PayFrequency.weekly => 2,
      PayFrequency.fortnightly => 4,
      PayFrequency.monthly => 5,
    };

// ---------------------------------------------------------------- per pay
class PerPay {
  final double gross, tax, net, superAmt;
  const PerPay(this.gross, this.tax, this.net, this.superAmt);
}

double _median(List<double> v) {
  final s = [...v]..sort();
  return s[s.length ~/ 2];
}

/// One usual pay: the amounts saved on [e], else the median of its last three
/// payslips.
PerPay perPay(Employer e, List<Payslip> all) {
  var g = e.grossPerPay, t = e.taxPerPay, n = e.netPerPay, s = e.superPerPay;
  if (g <= 0 && n <= 0) {
    final slips = all.where((x) => x.employerId == e.id).toList()
      ..sort((a, b) => b.payDate.compareTo(a.payDate));
    final recent = slips.take(3).toList();
    if (recent.isNotEmpty) {
      g = _median([for (final x in recent) x.gross]);
      t = _median([for (final x in recent) x.tax]);
      n = _median([for (final x in recent) x.net]);
      s = _median([for (final x in recent) x.superAmt]);
    }
  }
  if (e.taxFree) t = 0;
  if (n <= 0 && g > 0) n = g - t;
  return PerPay(g, t, n, s);
}

double _cents(double v) => (v * 100).round() / 100;

/// PAYG tax an employer should withhold from one pay of [gross], the way
/// the ATO's withholding tables work: the pay is annualised, taxed at this
/// year's rates (with LITO and the Medicare levy) and spread back over the
/// pays, rounded to whole dollars.
///
/// [threshold]: the tax-free threshold is claimed at this job. Usually only
/// the main job claims it; a second job then withholds from the first dollar
/// as if the threshold were used up elsewhere, and without LITO.
double expectedWithholding(double gross, PayFrequency f,
    {bool threshold = true, bool medicareExempt = false, DateTime? on}) {
  if (gross <= 0) return 0;
  final fy = fyStartYearFor(on ?? DateTime.now());
  final annual = gross * f.perYear;
  double tax;
  if (threshold) {
    tax = math.max(0.0, auGrossTax(annual, fy) - auLito(annual));
  } else {
    final tf = auBrackets(fy).first.to; // the tax-free threshold
    tax = auGrossTax(annual + tf, fy) - auGrossTax(tf, fy);
  }
  if (!medicareExempt) tax += annual * activeRules.medicareRate;
  return (tax / f.perYear).roundToDouble();
}

/// True when [tax] withheld from one pay is far from what the tables give
/// ([expected]): more than 10% (and at least A$20) either way.
bool taxLooksWrong(double tax, double expected) =>
    (tax - expected).abs() > math.max(20.0, expected * 0.10);

/// One pay worked out from an annual salary, for a job with no payslip yet.
/// [includesSuper]: the salary is a package that includes super.
PerPay estimatePerPay(double annual, PayFrequency f,
    {bool includesSuper = false,
    bool medicareExempt = false,
    bool threshold = true}) {
  if (annual <= 0) return const PerPay(0, 0, 0, 0);
  final base = includesSuper ? annual / superDivisor : annual;
  final n = f.perYear;
  final gross = _cents(base / n);
  final tax = expectedWithholding(gross, f,
      threshold: threshold, medicareExempt: medicareExempt);
  return PerPay(gross, tax, _cents(gross - tax),
      _cents(base * activeRules.superRate / n));
}

/// An employer for the example profiles, paid fortnightly, with its usual
/// pay estimated from [annual]. Reminders off: it isn't a real job.
Employer exampleEmployer(String name, double annual,
    {DateTime? payDate, DateTime? startDate}) {
  final u = estimatePerPay(annual, PayFrequency.fortnightly);
  return Employer(
    name: name,
    frequency: PayFrequency.fortnightly,
    payDate: payDate,
    startDate: startDate,
    remind: false,
    grossPerPay: u.gross,
    taxPerPay: u.tax,
    netPerPay: u.net,
    superPerPay: u.superAmt,
  );
}

/// Copies the usual pay from [e]'s recent payslips (median of the last three,
/// so one bonus or back pay doesn't skew it).
void updateUsualPay(Employer e, List<Payslip> all) {
  final slips = all.where((x) => x.employerId == e.id).toList()
    ..sort((a, b) => b.payDate.compareTo(a.payDate));
  if (slips.isEmpty) return;
  final recent = slips.take(3).toList();
  e
    ..grossPerPay = _median([for (final x in recent) x.gross])
    ..taxPerPay = _median([for (final x in recent) x.tax])
    ..netPerPay = _median([for (final x in recent) x.net])
    ..superPerPay = _median([for (final x in recent) x.superAmt]);
  e.payDate ??= dateOnly(slips.first.payDate);
}

// ------------------------------------------------------------ year so far
/// One employer's financial year: what is known so far and a projection for
/// the paydays left before 30 June.
class EmployerYear {
  final Employer employer;
  final int fy;
  final List<Payslip> slips; // this FY, oldest first
  final double gross;
  final double tax;
  final double superPaid;
  final bool superKnown; // payslips or myGov showed super
  final double net; // in hand, including tax-free allowances
  final double taxFreeAllowances; // tax-free amounts inside payslips
  final DateTime? asOf;
  final String source; // 'payslips', 'myGov' or 'none'
  final double paysLeft;
  final PerPay usual;

  const EmployerYear({
    required this.employer,
    required this.fy,
    required this.slips,
    required this.gross,
    required this.tax,
    required this.superPaid,
    required this.superKnown,
    required this.net,
    required this.taxFreeAllowances,
    required this.asOf,
    required this.source,
    required this.paysLeft,
    required this.usual,
  });

  double get projGross => usual.gross * paysLeft;
  double get projTax => usual.tax * paysLeft;
  double get projNet => usual.net * paysLeft;
  double get projSuper => usual.superAmt * paysLeft;
  bool get hasData => gross > 0 || projGross > 0 || projNet > 0;

  /// Super the employer should have paid on the pay so far (super guarantee
  /// rate × gross; overtime doesn't attract it, so treat as a guide).
  double get expectedSuper =>
      employer.taxFree ? 0.0 : gross * activeRules.superRate;
}

EmployerYear employerYear(Employer e, List<Payslip> all, int fy, DateTime now) {
  final slips = all
      .where((x) => x.employerId == e.id && inFy(x.payDate, fy))
      .toList()
    ..sort((a, b) => a.payDate.compareTo(b.payDate));
  double sg = 0, st = 0, ss = 0, sn = 0, sf = 0;
  for (final x in slips) {
    sg += x.gross;
    st += x.tax;
    ss += x.superAmt;
    sn += x.net;
    sf += x.taxFree;
  }
  // Payslip totals. The latest payslip's year-to-date line also covers any
  // payslips that weren't uploaded.
  double pg = sg, pt = st, ps = ss, pn = sn;
  DateTime? pAsOf;
  var superKnown = slips.any((x) => x.superAmt > 0 || (x.ytdSuper ?? 0) > 0);
  if (slips.isNotEmpty) {
    final last = slips.last;
    pAsOf = dateOnly(last.payDate);
    final ytdG = last.ytdGross ?? 0;
    if (ytdG > sg + 0.5) {
      final extraTax = math.max(0.0, (last.ytdTax ?? st) - st);
      pg = ytdG;
      pt = st + extraTax;
      pn = sn + (ytdG - sg) - extraTax;
    } else if ((last.ytdTax ?? 0) > st + 0.5) {
      pt = last.ytdTax!;
    }
    if ((last.ytdSuper ?? 0) > ss) ps = last.ytdSuper!;
  }

  // myGov figures win when they are newer than the latest payslip.
  final hasAto = e.atoFy == fy && (e.atoGross > 0 || e.atoTax > 0);
  final atoAsOf = dateOnly(e.atoAsOf ?? now);
  final useAto = hasAto && (pAsOf == null || atoAsOf.isAfter(pAsOf));

  double gross, tax, sup, net;
  DateTime? asOf;
  String source;
  if (useAto) {
    gross = e.atoGross;
    tax = e.taxFree ? 0.0 : e.atoTax;
    sup = e.atoSuper > 0 ? e.atoSuper : ps;
    superKnown = superKnown || e.atoSuper > 0;
    net = math.max(0.0, pn + (e.atoGross - pg) - (tax - pt));
    asOf = atoAsOf;
    source = 'myGov';
  } else if (slips.isNotEmpty) {
    gross = pg;
    tax = e.taxFree ? 0.0 : pt;
    sup = ps;
    net = pn;
    asOf = pAsOf;
    source = 'payslips';
  } else {
    gross = tax = sup = net = 0.0;
    asOf = null;
    source = 'none';
  }

  // Paydays left this FY, from the day after the figures (or from today, or
  // 1 July for a future year, when there are none yet).
  final fyStart = DateTime(fy, 7, 1);
  final fyEnd = DateTime(fy + 1, 7, 1);
  final today = dateOnly(now);
  var from = asOf != null
      ? addDays(asOf, 1)
      : (today.isAfter(fyStart) ? today : fyStart);
  if (e.startDate != null && e.startDate!.isAfter(from)) {
    from = dateOnly(e.startDate!);
  }
  double paysLeft = 0;
  if (e.active && from.isBefore(fyEnd)) {
    paysLeft = e.payDate != null
        ? paydaysBetween(e, from, fyEnd).length.toDouble()
        : daysBetween(from, fyEnd) * e.frequency.perYear / 365;
  }
  return EmployerYear(
    employer: e,
    fy: fy,
    slips: slips,
    gross: gross,
    tax: tax,
    superPaid: sup,
    superKnown: superKnown,
    net: net,
    taxFreeAllowances: sf,
    asOf: asOf,
    source: source,
    paysLeft: paysLeft,
    usual: perPay(e, all),
  );
}

/// Every employer's year, with totals. Taxable totals leave out tax-free
/// income (e.g. a scholarship stipend); "in hand" includes it.
class PayYear {
  final int fy;
  final List<EmployerYear> jobs;
  const PayYear(this.fy, this.jobs);

  Iterable<EmployerYear> get taxed => jobs.where((j) => !j.employer.taxFree);
  Iterable<EmployerYear> get untaxed => jobs.where((j) => j.employer.taxFree);

  double _sum(Iterable<EmployerYear> js, double Function(EmployerYear) f) =>
      js.fold(0.0, (s, j) => s + f(j));

  double get gross => _sum(taxed, (j) => j.gross);
  double get tax => _sum(taxed, (j) => j.tax);
  double get superPaid => _sum(taxed, (j) => j.superPaid);
  double get net => _sum(jobs, (j) => j.net);
  double get projGross => _sum(taxed, (j) => j.projGross);
  double get projTax => _sum(taxed, (j) => j.projTax);
  double get projNet => _sum(jobs, (j) => j.projNet);
  double get projSuper => _sum(taxed, (j) => j.projSuper);

  /// Tax-free income so far: tax-free jobs plus tax-free allowances in pay.
  double get taxFreeIncome =>
      _sum(untaxed, (j) => j.gross) + _sum(taxed, (j) => j.taxFreeAllowances);

  /// True when the employers can replace the salary-based tax estimate.
  bool get hasData => taxed.any((j) => j.hasData);

  DateTime? get asOf {
    DateTime? out;
    for (final j in taxed) {
      if (j.asOf != null && (out == null || j.asOf!.isAfter(out))) out = j.asOf;
    }
    return out;
  }
}

PayYear payYear(Profile p, int fy, DateTime now) =>
    PayYear(fy, [for (final e in p.employers) employerYear(e, p.payslips, fy, now)]);

/// Usual monthly pay from current jobs: (gross, in hand). Tax-free income
/// counts in both. With [now], only jobs that have started by then.
(double, double) monthlyFromEmployers(Profile p, {DateTime? now}) {
  double g = 0, n = 0;
  for (final e in p.employers) {
    if (!e.active) continue;
    if (now != null && !hasStarted(e, now)) continue;
    final u = perPay(e, p.payslips);
    g += u.gross * e.frequency.perYear / 12;
    n += u.net * e.frequency.perYear / 12;
  }
  return (g, n);
}

/// Taxable pay for a full year at the usual pay of current jobs (all of
/// them, including ones that start later).
double yearlyTaxedGross(Profile p) {
  double g = 0;
  for (final e in p.employers) {
    if (!e.active || e.taxFree) continue;
    g += perPay(e, p.payslips).gross * e.frequency.perYear;
  }
  return g;
}

/// The first day of pay when no job has started yet (null once one has).
DateTime? firstPayStart(Profile p, DateTime now) {
  if (monthlyFromEmployers(p, now: now).$2 > 0) return null;
  DateTime? first;
  for (final e in p.employers) {
    if (!e.active || hasStarted(e, now)) continue;
    if (perPay(e, p.payslips).net <= 0) continue;
    if (first == null || e.startDate!.isBefore(first)) first = e.startDate;
  }
  return first;
}

/// Older versions took pay as a typed-in annual salary (plus other monthly
/// income and year-to-date figures). Turns those into employers once, so
/// nothing is lost. [j] is the saved profile. Returns true if it added any.
bool migrateLegacyPay(Profile p, Map<String, dynamic> j) {
  if (p.employers.isNotEmpty) return false;
  double d(dynamic v) => v is num ? v.toDouble() : 0.0;
  final salary = d(j['grossSalaryAud']);
  final other = d(j['otherMonthlyIncomeAud']);
  if (salary <= 0 && other <= 0) return false;
  final exempt = p.tax.medicareExempt;
  if (salary > 0) {
    const f = PayFrequency.fortnightly;
    final u = estimatePerPay(salary, f,
        includesSuper: j['salaryIncludesSuper'] == true, medicareExempt: exempt);
    final payslip = d(j['payslipMonthlyAud']); // typed-in take-home per month
    final net = payslip > 0 ? _cents(payslip * 12 / f.perYear) : u.net;
    final start = DateTime.tryParse('${j['salaryStart']}');
    final e = Employer(
      name: 'My employer',
      frequency: f,
      startDate: start == null ? null : dateOnly(start),
      grossPerPay: u.gross,
      taxPerPay: payslip > 0 ? math.max(0.0, _cents(u.gross - net)) : u.tax,
      netPerPay: net,
      superPerPay: u.superAmt,
    );
    final t = j['tax'];
    if (t is Map) {
      final fy = t['auYtdFy'];
      if (fy is num && fy.toInt() > 0 && d(t['auYtdIncome']) > 0) {
        e
          ..atoFy = fy.toInt()
          ..atoGross = d(t['auYtdIncome'])
          ..atoTax = d(t['auYtdWithheld'])
          ..atoAsOf = DateTime.tryParse('${t['auYtdAsOf']}');
      }
    }
    p.employers.add(e);
  }
  if (other > 0) {
    // A second job usually doesn't claim the tax-free threshold.
    final tax = expectedWithholding(other, PayFrequency.monthly,
        threshold: salary <= 0, medicareExempt: exempt);
    p.employers.add(Employer(
      name: 'Other work (tutoring, casual)',
      frequency: PayFrequency.monthly,
      claimsThreshold: salary <= 0,
      grossPerPay: other,
      taxPerPay: tax,
      netPerPay: _cents(other - tax),
    ));
  }
  return true;
}

/// Payslip totals of [e] up to [date] this FY: (gross, tax), or null.
(double, double)? payslipTotalsAt(
    Employer e, List<Payslip> all, int fy, DateTime date) {
  final slips = all
      .where((x) =>
          x.employerId == e.id && inFy(x.payDate, fy) && !x.payDate.isAfter(date))
      .toList()
    ..sort((a, b) => a.payDate.compareTo(b.payDate));
  if (slips.isEmpty) return null;
  double g = 0, t = 0;
  for (final x in slips) {
    g += x.gross;
    t += x.tax;
  }
  final last = slips.last;
  if ((last.ytdGross ?? 0) > g) g = last.ytdGross!;
  if ((last.ytdTax ?? 0) > t) t = last.ytdTax!;
  return (g, t);
}

// ---------------------------------------------------------------- checks
class PayIssue {
  final String employerId;
  final String message;
  final DateTime? date;
  const PayIssue(this.employerId, this.message, [this.date]);
}

/// Pays that look missing this FY: scheduled paydays (from the first payslip
/// to yesterday) with no payslip near them, and year-to-date totals that jump
/// by more than one pay.
List<PayIssue> payIssues(Profile p, int fy, DateTime now) {
  final out = <PayIssue>[];
  final today = dateOnly(now);
  for (final e in p.employers) {
    final slips = p.payslips
        .where((x) => x.employerId == e.id && inFy(x.payDate, fy))
        .toList()
      ..sort((a, b) => a.payDate.compareTo(b.payDate));
    if (slips.isEmpty) continue;
    final tol = payTolerance(e.frequency);
    final missing = <DateTime>[];
    // The latest payslip's date is a real payday: count the schedule from it.
    final end = e.active ? today : addDays(dateOnly(slips.last.payDate), 1);
    for (final d in paydaysFrom(
        slips.last.payDate, e.frequency, slips.first.payDate, end)) {
      if (!slips.any((x) => daysBetween(x.payDate, d).abs() <= tol)) {
        missing.add(d);
        out.add(PayIssue(
            e.id,
            d.isAfter(slips.last.payDate)
                ? '${e.name}: no payslip yet for the pay on ${shortDate(d, now)}'
                : '${e.name}: no payslip for the pay around ${shortDate(d, now)}',
            d));
      }
    }
    for (var i = 1; i < slips.length; i++) {
      final a = slips[i - 1], b = slips[i];
      if (a.ytdGross == null || b.ytdGross == null) continue;
      if (missing.any((d) => d.isAfter(a.payDate) && d.isBefore(b.payDate))) {
        continue; // already reported above
      }
      final step = b.ytdGross! - a.ytdGross!;
      if (step > b.gross + 1) {
        out.add(PayIssue(
            e.id,
            '${e.name}: year-to-date pay rises by ${formatMoney(step, 'AUD')} from ${shortDate(a.payDate, now)} to ${shortDate(b.payDate, now)}, but that payslip shows ${formatMoney(b.gross, 'AUD')}. A payslip in between may be missing (or it was back pay).',
            b.payDate));
      } else if (step < b.gross - 1) {
        out.add(PayIssue(
            e.id,
            '${e.name}: the year-to-date total on the ${shortDate(b.payDate, now)} payslip doesn\'t add up with the one before. Check both.',
            b.payDate));
      }
    }
  }
  out.sort((x, y) => (x.date ?? today).compareTo(y.date ?? today));
  return out;
}

/// Paydays in the last three days (today included) of jobs with reminders on
/// that have no payslip yet.
List<(Employer, DateTime)> paydaysAwaitingPayslip(Profile p, DateTime now) {
  final today = dateOnly(now);
  final out = <(Employer, DateTime)>[];
  for (final e in p.employers) {
    if (!e.active || !e.remind) continue;
    for (final d in paydaysBetween(e, addDays(today, -3), addDays(today, 1))) {
      final has = p.payslips.any((x) =>
          x.employerId == e.id &&
          daysBetween(x.payDate, d).abs() <= payTolerance(e.frequency));
      if (!has) out.add((e, d));
    }
  }
  out.sort((a, b) => b.$2.compareTo(a.$2));
  return out;
}

// --------------------------------------------------- reading payslips (AI)
enum DraftStatus { ok, check, duplicate, error }

/// A payslip read from a file, waiting for the user to confirm it.
class PayslipDraft {
  String fileName;
  String employerName;
  String abn;
  DateTime? payDate;
  DateTime? periodStart;
  DateTime? periodEnd;
  double gross;
  double tax;
  double net;
  double superAmt;
  double taxFree;
  double? ytdGross;
  double? ytdTax;
  double? ytdSuper;
  String sourceText; // text the AI read; '' for photos and scans
  String? error; // the file couldn't be read

  // Set by [reviewDrafts].
  String? employerId; // matched employer; null = a new one is added
  bool duplicate = false;
  bool verified = false;
  bool blocked = false; // can't be saved as it is
  bool? choice; // the user's include/skip choice, overriding the default
  final List<String> problems = [];
  final List<String> notes = [];

  PayslipDraft({
    required this.fileName,
    this.employerName = '',
    this.abn = '',
    this.payDate,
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
    this.sourceText = '',
    this.error,
  });

  DraftStatus get status => error != null
      ? DraftStatus.error
      : duplicate
          ? DraftStatus.duplicate
          : (problems.isNotEmpty || blocked)
              ? DraftStatus.check
              : DraftStatus.ok;

  bool get include => error == null && !blocked && (choice ?? !duplicate);
}

double? _num(dynamic v) {
  if (v is num) return v.toDouble();
  if (v is String) {
    var t = v.replaceAll(RegExp(r'[^0-9.\-()]'), '');
    final neg = t.startsWith('(') && t.endsWith(')');
    t = t.replaceAll(RegExp(r'[()]'), '');
    final d = double.tryParse(t);
    return d == null ? null : (neg ? -d : d);
  }
  return null;
}

/// Reads "2026-12-12", "12/12/2026", "12.12.26" or "12 Dec 2026".
DateTime? parseLooseDate(dynamic v) {
  if (v is! String) return null;
  final s = v.trim();
  if (s.isEmpty || s.toLowerCase() == 'null') return null;
  final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(s);
  if (iso != null) {
    return DateTime(int.parse(iso.group(1)!), int.parse(iso.group(2)!),
        int.parse(iso.group(3)!));
  }
  final dmy = RegExp(r'^(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{2,4})$').firstMatch(s);
  if (dmy != null) {
    var y = int.parse(dmy.group(3)!);
    if (y < 100) y += 2000;
    return DateTime(y, int.parse(dmy.group(2)!), int.parse(dmy.group(1)!));
  }
  final named = RegExp(r'^(\d{1,2})\s+([A-Za-z]{3})[A-Za-z]*\.?,?\s+(\d{4})$')
      .firstMatch(s);
  if (named != null) {
    final m = _months.indexWhere(
            (x) => x.toLowerCase() == named.group(2)!.toLowerCase()) +
        1;
    if (m > 0) {
      return DateTime(
          int.parse(named.group(3)!), m, int.parse(named.group(1)!));
    }
  }
  return null;
}

/// Turns the AI's reply into drafts. Accepts {"payslips":[...]}, a bare list
/// or a single object, with or without ``` fences around it.
List<PayslipDraft> parsePayslipJson(
    String reply, String fileName, String sourceText) {
  final body = reply.trim();
  final start = body.indexOf(RegExp(r'[\[{]'));
  if (start < 0) throw const FormatException('The AI reply had no JSON in it.');
  final end = body.lastIndexOf(body[start] == '{' ? '}' : ']');
  if (end <= start) throw const FormatException('The AI reply was cut short.');
  final decoded = jsonDecode(body.substring(start, end + 1));
  List items;
  if (decoded is List) {
    items = decoded;
  } else if (decoded is Map && decoded['payslips'] is List) {
    items = decoded['payslips'] as List;
  } else if (decoded is Map && decoded.containsKey('gross')) {
    items = [decoded];
  } else {
    items = const [];
  }
  final out = <PayslipDraft>[];
  for (final raw in items) {
    if (raw is! Map) continue;
    final m = raw;
    out.add(PayslipDraft(
      fileName: fileName,
      employerName: '${m['employer'] ?? ''}'.trim() == 'null'
          ? ''
          : '${m['employer'] ?? ''}'.trim(),
      abn: (m['abn'] == null ? '' : '${m['abn']}').replaceAll(RegExp(r'\D'), ''),
      payDate: parseLooseDate(m['pay_date']),
      periodStart: parseLooseDate(m['period_start']),
      periodEnd: parseLooseDate(m['period_end']),
      gross: _num(m['gross']) ?? 0,
      tax: (_num(m['tax']) ?? 0).abs(),
      net: _num(m['net']) ?? 0,
      superAmt: (_num(m['super']) ?? 0).abs(),
      taxFree: (_num(m['tax_free']) ?? 0).abs(),
      ytdGross: _num(m['ytd_gross']),
      ytdTax: _num(m['ytd_tax'])?.abs(),
      ytdSuper: _num(m['ytd_super'])?.abs(),
      sourceText: sourceText,
    ));
  }
  return out;
}

String _normName(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'\b(pty|ltd|limited|proprietary|inc|the|co)\b'), ' ')
    .replaceAll(RegExp(r'[^a-z0-9]'), '');

String _abnDigits(String s) => s.replaceAll(RegExp(r'\D'), '');

/// The employer a payslip belongs to: same ABN, else the same or a
/// containing name.
Employer? matchEmployer(List<Employer> list, String name, String abn) {
  final a = _abnDigits(abn);
  if (a.length == 11) {
    for (final e in list) {
      if (_abnDigits(e.abn) == a) return e;
    }
  }
  final n = _normName(name);
  if (n.isEmpty) return null;
  for (final e in list) {
    if (_normName(e.name) == n) return e;
  }
  for (final e in list) {
    final m = _normName(e.name);
    if (m.length >= 4 && n.length >= 4 && (n.contains(m) || m.contains(n))) {
      return e;
    }
  }
  return null;
}

/// Every amount written in [text], in cents.
Set<int> amountsInText(String text) {
  final out = <int>{};
  for (final m in RegExp(r'\d{1,3}(?:,\d{3})+(?:\.\d{1,2})?|\d+(?:\.\d{1,2})?')
      .allMatches(text)) {
    final v = double.tryParse(m.group(0)!.replaceAll(',', ''));
    if (v != null) out.add((v * 100).round());
  }
  return out;
}

bool _isDuplicateOf(Payslip s, PayslipDraft d) {
  final pd = d.payDate;
  if (pd == null) return false;
  if (sameDay(s.payDate, pd)) return true;
  if (s.periodStart != null &&
      s.periodEnd != null &&
      d.periodStart != null &&
      d.periodEnd != null &&
      sameDay(s.periodStart!, d.periodStart!) &&
      sameDay(s.periodEnd!, d.periodEnd!)) {
    return true;
  }
  return daysBetween(s.payDate, pd).abs() <= 3 &&
      (s.gross - d.gross).abs() < 0.01 &&
      (s.net - d.net).abs() < 0.01;
}

/// Checks drafts against each other and against saved payslips: duplicates,
/// missing fields, amounts that aren't in the file, impossible numbers.
void reviewDrafts(Profile p, List<PayslipDraft> drafts, DateTime now) {
  final seen = <String, PayslipDraft>{};
  for (final d in drafts) {
    d
      ..problems.clear()
      ..notes.clear()
      ..duplicate = false
      ..verified = false
      ..blocked = false
      ..employerId = null;
    if (d.error != null) continue;
    final e = matchEmployer(p.employers, d.employerName, d.abn);
    d.employerId = e?.id;
    if (e == null) {
      d.notes.add(d.employerName.isEmpty
          ? 'Employer name not found: choose one before adding'
          : 'New employer: ${d.employerName}');
      if (d.employerName.isEmpty) d.blocked = true;
    }
    if (d.payDate == null) {
      d.problems.add('No pay date found');
      d.blocked = true;
    }
    if (d.gross <= 0 && d.net <= 0) {
      d.problems.add('No pay amounts found');
      d.blocked = true;
    }
    if (d.gross > 0 && d.tax > d.gross) d.problems.add('Tax is more than gross pay');
    if (d.gross > 0 && d.net > d.gross + d.taxFree + 1) {
      d.problems.add('Net pay is more than gross pay');
    }
    if (d.payDate != null && d.payDate!.isAfter(addDays(dateOnly(now), 7))) {
      d.problems.add('Pay date is in the future');
    }
    if (d.gross > 0 && !(e?.taxFree ?? false)) {
      final f = e?.frequency ?? guessFrequency([d]);
      final threshold = e?.claimsThreshold ?? true;
      final want = expectedWithholding(d.gross, f,
          threshold: threshold,
          medicareExempt: p.tax.medicareExempt,
          on: d.payDate);
      if (taxLooksWrong(d.tax, want)) {
        d.notes.add(
            'Tax ${formatMoney(d.tax, 'AUD')} is unusual: the ATO tables give about ${formatMoney(want, 'AUD')} on ${formatMoney(d.gross, 'AUD')} ${f.label.toLowerCase()}${threshold ? '' : ' without the tax-free threshold'}. Check the payslip, or the tax-free threshold setting for this job.');
      }
    }
    if (d.sourceText.trim().isNotEmpty) {
      final cents = amountsInText(d.sourceText);
      final notFound = <String>[
        for (final (label, v) in [
          ('gross', d.gross),
          ('tax', d.tax),
          ('net', d.net),
          ('super', d.superAmt),
        ])
          if (v != 0 && !cents.contains((v * 100).round()))
            '$label ${formatMoney(v, 'AUD')}',
      ];
      if (notFound.isEmpty) {
        d.verified = true;
      } else {
        d.problems.add('Not found in the file: ${notFound.join(', ')}');
      }
    } else {
      d.notes.add('Read from an image: check the amounts');
    }
    if (d.payDate != null) {
      final key = '${d.employerId ?? _normName(d.employerName)}|${dateOnly(d.payDate!)}';
      if (e != null && p.payslips.any((s) => s.employerId == e.id && _isDuplicateOf(s, d))) {
        d.duplicate = true;
        d.notes.add('Already added');
      } else if (seen.containsKey(key)) {
        d.duplicate = true;
        d.notes.add('Same payslip as ${seen[key]!.fileName}');
      } else {
        seen[key] = d;
      }
    }
  }
}

/// Pay frequency from the pay period, or from the gaps between payslips.
PayFrequency guessFrequency(List<PayslipDraft> sameEmployer) {
  for (final d in sameEmployer) {
    if (d.periodStart != null && d.periodEnd != null) {
      final days = daysBetween(d.periodStart!, d.periodEnd!) + 1;
      if (days <= 8) return PayFrequency.weekly;
      if (days <= 16) return PayFrequency.fortnightly;
      return PayFrequency.monthly;
    }
  }
  final dates = [for (final d in sameEmployer) if (d.payDate != null) d.payDate!]
    ..sort();
  int? gap;
  for (var i = 1; i < dates.length; i++) {
    final g = daysBetween(dates[i - 1], dates[i]);
    if (g > 0 && (gap == null || g < gap)) gap = g;
  }
  if (gap == null) return PayFrequency.fortnightly;
  if (gap <= 8) return PayFrequency.weekly;
  if (gap <= 16) return PayFrequency.fortnightly;
  return PayFrequency.monthly;
}

/// Saves the included drafts into [p], adding employers that don't exist
/// yet. Returns how many payslips were added.
int saveDrafts(Profile p, List<PayslipDraft> drafts) {
  final created = <String, Employer>{};
  final touched = <Employer>{};
  var added = 0;
  for (final d in drafts) {
    if (!d.include || d.payDate == null) continue;
    var e = d.employerId == null ? null : p.employerById(d.employerId!);
    if (e == null) {
      final key = _normName(d.employerName);
      e = created[key] ?? matchEmployer(p.employers, d.employerName, d.abn);
      if (e == null) {
        final same = drafts
            .where((x) => x.include && _normName(x.employerName) == key)
            .toList();
        e = Employer(
          name: d.employerName.isEmpty ? 'Employer' : d.employerName,
          abn: d.abn,
          frequency: guessFrequency(same),
        );
        p.employers.add(e);
        created[key] = e;
      }
    }
    if (e.abn.isEmpty && d.abn.isNotEmpty) e.abn = d.abn;
    p.payslips.add(Payslip(
      employerId: e.id,
      payDate: dateOnly(d.payDate!),
      periodStart: d.periodStart,
      periodEnd: d.periodEnd,
      gross: d.gross,
      tax: e.taxFree ? 0 : d.tax,
      net: d.net > 0 ? d.net : d.gross - d.tax,
      superAmt: d.superAmt,
      taxFree: d.taxFree,
      ytdGross: d.ytdGross,
      ytdTax: d.ytdTax,
      ytdSuper: d.ytdSuper,
      fileName: d.fileName,
      verified: d.verified,
    ));
    touched.add(e);
    added++;
  }
  for (final e in touched) {
    updateUsualPay(e, p.payslips);
    // A new employer's schedule starts from its latest real payday.
    if (created.containsValue(e)) {
      final latest = p.payslips
          .where((x) => x.employerId == e.id)
          .map((x) => x.payDate)
          .reduce((a, b) => a.isAfter(b) ? a : b);
      e.payDate = dateOnly(latest);
    }
  }
  return added;
}
