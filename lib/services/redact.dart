// Removes personal identifiers from text before it is sent to an AI service.
// Employer ABNs are kept: they are public and are used to match payslips to
// jobs. Amounts, dates and names of shops or employers are kept too.

final List<(RegExp, String)> _rules = [
  // Emails.
  (RegExp(r'[\w.+-]+@[\w-]+(\.[\w-]+)+'), '[email]'),
  // Card numbers: 13-19 digits, optionally grouped.
  (RegExp(r'\b(?:\d[ -]?){12,18}\d\b'), '[card number]'),
  // Aadhaar: 12 digits as 4-4-4.
  (RegExp(r'\b\d{4}[ -]\d{4}[ -]\d{4}\b'), '[Aadhaar]'),
  // PAN (India): ABCDE1234F.
  (RegExp(r'\b[A-Z]{5}\d{4}[A-Z]\b'), '[PAN]'),
  // IFSC (India): ABCD0123456.
  (RegExp(r'\b[A-Z]{4}0[A-Z0-9]{6}\b'), '[IFSC]'),
  // Tax file number, with or without its label: 123 456 789 / 123-456-789.
  (RegExp(r'\b(TFN|tax file (no\.?|number))\s*[:#]?\s*\d[\d -]{7,10}\d', caseSensitive: false),
      '[TFN]'),
  (RegExp(r'\b\d{3}[ -]\d{3}[ -]\d{3}\b'), '[TFN]'),
  // Account numbers after a label (bank, super member numbers, customer IDs).
  (RegExp(
          r'\b(acc(oun)?t|a/c|member|customer|client|employee)\s*(no\.?|number|#|id)?\s*[:#]?\s*[A-Z]{0,3}\d[\d -]{4,16}\d',
          caseSensitive: false),
      '[account number]'),
  // BSB: 062-000 or 062 000 after "BSB".
  (RegExp(r'\bBSB\s*[:#]?\s*\d{3}[ -]?\d{3}', caseSensitive: false), '[BSB]'),
  (RegExp(r'\b\d{3}-\d{3}\b'), '[BSB]'),
  // Phone numbers: Australian and Indian mobiles and landlines.
  (RegExp(r'(\+61\s?|\b0)[2-478](\s?\d){8}\b'), '[phone]'),
  (RegExp(r'(\+91[\s-]?|\b)[6-9]\d{4}\s?\d{5}\b'), '[phone]'),
  // Long bare digit runs (9+ digits, no decimals): reference and account
  // numbers. Amounts with commas or decimals are not affected.
  (RegExp(r'(?<![\d.,])\d{9,}(?![\d.,])'), '[number]'),
];

// ABNs: "ABN 12 345 678 901", "ABN: 12345678901", or bare "12 345 678 901".
final _abn = RegExp(
    r'\bABN\s*[:#]?\s*\d{2}\s?\d{3}\s?\d{3}\s?\d{3}\b|\b\d{2} \d{3} \d{3} \d{3}\b',
    caseSensitive: false);

/// [text] with tax file numbers, bank, card, Aadhaar and PAN numbers, phone
/// numbers and emails replaced by labels like "[TFN]". Employer ABNs stay.
String redact(String text) {
  // Set ABNs aside so the number rules below can't cut into them.
  final kept = <String>[];
  var t = text.replaceAllMapped(_abn, (m) {
    kept.add(m.group(0)!);
    return '\u0000${kept.length - 1}\u0000';
  });
  for (final (re, label) in _rules) {
    t = t.replaceAll(re, label);
  }
  return t.replaceAllMapped(
      RegExp('\u0000(\\d+)\u0000'), (m) => kept[int.parse(m.group(1)!)]);
}
