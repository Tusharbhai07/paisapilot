import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:paisapilot/finance.dart';
import 'package:paisapilot/models.dart';
import 'package:paisapilot/pay.dart';

// A fortnightly job paid on Fridays (11 Dec 2026 is one). "Today" is
// Monday 14 Dec 2026, in FY 2026-27.
final now = DateTime(2026, 12, 14, 10);
final nov13 = DateTime(2026, 11, 13);
final nov27 = DateTime(2026, 11, 27);
final dec11 = DateTime(2026, 12, 11);

Employer acme({bool active = true, bool remind = true}) => Employer(
      name: 'Acme Pty Ltd',
      abn: '12 345 678 901',
      frequency: PayFrequency.fortnightly,
      payDate: dec11,
      active: active,
      remind: remind,
    );

Payslip slip(Employer e, DateTime d,
        {double gross = 2000,
        double tax = 400,
        double net = 1600,
        double sup = 240,
        double? ytdGross,
        double? ytdTax,
        double? ytdSuper}) =>
    Payslip(
      employerId: e.id,
      payDate: d,
      gross: gross,
      tax: tax,
      net: net,
      superAmt: sup,
      ytdGross: ytdGross,
      ytdTax: ytdTax,
      ytdSuper: ytdSuper,
    );

PayslipDraft draft(String file,
        {String employer = 'Acme',
        DateTime? date,
        double gross = 2000,
        double tax = 400,
        double net = 1600,
        double sup = 240,
        String text = ''}) =>
    PayslipDraft(
      fileName: file,
      employerName: employer,
      payDate: date,
      gross: gross,
      tax: tax,
      net: net,
      superAmt: sup,
      sourceText: text,
    );

