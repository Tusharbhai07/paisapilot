// Tax rules loaded from JSON so rates and deadlines can be updated without a
// new app release. The bundled copy below must match rules/tax_rules.json
// (a unit test checks this). The app fetches the latest copy from GitHub on
// launch and keeps the last good one.
import 'dart:convert';

double _n(dynamic v, [double f = 0]) => v is num ? v.toDouble() : f;

class Slabs {
  final List<double> thresholds; // upper bounds of each band except the top
  final List<double> rates; // one more than thresholds
  const Slabs(this.thresholds, this.rates);
  factory Slabs.fromJson(Map<String, dynamic> j) {
    final t = (j['thresholds'] as List).map((e) => _n(e)).toList();
    final r = (j['rates'] as List).map((e) => _n(e)).toList();
    if (r.length != t.length + 1) {
      throw const FormatException('rates must have one more entry than thresholds');
    }
    return Slabs(t, r);
  }
  Map<String, dynamic> toJson() => {'thresholds': thresholds, 'rates': rates};
}

class DeadlineRule {
  final String country;
  final int month;
  final int day;
  final int yearOffset;
  final bool rollWeekend;
  final String? when; // null | medicareExempt | advanceTax
  final String title;
  final String detail;
  const DeadlineRule(this.country, this.month, this.day, this.yearOffset,
      this.rollWeekend, this.when, this.title, this.detail);
  factory DeadlineRule.fromJson(Map<String, dynamic> j) => DeadlineRule(
        '${j['country']}',
        (j['month'] as num).toInt(),
        (j['day'] as num).toInt(),
        (j['yearOffset'] as num?)?.toInt() ?? 0,
        j['rollWeekend'] == true,
        j['when'] as String?,
        '${j['title']}',
        '${j['detail'] ?? ''}',
      );
}

class TaxRules {
  final int schema;
  final String version;
  final String updated;
  final String notes;
  // Australia
  final Map<int, Slabs> auBrackets; // keyed by FY start year
  final double medicareRate;
  final double superRate;
  final int standardDeductionFromFy;
  final double standardDeduction;
  final double litoMax, litoT1, litoR1, litoT2, litoR2;
  // India
  final Slabs indiaNew;
  final Slabs indiaOld;
  final double cess;
  final double dtaaInterestRate;
  final double nroTdsRate;
  final double rentStandardDeduction;
  final double advanceTaxThreshold;
  final List<DeadlineRule> deadlines;

  const TaxRules({
    required this.schema,
    required this.version,
    required this.updated,
    required this.notes,
    required this.auBrackets,
    required this.medicareRate,
    required this.superRate,
    required this.standardDeductionFromFy,
    required this.standardDeduction,
    required this.litoMax,
    required this.litoT1,
    required this.litoR1,
    required this.litoT2,
    required this.litoR2,
    required this.indiaNew,
    required this.indiaOld,
    required this.cess,
    required this.dtaaInterestRate,
    required this.nroTdsRate,
    required this.rentStandardDeduction,
    required this.advanceTaxThreshold,
    required this.deadlines,
  });

  static const int supportedSchema = 1;

