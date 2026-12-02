import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../state.dart';

/// Shown at the top of the app when a newer release exists on GitHub.
class UpdateBanner extends StatelessWidget {
  const UpdateBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (!s.showUpdateBanner) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.primaryContainer,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(children: [
            Icon(Icons.system_update, color: cs.onPrimaryContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text('PaisaPilot ${s.update!.version} is available',
                  style: TextStyle(
                      color: cs.onPrimaryContainer,
                      fontWeight: FontWeight.w600)),
            ),
            TextButton(
                onPressed: s.dismissUpdate, child: const Text('Later')),
            FilledButton(
                onPressed: () => showUpdateDetails(context),
                child: const Text('View')),
          ]),
        ),
      ),
    );
  }
}

Future<void> showUpdateDetails(BuildContext context) async {
  final s = AppScope.of(context);
  final u = s.update;
  if (u == null) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Version ${u.version}'),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('You have $kAppVersion.',
                style: Theme.of(ctx).textTheme.bodySmall),
            const SizedBox(height: 12),
            Text(u.notes.isEmpty ? 'No release notes.' : u.notes),
            const SizedBox(height: 12),
            Text(
              Platform.isMacOS
                  ? 'The zip downloads in your browser. Open it and drag PaisaPilot into Applications, replacing the old copy. Your data stays.'
                  : 'The APK downloads in your browser. Open it and tap Install. Your data stays: the new version installs over the old one.',
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            s.dismissUpdate();
            Navigator.pop(ctx);
          },
          child: const Text('Skip this version'),
        ),
        FilledButton.icon(
          icon: const Icon(Icons.download),
          label: const Text('Download'),
          onPressed: () async {
            final ok = await launchUrl(Uri.parse(u.downloadUrl ?? u.pageUrl),
                mode: LaunchMode.externalApplication);
            if (ctx.mounted) {
              Navigator.pop(ctx);
              if (!ok) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text('Could not open the browser. Go to ${u.pageUrl}')));
              }
            }
          },
        ),
      ],
    ),
  );
}
