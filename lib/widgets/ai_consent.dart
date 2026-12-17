import 'package:flutter/material.dart';

import '../state.dart';

/// Which AI service the consent is for. A different server needs new consent.
String aiConsentKey(AppState s) => switch (s.effectiveProvider) {
      'local' => 'local:${Uri.tryParse(s.localBaseUrl)?.host ?? s.localBaseUrl}',
      final p => p,
    };

/// Asks once per AI service before any of the user's data is sent to it.
/// Returns true when the user agreed (now or before).
Future<bool> ensureAiConsent(BuildContext context, AppState s) async {
  final key = aiConsentKey(s);
  if (s.aiConsent.contains(key)) return true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.shield_outlined),
      title: const Text('Before you use the AI'),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Your questions are answered by ${s.aiCompany}. To answer them, PaisaPilot sends:'),
            const SizedBox(height: 8),
            const Text('• your question and the chat so far\n'
                '• a summary of your finances: pay, spending totals, loan and goals\n'
                '• payslips or statements you choose to upload'),
            const SizedBox(height: 8),
            const Text(
                'Before anything is sent, PaisaPilot removes tax file numbers, bank, card, Aadhaar and PAN numbers, phone numbers and emails. '
                'Your data may be processed outside Australia, under that service\'s privacy policy.'),
            const SizedBox(height: 8),
            const Text(
                'Nothing is sent until you ask something, and the AI can\'t change your data: you confirm every change.'),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Not now')),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('I agree')),
      ],
    ),
  );
  if (ok == true) {
    s.aiConsent.add(key);
    s.save();
    return true;
  }
  return false;
}