  /// Throws FormatException if the JSON is not a usable rules file.
  factory TaxRules.parse(String raw) {
    final j = jsonDecode(raw) as Map<String, dynamic>;
    final schema = (j['schema'] as num?)?.toInt() ?? 0;
    if (schema < 1 || schema > supportedSchema) {
      throw FormatException('Unsupported rules schema $schema');
    }
    final au = Map<String, dynamic>.from(j['au'] as Map);
    final ind = Map<String, dynamic>.from(j['india'] as Map);
    final brackets = <int, Slabs>{};
    (au['brackets'] as Map).forEach((k, v) {
      brackets[int.parse('$k')] =
          Slabs.fromJson(Map<String, dynamic>.from(v as Map));
    });
    if (brackets.isEmpty) throw const FormatException('No AU brackets');
    final sd = Map<String, dynamic>.from(au['standardDeduction'] as Map);
    final lito = Map<String, dynamic>.from(au['lito'] as Map);
    return TaxRules(
      schema: schema,
      version: '${j['version'] ?? '?'}',
      updated: '${j['updated'] ?? ''}',
      notes: '${j['notes'] ?? ''}',
      auBrackets: brackets,
      medicareRate: _n(au['medicareRate'], 0.02),
      superRate: _n(au['superRate'], 0.12),
      standardDeductionFromFy: (sd['fromFy'] as num).toInt(),
      standardDeduction: _n(sd['amount']),
      litoMax: _n(lito['max']),
      litoT1: _n(lito['taper1Start']),
      litoR1: _n(lito['taper1Rate']),
      litoT2: _n(lito['taper2Start']),
      litoR2: _n(lito['taper2Rate']),
      indiaNew: Slabs.fromJson(Map<String, dynamic>.from(ind['newRegime'] as Map)),
      indiaOld: Slabs.fromJson(Map<String, dynamic>.from(ind['oldRegime'] as Map)),
      cess: _n(ind['cess'], 0.04),
      dtaaInterestRate: _n(ind['dtaaInterestRate'], 0.15),
      nroTdsRate: _n(ind['nroTdsRate'], 0.312),
      rentStandardDeduction: _n(ind['rentStandardDeduction'], 0.30),
      advanceTaxThreshold: _n(ind['advanceTaxThreshold'], 10000),
      deadlines: ((j['deadlines'] ?? []) as List)
          .map((e) => DeadlineRule.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
    );
  }

  /// Brackets for [fy]: the latest table at or before it (or the earliest).
  Slabs auFor(int fy) {
    final keys = auBrackets.keys.toList()..sort();
    int pick = keys.first;
    for (final k in keys) {
      if (k <= fy) pick = k;
    }
    return auBrackets[pick]!;
  }

  static final TaxRules defaults = TaxRules.parse(kDefaultRulesJson);
}

/// The rules currently in force. Replaced when a newer copy is downloaded.
TaxRules activeRules = TaxRules.defaults;

const String kDefaultRulesJson = r'''
{
  "schema": 1,
  "version": "2026.11.1",
  "updated": "2026-11-26",
  "notes": "Australia: resident rates FY2024-25 to FY2027-28, $1,000 standard deduction from 2026-27. India: NRI, tax year 2026-27 (Income-tax Act 2025), slabs unchanged.",
  "au": {
    "brackets": {
      "2024": { "thresholds": [18200, 45000, 135000, 190000], "rates": [0, 0.16, 0.30, 0.37, 0.45] },
      "2026": { "thresholds": [18200, 45000, 135000, 190000], "rates": [0, 0.15, 0.30, 0.37, 0.45] },
      "2027": { "thresholds": [18200, 45000, 135000, 190000], "rates": [0, 0.14, 0.30, 0.37, 0.45] }
    },
    "medicareRate": 0.02,
    "superRate": 0.12,
    "standardDeduction": { "fromFy": 2026, "amount": 1000 },
    "lito": { "max": 700, "taper1Start": 37500, "taper1Rate": 0.05, "taper2Start": 45000, "taper2Rate": 0.015 }
  },
  "india": {
    "newRegime": { "thresholds": [400000, 800000, 1200000, 1600000, 2000000, 2400000], "rates": [0, 0.05, 0.10, 0.15, 0.20, 0.25, 0.30] },
    "oldRegime": { "thresholds": [250000, 500000, 1000000], "rates": [0, 0.05, 0.20, 0.30] },
    "cess": 0.04,
    "dtaaInterestRate": 0.15,
    "nroTdsRate": 0.312,
    "rentStandardDeduction": 0.30,
    "advanceTaxThreshold": 10000
  },
  "deadlines": [
    { "country": "AU", "month": 6, "day": 30, "yearOffset": 0, "title": "Australian FY {auFy} ends", "detail": "Last day to make deductible purchases or salary-sacrifice changes for this year." },
    { "country": "AU", "month": 7, "day": 14, "yearOffset": 0, "title": "Income statement \"tax ready\"", "detail": "Employers finalise your income statement in myGov by 14 July. Lodge after it shows \"Tax ready\"." },
    { "country": "AU", "month": 7, "day": 15, "yearOffset": 0, "when": "medicareExempt", "title": "Get your Medicare Entitlement Statement", "detail": "Apply to Services Australia for FY {auFy} so you can claim the Medicare levy exemption." },
    { "country": "AU", "month": 10, "day": 31, "yearOffset": 0, "rollWeekend": true, "title": "Lodge Australian tax return (FY {auFy})", "detail": "Self-lodge via myTax by this date, or register with a tax agent before it to get more time." },
    { "country": "AU", "month": 5, "day": 15, "yearOffset": 1, "title": "Tax-agent lodgment (FY {auFy})", "detail": "Usual final date if you were on a registered tax agent's list before 31 October." },
    { "country": "IN", "month": 3, "day": 31, "yearOffset": 0, "title": "Indian tax year {inTy} ends", "detail": "Last day to pay education-loan interest that counts for this year (old regime)." },
    { "country": "IN", "month": 4, "day": 15, "yearOffset": 0, "title": "Give TRC + Form 10F to SBI", "detail": "Lets the bank deduct 15% (DTAA) instead of ~31% TDS on NRO interest for the new year." },
    { "country": "IN", "month": 7, "day": 31, "yearOffset": 0, "title": "File ITR-2 (tax year {inTy})", "detail": "NRIs use ITR-2. File if income exceeds the basic exemption or to claim a TDS refund." },
    { "country": "IN", "month": 12, "day": 31, "yearOffset": 0, "title": "Belated ITR deadline (tax year {inTy})", "detail": "Late return with a fee if you missed 31 July." },
    { "country": "IN", "month": 6, "day": 15, "yearOffset": 0, "when": "advanceTax", "title": "Advance tax: 15%", "detail": "Only if tax after TDS exceeds the advance-tax threshold." },
    { "country": "IN", "month": 9, "day": 15, "yearOffset": 0, "when": "advanceTax", "title": "Advance tax: 45%", "detail": "Cumulative instalment." },
    { "country": "IN", "month": 12, "day": 15, "yearOffset": 0, "when": "advanceTax", "title": "Advance tax: 75%", "detail": "Cumulative instalment." },
    { "country": "IN", "month": 3, "day": 15, "yearOffset": 0, "when": "advanceTax", "title": "Advance tax: 100%", "detail": "Final instalment." }
  ]
}
''';
