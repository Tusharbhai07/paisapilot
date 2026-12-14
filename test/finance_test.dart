import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:paisapilot/finance.dart';
import 'package:paisapilot/models.dart';
import 'package:paisapilot/rules.dart';
import 'package:paisapilot/services/update_service.dart';
import 'package:paisapilot/services/categorizer.dart';
import 'package:paisapilot/services/csv_import.dart';

void main() {
  group('Budget periods', () {
    test('weekly and fortnightly equivalents preserve annual totals', () {
      expect(BudgetPeriod.weekly.toMonthly(500), closeTo(2166.6667, 0.001));
      expect(BudgetPeriod.fortnightly.fromMonthly(2166.6666667), closeTo(1000, 0.001));
      for (final period in BudgetPeriod.values) {
        expect(period.toMonthly(period.fromMonthly(3600)), closeTo(3600, 0.0001));
      }
    });
    test('legacy profiles preserve monthly values and default frequency', () {
      final p = Profile.fromJson({'name': 'Legacy', 'payslipMonthlyAud': 5200, 'budgets': {'Rent': 1800}});
      expect(p.payPeriod, BudgetPeriod.fortnightly);
      expect(p.payslipMonthlyAud, 5200);
      expect(p.budgets['Rent'], 1800);
      expect(p.budgetPeriods, isEmpty);
      p.payPeriod = BudgetPeriod.weekly;
      p.livingCostPeriod = BudgetPeriod.fortnightly;
      p.budgetPeriods['Rent'] = BudgetPeriod.weekly;
      final restored = Profile.fromJson(p.toJson());
      expect(restored.payPeriod, BudgetPeriod.weekly);
      expect(restored.livingCostPeriod, BudgetPeriod.fortnightly);
      expect(restored.budgetPeriods['Rent'], BudgetPeriod.weekly);
      expect(restored.payslipMonthlyAud, 5200);
    });
  });
  group('Australian tax', () {
    test('85k in FY2026-27', () {
      final t = auTakeHome(85000, on: DateTime(2026, 11, 22));
      expect(t.incomeTax, closeTo(16020, 0.01));
      expect(t.medicare, closeTo(1700, 0.01));
      expect(t.monthlyNet, closeTo(5606.67, 0.01));
    });
    test('70k: A\$11,520 a year = A\$960 a month', () {
      final t = auTakeHome(70000, on: DateTime(2026, 12, 2), medicareExempt: true);
      expect(t.incomeTax, closeTo(11520, 0.01));
      expect(t.incomeTax / 12, closeTo(960, 0.01));
      expect(t.monthlyNet, closeTo(4873.33, 0.01));
    });
    test('100k matches published 2026-27 example', () {
      final t = auTakeHome(100000, on: DateTime(2026, 8, 1));
      expect(t.incomeTax, closeTo(20520, 0.01));
    });
    test('package including super is grossed down', () {
      final t = auTakeHome(112000, includesSuper: true, on: DateTime(2026, 8, 1));
      expect(t.taxable, closeTo(100000, 0.01));
    });
  });

  group('Loan', () {
    test('86L at 11.75% over 24 months', () {
      expect(emi(8600000, 0.1175, 24), closeTo(403829, 2));
    });
    test('simulation clears balance in target months', () {
      final e = emi(8600000, 0.1175, 36);
      final r = simulatePayoff(
          balance: 8600000, annualRate: 0.1175, monthlyPayment: e);
      expect(r.months, 36);
      expect(r.rows.last.balance, closeTo(0, 1));
    });
    test('payment below interest never pays off', () {
      final r = simulatePayoff(
          balance: 8600000, annualRate: 0.1175, monthlyPayment: 50000);
      expect(r.neverPaysOff, isTrue);
    });
  });

  group('Savings', () {
    test('monthly saving reaches target', () {
      final m = monthlySavingNeeded(2160000, 24, 0.07, 0);
      final path = savingsPath(m, 24, 0.07, 0);
      expect(path.last, closeTo(2160000, 1));
    });
  });

  group('Formatting', () {
    test('Indian grouping', () {
      expect(formatMoney(8600000, 'INR'), '₹86,00,000');
      expect(formatMoney(8600000, 'INR', compact: true), '₹86.0L');
      expect(formatMoney(1234567, 'AUD'), 'A\$1,234,567');
    });
  });

  group('CSV import', () {
    test('CommBank style without header', () {
      const csv = '01/11/2026,"-45.20","WOOLWORTHS 1234 SYDNEY","+1200.00"\n'
          '02/11/2026,"+3200.00","SALARY ACME PTY LTD","+4400.00"';
      final t = CsvImporter.toTxns(csv, 'a');
      expect(t.length, 2);
      expect(t[0].amount, -45.20);
      expect(t[0].category, 'Groceries');
      expect(t[1].category, 'Income');
    });
    test('SBI style with preamble and debit/credit', () {
      const csv = 'Account Name,TUSHAR\nAccount Number,XXXX\n\n'
          'Txn Date,Value Date,Description,Ref No./Cheque No.,Debit,Credit,Balance\n'
          '3 Nov 2026,3 Nov 2026,INWARD REMITTANCE WISE,REF1,,150000.00,"2,50,000.00"\n'
          '5 Nov 2026,5 Nov 2026,CREDILA EMI,REF2,"1,40,000.00",,"1,10,000.00"';
      final t = CsvImporter.toTxns(csv, 'b');
      expect(t.length, 2);
      expect(t[0].amount, 150000);
      expect(t[0].category, 'Remittance to India');
      expect(t[1].amount, -140000);
      expect(t[1].category, 'Loan repayment');
    });
  });

  group('Australian year estimate', () {
    test('LITO', () {
      expect(auLito(30000), 700);
      expect(auLito(50000), closeTo(250, 0.001));
      expect(auLito(70000), 0);
    });
    test('full year 85k: refund comes from the \$1,000 standard deduction', () {
      final e = auYearEstimate(
        fyStartYear: 2026,
        annualSalary: 85000,
        monthsWorkedInFy: 12,
        otherTaxedIncome: 0,
        otherUntaxedIncome: 0,
        foreignIncomeAud: 0,
        foreignTaxPaidAud: 0,
        workExpenses: 0,
        medicareExempt: false,
      );
      expect(e.taxable, closeTo(84000, 0.01));
      expect(e.liability, closeTo(17400, 0.01));
      expect(e.refund, closeTo(320, 0.01));
    });
    test('salary from 1 Feb 2027 is part-year and over-withheld', () {
      final m = monthsWorkedInFy(2026, DateTime(2027, 2, 1));
      expect(m, closeTo(4.93, 0.01));
      final e = auYearEstimate(
        fyStartYear: 2026,
        annualSalary: 100000,
        monthsWorkedInFy: m,
        otherTaxedIncome: 18000,
        otherUntaxedIncome: 0,
        foreignIncomeAud: 0,
        foreignTaxPaidAud: 0,
        workExpenses: 0,
        medicareExempt: true,
      );
      expect(e.liability, closeTo(7820.2, 0.5));
      expect(e.refund, closeTo(4494.6, 0.5));
    });
  });

  test('uses actual year-to-date withholding from payslips', () {
    final asOf = DateTime(2026, 11, 22);
    final rem = monthsLeftInFy(2026, asOf);
    expect(rem, closeTo(7.266, 0.001));
    final e = auYearEstimate(
      fyStartYear: 2026,
      annualSalary: 85000,
      monthsWorkedInFy: 12,
      otherTaxedIncome: 0,
      otherUntaxedIncome: 0,
      foreignIncomeAud: 0,
      foreignTaxPaidAud: 0,
      workExpenses: 0,
      medicareExempt: false,
      ytdTaxedIncome: 33500,
      ytdWithheld: 7000,
      remainingSalaryMonths: rem,
      remainingMonths: rem,
    );
    expect(e.usesActual, isTrue);
    expect(e.liability, closeTo(17389.04, 0.05));
    expect(e.withheld, closeTo(17729.10, 0.05));
    expect(e.refund, closeTo(340.05, 0.05));
  });

  group('India NRI tax', () {
    test('new regime: no resident rebate, tax above 4L', () {
      expect(indiaSlabTax(500000, IndiaRegime.newRegime), closeTo(5200, 0.01));
      expect(indiaSlabTax(500000, IndiaRegime.oldRegime), closeTo(13000, 0.01));
    });
    test('old regime wins when education-loan interest covers income', () {
      final (n, o, best) = indiaTaxCompare(
        nroInterest: 500000,
        rentReceived: 0,
        otherIncome: 0,
        eduLoanInterest: 1000000,
        tds: 156000,
        nreInterest: 200000,
        hasTrc: false,
      );
      expect(n.liability, closeTo(5200, 0.01));
      expect(o.liability, 0);
      expect(identical(best, o), isTrue);
      expect(best.refund, closeTo(156000, 0.01));
    });
    test('DTAA only used when cheaper', () {
      final (n, _, _) = indiaTaxCompare(
        nroInterest: 500000,
        rentReceived: 0,
        otherIncome: 0,
        eduLoanInterest: 0,
        tds: 0,
        nreInterest: 0,
        hasTrc: true,
      );
      expect(n.dtaaApplied, isFalse);
    });
  });

  test('deadlines are upcoming and sorted', () {
    final now = DateTime(2026, 11, 22);
    final d = upcomingDeadlines(now);
    expect(d.first.date.isBefore(now), isFalse);
    for (int i = 1; i < d.length; i++) {
      expect(d[i].date.isBefore(d[i - 1].date), isFalse);
    }
    expect(d.any((x) => x.title.contains('ITR-2')), isTrue);
  });

  group('Rules and updates', () {
    test('bundled rules match rules/tax_rules.json', () {
      final file = File('rules/tax_rules.json').readAsStringSync();
      expect(jsonDecode(file), equals(jsonDecode(kDefaultRulesJson)));
      final r = TaxRules.parse(file);
      expect(r.auFor(2026).rates[1], 0.15);
      expect(r.auFor(2025).rates[1], 0.16); // falls back to the 2024 table
      expect(r.auFor(2030).rates[1], 0.14); // latest table carries forward
    });
    test('rejects broken or future-schema rules', () {
      expect(() => TaxRules.parse('{"schema": 99}'), throwsFormatException);
      expect(() => TaxRules.parse('not json'), throwsFormatException);
    });
    test('changing rules changes the maths', () {
      final saved = activeRules;
      final edited = jsonDecode(kDefaultRulesJson) as Map<String, dynamic>;
      edited['au']['medicareRate'] = 0.03;
      activeRules = TaxRules.parse(jsonEncode(edited));
      expect(auTakeHome(100000, on: DateTime(2026, 8, 1)).medicare,
          closeTo(3000, 0.01));
      activeRules = saved;
    });
    test('version compare', () {
      expect(compareVersions('1.10.0', '1.9.9'), greaterThan(0));
      expect(compareVersions('v1.2.0', '1.2.0'), 0);
      expect(compareVersions('2026.11.1', '2026.12.0'), lessThan(0));
    });
  });

  test('categorizer avoids substring false positives', () {
    expect(Categorizer.categorize('COFFEE CLUB', -5), isNot('Fees & charges'));
    expect(Categorizer.categorize('Rent payment Ray White', -2000), 'Rent');
  });

  test('payslip take-home survives save/load and defaults to 0', () {
    final p = Profile.loanStarter();
    expect(p.payslipMonthlyAud, 0.0);
    p.payslipMonthlyAud = 4873.33;
    final back = Profile.fromJson(jsonDecode(jsonEncode(p.toJson())));
    expect(back.payslipMonthlyAud, closeTo(4873.33, 0.001));
  });
}
