import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/openrouter_auth.dart';
import '../state.dart';

/// Signs in with the user's own OpenRouter account. Returns true when done.
Future<bool> signInWithOpenRouter(BuildContext context, AppState s) async {
  final messenger = ScaffoldMessenger.of(context);
  // Computers get the redirect straight back; phones may pause the app while
  // the browser is open, so the user pastes the code OpenRouter shows.
  final loopback = Platform.isMacOS || Platform.isWindows || Platform.isLinux;
  OpenRouterLogin login;
  try {
    login = await OpenRouterLogin.start(loopback: loopback);
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Could not start sign-in: $e')));
    return false;
  }
  if (!await launchUrl(login.authUrl, mode: LaunchMode.externalApplication)) {
    await login.close();
    messenger.showSnackBar(
        const SnackBar(content: Text('Could not open the browser.')));
    return false;
  }
  if (!context.mounted) {
    await login.close();
    return false;
  }
  final code = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _CodeDialog(login: login, loopback: loopback),
  );
  await login.close();
  if (code == null || code.trim().isEmpty) return false;
  try {
    final key = await login.exchange(code);
    s.openRouterKey = key;
    s.aiProvider = 'openrouter';
    s.save();
    s.openRouterModel = await pickFreeModel();
    s.save();
    messenger.showSnackBar(SnackBar(
        content: Text('Signed in to OpenRouter. Using ${s.openRouterModel}.')));
    return true;
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('$e')));
    return false;
  }
}

class _CodeDialog extends StatefulWidget {
  final OpenRouterLogin login;
  final bool loopback;
  const _CodeDialog({required this.login, required this.loopback});
  @override
  State<_CodeDialog> createState() => _CodeDialogState();
}

class _CodeDialogState extends State<_CodeDialog> {
  final _code = TextEditingController();
  bool _paste = false;

  @override
  void initState() {
    super.initState();
    _paste = !widget.loopback;
    if (widget.loopback) {
      widget.login.waitForCode().then((c) {
        if (mounted) Navigator.pop(context, c);
      }, onError: (_) {});
    }
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Sign in with OpenRouter'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
              'Log in (or create a free account) in the browser, then approve PaisaPilot. '
              'PaisaPilot never sees your password.'),
          const SizedBox(height: 16),
          if (!_paste) ...[
            const Row(children: [
              SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2)),
              SizedBox(width: 12),
              Expanded(child: Text('Waiting for you to approve in the browser…')),
            ]),
            const SizedBox(height: 8),
            TextButton(
                onPressed: () => setState(() => _paste = true),
                child: const Text('The browser shows a code instead')),
          ] else
            TextField(
              controller: _code,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Code from OpenRouter',
                helperText: 'Copy the code shown after you approve, then paste it here.',
                border: OutlineInputBorder(),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        if (_paste)
          FilledButton(
              onPressed: () => Navigator.pop(context, _code.text.trim()),
              child: const Text('Continue')),
      ],
    );
  }
}