void main() {
  group('Paydays', () {
    test('fortnightly, forwards and backwards from the known payday', () {
      expect(
          paydaysFrom(dec11, PayFrequency.fortnightly, DateTime(2026, 12, 1),
              DateTime(2027, 2, 1)),
          [dec11, DateTime(2026, 12, 25), DateTime(2027, 1, 8), DateTime(2027, 1, 22)]);
      expect(
          paydaysFrom(dec11, PayFrequency.fortnightly, DateTime(2026, 11, 1),
              DateTime(2026, 12, 1)),
          [nov13, nov27]);
    });
    test('monthly on the 31st falls on the last day of shorter months', () {
      expect(
          paydaysFrom(DateTime(2027, 1, 31), PayFrequency.monthly,
              DateTime(2027, 2, 1), DateTime(2027, 5, 1)),
          [DateTime(2027, 2, 28), DateTime(2027, 3, 31), DateTime(2027, 4, 30)]);
    });
    test('no known payday means no schedule', () {
      expect(paydaysFrom(null, PayFrequency.weekly, nov13, dec11), isEmpty);
    });
    test('next payday counts today', () {
      final e = acme();
      expect(nextPayday(e, now), DateTime(2026, 12, 25));
      expect(nextPayday(e, DateTime(2026, 12, 25, 15)), DateTime(2026, 12, 25));
    });
    test('dates read naturally', () {
      expect(shortDate(nov27, now), '27 Nov');
      expect(shortDate(DateTime(2025, 11, 27), now), '27 Nov 2025');
      expect(dayDate(dec11), 'Fri 11 Dec');
    });
  });

  group('Employer year', () {
    test('year-to-date line covers payslips that were never uploaded', () {
      final e = acme();
      final slips = [
        slip(e, nov27, ytdGross: 20000, ytdTax: 4000, ytdSuper: 2400),
        slip(e, dec11, ytdGross: 22000, ytdTax: 4400, ytdSuper: 2640),
      ];
      final y = employerYear(e, slips, 2026, now);
      expect(y.source, 'payslips');
      expect(y.asOf, dec11);
      expect(y.gross, closeTo(22000, 0.001));
      expect(y.tax, closeTo(4400, 0.001));
      expect(y.net, closeTo(17600, 0.001));
      expect(y.superPaid, closeTo(2640, 0.001));
      expect(y.expectedSuper, closeTo(2640, 0.001)); // 12% of 22,000
      // 25 Dec to 25 Jun, every second Friday.
      expect(y.paysLeft, 14);
      expect(y.projGross, closeTo(28000, 0.001));
      expect(y.projTax, closeTo(5600, 0.001));
      expect(y.projNet, closeTo(22400, 0.001));
    });
    test('newer myGov figures win over older payslips', () {
      final e = acme()
        ..atoGross = 23000
        ..atoTax = 4600
        ..atoAsOf = now
        ..atoFy = 2026;
      final slips = [
        slip(e, dec11, ytdGross: 22000, ytdTax: 4400, ytdSuper: 2640),
      ];
      final y = employerYear(e, slips, 2026, now);
      expect(y.source, 'myGov');
      expect(y.gross, closeTo(23000, 0.001));
      expect(y.tax, closeTo(4600, 0.001));
      expect(y.net, closeTo(18400, 0.001)); // 17,600 + 1,000 more pay - 200 more tax
      expect(y.superPaid, closeTo(2640, 0.001));
      expect(y.paysLeft, 14);
    });
    test('older myGov figures, or last year\'s, are ignored', () {
      final e = acme()
        ..atoGross = 15000
        ..atoTax = 3000
        ..atoAsOf = DateTime(2026, 10, 1)
        ..atoFy = 2026;
      final slips = [slip(e, dec11, ytdGross: 22000, ytdTax: 4400)];
      expect(employerYear(e, slips, 2026, now).source, 'payslips');
      e
        ..atoAsOf = now
        ..atoFy = 2025;
      expect(employerYear(e, slips, 2026, now).source, 'payslips');
    });
    test('a job that has ended projects nothing', () {
      final e = acme(active: false);
      final y = employerYear(e, [slip(e, dec11)], 2026, now);
      expect(y.paysLeft, 0);
      expect(y.projGross, 0);
    });
    test('totals leave tax-free income out of taxable pay', () {
      final job = acme();
      final stipend = Employer(
          name: 'Uni stipend',
          frequency: PayFrequency.monthly,
          payDate: DateTime(2026, 12, 1),
          taxFree: true);
      final p = Profile(name: 'Me', employers: [job, stipend], payslips: [
        slip(job, nov27, ytdGross: 20000, ytdTax: 4000),
        slip(job, dec11, ytdGross: 22000, ytdTax: 4400),
        slip(stipend, DateTime(2026, 12, 1), gross: 2500, tax: 0, net: 2500, sup: 0),
      ]);
      final py = payYear(p, 2026, now);
      expect(py.gross, closeTo(22000, 0.001));
      expect(py.tax, closeTo(4400, 0.001));
      expect(py.net, closeTo(17600 + 2500, 0.001));
      expect(py.taxFreeIncome, closeTo(2500, 0.001));
      expect(py.asOf, dec11);
      expect(py.hasData, isTrue);
    });
    test('usual monthly pay from current jobs only', () {
      final job = acme();
      final old = Employer(name: 'Old job', active: false, grossPerPay: 900, netPerPay: 800);
      final p = Profile(name: 'Me', employers: [job, old], payslips: [slip(job, dec11)]);
      final (gross, net) = monthlyFromEmployers(p);
      expect(gross, closeTo(2000 * 26 / 12, 0.01));
      expect(net, closeTo(1600 * 26 / 12, 0.01));
    });
  });

  group('Pay checks', () {
    List<PayIssue> issues(Employer e, List<Payslip> slips) =>
        payIssues(Profile(name: 'Me', employers: [e], payslips: slips), 2026, now);

    test('all good', () {
      final e = acme();
      expect(
          issues(e, [
            slip(e, nov27, ytdGross: 20000),
            slip(e, dec11, ytdGross: 22000),
          ]),
          isEmpty);
    });
    test('a pay missing between two payslips', () {
      final e = acme();
      final found = issues(e, [
        slip(e, nov13, ytdGross: 18000),
        slip(e, dec11, ytdGross: 22000), // the YTD jump is the same gap: one issue
      ]);
      expect(found, hasLength(1));
      expect(found.single.date, nov27);
      expect(found.single.message, contains('around 27 Nov'));
    });
    test('the latest pay not uploaded yet', () {
      final e = acme();
      final found = issues(e, [slip(e, nov13), slip(e, nov27)]);
      expect(found, hasLength(1));
      expect(found.single.message, contains('no payslip yet for the pay on 11 Dec'));
    });
    test('a pay that came a day early (public holiday) is not missing', () {
      final e = acme();
      expect(
          issues(e, [slip(e, nov13), slip(e, DateTime(2026, 11, 26)), slip(e, dec11)]),
          isEmpty);
    });
    test('year-to-date jump with no gap in the schedule (back pay?)', () {
      final e = acme();
      final found = issues(e, [
        slip(e, nov27, ytdGross: 20000),
        slip(e, dec11, ytdGross: 25000),
      ]);
      expect(found.single.message, contains('rises by'));
    });
    test('year-to-date totals that don\'t add up', () {
      final e = acme();
      final found = issues(e, [
        slip(e, nov27, ytdGross: 20000),
        slip(e, dec11, ytdGross: 21000),
      ]);
      expect(found.single.message, contains('doesn\'t add up'));
    });
    test('payday prompt until the payslip arrives', () {
      final e = acme();
      final p = Profile(name: 'Me', employers: [e]);
      expect(paydaysAwaitingPayslip(p, now).single.$2, dec11);
      p.payslips.add(slip(e, dec11));
      expect(paydaysAwaitingPayslip(p, now), isEmpty);
      final quiet = acme(remind: false);
      expect(paydaysAwaitingPayslip(Profile(name: 'Me', employers: [quiet]), now), isEmpty);
    });
  });

  group('Reading payslips', () {
    test('AI reply with fences, strings, negatives and odd dates', () {
      const reply = '''Here are the figures:
```json
{"payslips":[{"employer":"Acme Pty Ltd","abn":"12 345 678 901","pay_date":"2026-12-11",
"period_start":"28/11/2026","period_end":"11 Dec 2026","gross":"2,000.00","tax":-400,
"net":1600,"super":240,"tax_free":null,"ytd_gross":22000,"ytd_tax":"4,400.00","ytd_super":null}]}
```''';
      final d = parsePayslipJson(reply, 'dec.pdf', 'text').single;
      expect(d.fileName, 'dec.pdf');
      expect(d.employerName, 'Acme Pty Ltd');
      expect(d.abn, '12345678901');
      expect(d.payDate, dec11);
      expect(d.periodStart, DateTime(2026, 11, 28));
      expect(d.periodEnd, dec11);
      expect(d.gross, 2000);
      expect(d.tax, 400);
      expect(d.net, 1600);
      expect(d.superAmt, 240);
      expect(d.taxFree, 0);
      expect(d.ytdGross, 22000);
      expect(d.ytdTax, 4400);
      expect(d.ytdSuper, isNull);
    });
    test('a bare list or a single payslip object', () {
      expect(parsePayslipJson('[{"gross":100},{"gross":200}]', 'a', ''), hasLength(2));
      expect(parsePayslipJson('{"gross":100,"employer":null}', 'a', '').single.employerName, '');
      expect(parsePayslipJson('{"payslips":[]}', 'a', ''), isEmpty);
      expect(() => parsePayslipJson('Sorry, I cannot read this.', 'a', ''),
          throwsFormatException);
    });
    test('loose dates', () {
      expect(parseLooseDate('2026-12-11'), dec11);
      expect(parseLooseDate('11/12/2026'), dec11);
      expect(parseLooseDate('5.1.27'), DateTime(2027, 1, 5));
      expect(parseLooseDate('3 January 2027'), DateTime(2027, 1, 3));
      expect(parseLooseDate('null'), isNull);
      expect(parseLooseDate('next Friday'), isNull);
      expect(parseLooseDate(null), isNull);
    });
    test('employer matching: ABN first, then name', () {
      final a = acme();
      final b = Employer(name: 'Woolworths Group');
      final c = Employer(name: 'ABC');
      final list = [a, b, c];
      expect(matchEmployer(list, 'Something else', '12345678901'), a);
      expect(matchEmployer(list, 'ACME PTY. LTD.', ''), a);
      expect(matchEmployer(list, 'Woolworths', ''), b);
      expect(matchEmployer(list, 'ABC', ''), c);
      expect(matchEmployer(list, 'ABC Learning', ''), isNull); // too short to guess
      expect(matchEmployer(list, '', ''), isNull);
    });
    test('amounts in the file text, in cents', () {
      expect(amountsInText('Gross 2,000.00 Tax 400 Net 1,600.5'),
          containsAll([200000, 40000, 160050]));
    });
  });

  group('Review before saving', () {
    test('duplicates, verification and problems', () {
      final e = acme();
      final p = Profile(name: 'Me', employers: [e], payslips: [slip(e, dec11)]);
      const text = 'Gross 2,000.00 PAYG 400.00 Net pay 1,600.00 Super 240.00';
      final again = draft('dec.pdf', employer: 'ACME PTY LTD', date: dec11);
      final good = draft('nov.pdf', date: nov27, text: text);
      final copy = draft('nov copy.pdf', date: nov27, text: text);
      final blank = draft('blank.pdf', employer: '', gross: 0, tax: 0, net: 0, sup: 0);
      final odd = draft('cafe.pdf',
          employer: 'Bean Cafe',
          date: DateTime(2026, 11, 20),
          gross: 1000,
          tax: 1200,
          net: 900,
          sup: 0,
          text: 'Gross 1000 Tax 1200');
      final future = draft('future.pdf', date: DateTime(2026, 12, 30));
      final broken = PayslipDraft(fileName: 'broken.pdf', error: 'Could not read');
      final all = [again, good, copy, blank, odd, future, broken];
      reviewDrafts(p, all, now);

      expect(again.status, DraftStatus.duplicate);
      expect(again.notes, contains('Already added'));
      expect(again.include, isFalse);

      expect(good.employerId, e.id);
      expect(good.verified, isTrue);
      expect(good.status, DraftStatus.ok);
      expect(good.include, isTrue);

      expect(copy.status, DraftStatus.duplicate);
      expect(copy.notes, contains('Same payslip as nov.pdf'));
      copy.choice = true; // the user can still keep it
      expect(copy.include, isTrue);

      expect(blank.blocked, isTrue);
      expect(blank.problems, containsAll(['No pay date found', 'No pay amounts found']));
      expect(blank.include, isFalse);

      expect(odd.employerId, isNull);
      expect(odd.notes, contains('New employer: Bean Cafe'));
      expect(odd.problems, contains('Tax is more than gross pay'));
      expect(odd.problems.any((x) => x.startsWith('Not found in the file: net')), isTrue);
      expect(odd.verified, isFalse);
      expect(odd.status, DraftStatus.check);

      expect(future.problems, contains('Pay date is in the future'));
      expect(broken.status, DraftStatus.error);
      expect(broken.include, isFalse);
    });
    test('saving creates the employer, guesses the frequency and usual pay', () {
      final p = Profile(name: 'Me');
      final drafts = [
        draft('1.pdf', employer: 'Acme Pty Ltd', date: nov27),
        draft('2.pdf', date: dec11, gross: 2100, net: 1680),
        draft('3.pdf', date: dec11, gross: 2100, net: 1680), // same pay twice
      ];
      reviewDrafts(p, drafts, now);
      expect(drafts[2].duplicate, isTrue);
      expect(saveDrafts(p, drafts), 2);
      expect(p.employers, hasLength(1));
      final e = p.employers.single;
      expect(e.name, 'Acme Pty Ltd');
      expect(e.frequency, PayFrequency.fortnightly);
      expect(e.payDate, dec11);
      expect(e.grossPerPay, 2100);
      expect(p.payslips.map((x) => x.employerId).toSet(), {e.id});
      // A later upload matches the saved employer and spots the repeat.
      final later = [draft('again.pdf', date: dec11, gross: 2100, net: 1680)];
      reviewDrafts(p, later, now);
      expect(later.single.employerId, e.id);
      expect(later.single.duplicate, isTrue);
    });
    test('frequency from the pay period or the gaps between pays', () {
      expect(
          guessFrequency([
            PayslipDraft(
                fileName: 'a',
                periodStart: DateTime(2026, 12, 1),
                periodEnd: DateTime(2026, 12, 7))
          ]),
          PayFrequency.weekly);
      expect(
          guessFrequency([
            draft('a', date: DateTime(2026, 10, 15)),
            draft('b', date: DateTime(2026, 11, 15)),
          ]),
          PayFrequency.monthly);
      expect(guessFrequency([draft('a', date: dec11)]), PayFrequency.fortnightly);
    });
  });

  test('employers, payslips and super funds survive a backup', () {
    final e = acme()
      ..taxFree = true
      ..atoGross = 1234.5
      ..atoAsOf = now
      ..atoFy = 2026;
    final p = Profile(
      name: 'Me',
      employers: [e],
      payslips: [slip(e, dec11, ytdGross: 22000)..verified = true],
      superFunds: [SuperFund(name: 'AustralianSuper', balance: 5400, asOf: now)],
    );
    final back = Profile.fromJson(
        jsonDecode(jsonEncode(p.toJson())) as Map<String, dynamic>);
    final e2 = back.employers.single;
    expect(e2.id, e.id);
    expect(e2.frequency, PayFrequency.fortnightly);
    expect(e2.payDate, dec11);
    expect(e2.taxFree, isTrue);
    expect(e2.atoGross, 1234.5);
    expect(e2.atoFy, 2026);
    final s2 = back.payslips.single;
    expect(s2.employerId, e.id);
    expect(s2.payDate, dec11);
    expect(s2.ytdGross, 22000);
    expect(s2.ytdTax, isNull);
    expect(s2.verified, isTrue);
    expect(back.superFunds.single.balance, 5400);
  });

  test('tax estimate from employers: actual so far plus paydays left', () {
    final e = auYearEstimate(
      fyStartYear: 2026,
      annualSalary: 0,
      monthsWorkedInFy: 0,
      otherTaxedIncome: 0,
      otherUntaxedIncome: 0,
      foreignIncomeAud: 0,
      foreignTaxPaidAud: 0,
      workExpenses: 0,
      medicareExempt: false,
      ytdTaxedIncome: 22000,
      ytdWithheld: 4400,
      projectedTaxedIncome: 28000,
      projectedWithheld: 5600,
    );
    expect(e.fromEmployers, isTrue);
    expect(e.salaryIncome, 0);
    // 50,000 earned - $1,000 standard deduction.
    expect(e.taxable, closeTo(49000, 0.01));
    // 4,020 + 1,200 tax - 265 LITO + 980 Medicare.
    expect(e.liability, closeTo(5935, 0.01));
    expect(e.withheld, closeTo(10000, 0.01));
    expect(e.refund, closeTo(4065, 0.01));
  });

  group('Pay only from jobs', () {
    test('a job that starts later: no pay before its start date', () {
      final e = acme()
        ..startDate = DateTime(2027, 2, 1)
        ..payDate = DateTime(2027, 2, 12)
        ..grossPerPay = 3000
        ..taxPerPay = 600
        ..netPerPay = 2400;
      expect(hasStarted(e, now), isFalse);
      expect(nextPayday(e, now), isNull); // more than 40 days away
      expect(paydaysBetween(e, now, DateTime(2027, 3, 1)),
          [DateTime(2027, 2, 12), DateTime(2027, 2, 26)]);
      final p = Profile(name: 'Me', employers: [e]);
      expect(monthlyFromEmployers(p).$2, closeTo(2400 * 26 / 12, 0.01));
      expect(monthlyFromEmployers(p, now: now).$2, 0);
      expect(firstPayStart(p, now), DateTime(2027, 2, 1));
      // 12 Feb to 18 Jun, every second Friday: 10 pays left this year.
      expect(employerYear(e, const [], 2026, now).paysLeft, 10);
      expect(firstPayStart(p, DateTime(2027, 2, 2)), isNull);
    });
    test('pay estimated from an annual salary', () {
      final u = estimatePerPay(85000, PayFrequency.fortnightly);
      expect(u.gross, closeTo(85000 / 26, 0.01));
      // 16,020 tax + 1,700 Medicare a year ÷ 26, to whole dollars.
      expect(u.tax, 682);
      expect(u.net, closeTo(u.gross - u.tax, 0.001));
      expect(u.superAmt, closeTo(85000 * 0.12 / 26, 0.01));
      final pkg = estimatePerPay(95200, PayFrequency.monthly, includesSuper: true);
      expect(pkg.gross, closeTo(85000 / 12, 0.01));
    });
    test('a salary typed into an older version becomes an employer', () {
      final raw = {
        'name': 'Old',
        'grossSalaryAud': 85000,
        'salaryStart': '2027-02-01T00:00:00.000',
        'otherMonthlyIncomeAud': 400,
        'payslipMonthlyAud': 5000,
        'tax': {'auYtdFy': 2026, 'auYtdIncome': 20000, 'auYtdWithheld': 4000},
      };
      final p = Profile.fromJson(raw);
      expect(migrateLegacyPay(p, raw), isTrue);
      expect(p.employers, hasLength(2));
      final main = p.employers.first;
      expect(main.startDate, DateTime(2027, 2, 1));
      expect(main.netPerPay, closeTo(5000 * 12 / 26, 0.01));
      expect(main.atoGross, 20000);
      expect(main.atoFy, 2026);
      expect(p.employers.last.grossPerPay, 400);
      // Second job: no tax-free threshold. 4,800 a year taxed as if on top
      // of 18,200: 720 + 96 Medicare = 816 ÷ 12.
      expect(p.employers.last.claimsThreshold, isFalse);
      expect(p.employers.last.taxPerPay, 68);
      expect(p.employers.last.frequency, PayFrequency.monthly);
      // Only once: it now has employers.
      expect(migrateLegacyPay(p, raw), isFalse);
      // Nothing to move.
      expect(migrateLegacyPay(Profile(name: 'New'), {'name': 'New'}), isFalse);
    });
    test('example profiles have jobs, without reminders', () {
      final a = Profile.loanStarter();
      expect(a.employers.single.remind, isFalse);
      expect(monthlyFromEmployers(a).$1, closeTo(85000 / 12, 1));
      final b = Profile.homeStarter();
      expect(b.employers.single.startDate, DateTime(2027, 2, 1));
      expect(yearlyTaxedGross(b), closeTo(75000, 1));
    });
  });

  group('Tax withheld vs the ATO tables', () {
    final on = DateTime(2026, 12, 14);
    test('fortnightly, with and without the tax-free threshold', () {
      // 52,000 a year: 4,020 + 2,100 - 220 LITO + 1,040 Medicare = 6,940.
      expect(expectedWithholding(2000, PayFrequency.fortnightly, on: on), 267);
      // No threshold: tax on 70,200 (11,580), no LITO, + 1,040 Medicare.
      expect(
          expectedWithholding(2000, PayFrequency.fortnightly,
              threshold: false, on: on),
          485);
      // Medicare is withheld even for people who are exempt (refunded at tax
      // time): 80,357 a year → 14,627 tax + 1,607 Medicare = 16,234 ÷ 26.
      expect(expectedWithholding(3090.67, PayFrequency.fortnightly, on: on),
          624);
      expect(expectedWithholding(0, PayFrequency.weekly, on: on), 0);
    });
    test('what counts as wrong', () {
      expect(taxLooksWrong(267, 267), isFalse);
      expect(taxLooksWrong(285, 267), isFalse); // within 10%
      expect(taxLooksWrong(400, 267), isTrue);
      expect(taxLooksWrong(0, 267), isTrue);
      expect(taxLooksWrong(15, 0), isFalse); // under A$20
    });
    test('a payslip with unusual tax gets a note, not a block', () {
      final e = acme();
      final p = Profile(name: 'Me', employers: [e]);
      final odd = draft('a.pdf', date: dec11, tax: 400);
      final fine = draft('b.pdf', date: nov27, tax: 267);
      reviewDrafts(p, [odd, fine], now);
      expect(odd.notes.any((n) => n.startsWith('Tax A\$400')), isTrue);
      expect(odd.include, isTrue);
      expect(fine.notes.any((n) => n.contains('unusual')), isFalse);
      // The same tax is normal for a second job (no threshold).
      e.claimsThreshold = false;
      final second = draft('c.pdf', date: nov13, tax: 485);
      reviewDrafts(p, [second], now);
      expect(second.notes.any((n) => n.contains('unusual')), isFalse);
    });
    test('threshold setting survives a backup', () {
      final e = acme()..claimsThreshold = false;
      final back = Profile.fromJson(jsonDecode(
              jsonEncode(Profile(name: 'Me', employers: [e]).toJson()))
          as Map<String, dynamic>);
      expect(back.employers.single.claimsThreshold, isFalse);
      expect(Employer.fromJson({'name': 'Old'}).claimsThreshold, isTrue);
    });
  });
}
