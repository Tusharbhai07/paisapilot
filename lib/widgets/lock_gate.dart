// Covers the app with a lock screen:
// - when App lock is on: at launch, and after 1 minute in the background
//   (Face ID / Touch ID / fingerprint, or the device passcode);
// - when the encrypted data file can't be unlocked (keychain refused).

import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';

import '../state.dart';

final _auth = LocalAuthentication();

/// Asks for Face ID / Touch ID / fingerprint or the device passcode.
/// Returns false if cancelled, or if the device has no lock at all.
Future<bool> confirmOwner(String reason) async {
  try {
    if (!await _auth.isDeviceSupported()) return false;
    return await _auth.authenticate(
      localizedReason: reason,
      options: const AuthenticationOptions(stickyAuth: true),
    );
  } catch (_) {
    return false;
  }
}

class LockGate extends StatefulWidget {
  final Widget child;
  const LockGate({super.key, required this.child});
  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> with WidgetsBindingObserver {
  bool _locked = true; // until the first unlock, when App lock is on
  bool _asking = false;
  DateTime? _leftAt;

  static const _grace = Duration(minutes: 1);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState st) {
    if (st == AppLifecycleState.paused || st == AppLifecycleState.hidden) {
      // The system's own unlock prompt also hides the app: don't count that.
      if (!_asking) _leftAt ??= DateTime.now();
    } else if (st == AppLifecycleState.resumed) {
      final left = _leftAt;
      _leftAt = null;
      if (left != null && DateTime.now().difference(left) > _grace) {
        setState(() => _locked = true);
      }
    }
  }

  Future<void> _unlock() async {
    if (_asking) return;
    setState(() => _asking = true);
    final ok = await confirmOwner('Unlock PaisaPilot');
    if (!mounted) return;
    setState(() {
      _asking = false;
      if (ok) _locked = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (s.storageLocked) return const _StorageLocked();
    if (!s.loaded || !s.appLock || !_locked) return widget.child;
    if (!_asking) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _locked && !_asking && _leftAt == null) _unlock();
      });
    }
    return _LockScreen(asking: _asking, onUnlock: _unlock);
  }
}

class _LockScreen extends StatelessWidget {
  final bool asking;
  final VoidCallback onUnlock;
  const _LockScreen({required this.asking, required this.onUnlock});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.lock_outline_rounded, size: 56, color: cs.primary),
            const SizedBox(height: 16),
            Text('PaisaPilot is locked',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text('Unlock with Face ID, Touch ID, fingerprint or your passcode.',
                textAlign: TextAlign.center,
                style: TextStyle(color: cs.onSurfaceVariant)),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: asking ? null : onUnlock,
              icon: const Icon(Icons.fingerprint),
              label: const Text('Unlock'),
            ),
          ]),
        ),
      ),
    );
  }
}

class _StorageLocked extends StatefulWidget {
  const _StorageLocked();
  @override
  State<_StorageLocked> createState() => _StorageLockedState();
}

class _StorageLockedState extends State<_StorageLocked> {
  bool _busy = false;
  bool _confirmReset = false;

  Future<void> _run(Future<void> Function() f) async {
    setState(() => _busy = true);
    await f();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.enhanced_encryption_outlined, size: 56, color: cs.primary),
              const SizedBox(height: 16),
              Text('Your data is locked',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(
                  'PaisaPilot keeps your data encrypted, and its key is in your keychain. '
                  'The keychain did not let the app in. On a Mac, choose "Always Allow" when asked, '
                  'and enter your Mac login password if prompted. Your data is safe and unchanged.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: cs.onSurfaceVariant)),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _busy ? null : () => _run(s.retryUnlock),
                icon: const Icon(Icons.refresh),
                label: const Text('Try again'),
              ),
              const SizedBox(height: 24),
              if (!_confirmReset)
                TextButton(
                  onPressed: _busy ? null : () => setState(() => _confirmReset = true),
                  child: const Text('Start fresh instead'),
                )
              else ...[
                Text(
                    'This starts with empty data (you can then restore a backup). '
                    'The locked file is kept, renamed, not deleted.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: cs.error)),
                const SizedBox(height: 8),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  TextButton(
                      onPressed: () => setState(() => _confirmReset = false),
                      child: const Text('Cancel')),
                  const SizedBox(width: 8),
                  FilledButton.tonal(
                      onPressed: _busy ? null : () => _run(s.setAsideLockedData),
                      child: const Text('Start fresh')),
                ]),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}
