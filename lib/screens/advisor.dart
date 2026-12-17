import 'package:flutter/material.dart';

import '../main.dart' show ProfileMenu;
import '../models.dart';
import '../services/bot.dart';
import '../services/statement_summary.dart';
import '../state.dart';
import '../widgets/ai_consent.dart';
import '../widgets/markdown_text.dart';
import '../widgets/openrouter_signin.dart';
import 'settings.dart' show SettingsScreen;
import 'transactions.dart' show pickAndImportStatement;

class AdvisorScreen extends StatefulWidget {
  const AdvisorScreen({super.key});
  @override
  State<AdvisorScreen> createState() => _AdvisorScreenState();
}

class _Suggestion {
  final IconData icon;
  final String label;
  final String prompt;
  const _Suggestion(this.icon, this.label, this.prompt);
}

class _AdvisorScreenState extends State<AdvisorScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  bool _busy = false;
  String _status = '';
  // Statement waiting to be sent with the next message.
  String? _attachLabel;
  String? _attachContext;

  static const _suggestions = [
    _Suggestion(Icons.school_outlined, 'Clear my loan faster',
        'How fast can I clear my education loan, and what if I paid an extra A\$500 a month?'),
    _Suggestion(Icons.receipt_long_outlined, 'Will I get a tax refund?',
        'Will I get a tax refund this year, and roughly how much?'),
    _Suggestion(Icons.pie_chart_outline, 'Where is my money going?',
        'Analyse my spending this month against my budgets and tell me where to cut back.'),
    _Suggestion(Icons.home_outlined, 'Home for my parents',
        'How much do I need to save each month to buy the home for my parents on time?'),
    _Suggestion(Icons.calendar_month_outlined, 'Split my next pay',
        'How should I split my next pay between living costs, the loan and savings?'),
    _Suggestion(Icons.work_outline, 'Compare a job offer',
        'What would I take home from a A\$95,000 job offer, paid fortnightly?'),
    _Suggestion(Icons.edit_note_outlined, 'Record a purchase',
        'Add A\$45 groceries at Coles today.'),
    _Suggestion(Icons.event_outlined, 'What is due soon?',
        'What do I need to file or pay in Australia and India in the next few months?'),
  ];

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _attach(AppState s) async {
    final r = await pickAndImportStatement(context);
    if (r == null || !mounted) return;
    final acc = s.p.accountById(r.accountId);
    setState(() {
      _attachLabel = '${r.fileName} · ${r.txns.length} transactions';
      _attachContext = summariseStatement(
          r.txns, acc?.name ?? 'account', acc?.currency ?? 'AUD');
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            'Statement imported into ${acc?.name ?? 'the account'} (${r.added} new). Ask a question or just tap send.')));
  }

  Future<void> _send(AppState s, String text) async {
    var q = text.trim();
    if (_busy) return;
    if (q.isEmpty && _attachContext == null) return;
    if (!await ensureAiConsent(context, s)) return;
    if (q.isEmpty) {
      q = 'Analyse this statement: where is my money going, anything unusual, and what should I change for my goals?';
    }
    final history = s.chats.putIfAbsent(s.activeId, () => []);
    history.add(ChatMsg('user', q, attachment: _attachLabel, context: _attachContext));
    _input.clear();
    setState(() {
      _attachLabel = null;
      _attachContext = null;
    });
    s.save();
    await _answer(s, history);
  }

  Future<void> _answer(AppState s, List<ChatMsg> history) async {
    setState(() {
      _busy = true;
      _status = 'Thinking…';
    });
    _jump();
    ChatMsg reply;
    try {
      reply = await Bot.reply(s, history, onStatus: (t) {
        if (mounted) setState(() => _status = t);
      });
    } catch (e) {
      reply = ChatMsg('assistant', '$e', error: true);
    }
    history.add(reply);
    if (mounted) setState(() => _busy = false);
    s.save();
    _jump();
  }

  /// Sends the last question again after an error.
  void _retry(AppState s, List<ChatMsg> history) {
    if (_busy) return;
    while (history.isNotEmpty && history.last.error) {
      history.removeLast();
    }
    if (history.isEmpty || history.last.role != 'user') return;
    _answer(s, history);
  }

  void _confirm(AppState s, BotAction a, bool yes) {
    setState(() {
      if (yes) {
        applyAction(s, a);
      } else {
        a.status = 'cancelled';
      }
    });
    s.save();
  }

  void _jump() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  void _openSettings() => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => const SettingsScreen()));

  void _pickAi(AppState s) {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.hub_outlined),
            title: const Text('OpenRouter (free, sign in)'),
            subtitle: Text(s.openRouterKey.trim().isEmpty
                ? 'Sign in with your own account · no key needed'
                : 'Signed in · ${s.openRouterModel}'),
            trailing: s.effectiveProvider == 'openrouter'
                ? const Icon(Icons.check_circle)
                : null,
            onTap: () async {
              Navigator.pop(ctx);
              if (s.openRouterKey.trim().isEmpty) {
                await signInWithOpenRouter(context, s);
              } else {
                s.aiProvider = 'openrouter';
                s.save();
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.bolt_outlined),
            title: const Text('Groq (your key)'),
            subtitle: Text(s.localApiKey.trim().isEmpty
                ? 'Needs a free key from console.groq.com/keys'
                : 'Key saved · ${s.localModel}'),
            trailing: s.effectiveProvider == 'local' && s.usingGroq
                ? const Icon(Icons.check_circle)
                : null,
            onTap: () {
              s.aiProvider = 'local';
              s.save();
              Navigator.pop(ctx);
            },
          ),
          ListTile(
            leading: const Icon(Icons.auto_awesome_outlined),
            title: const Text('Claude (your own key)'),
            subtitle: Text(s.apiKey.trim().isEmpty
                ? 'Needs an Anthropic API key · paid per use'
                : 'Key saved · reads photos and scans too'),
            trailing: s.effectiveProvider == 'claude'
                ? const Icon(Icons.check_circle)
                : null,
            onTap: () {
              s.aiProvider = 'claude';
              s.save();
              Navigator.pop(ctx);
            },
          ),
          ListTile(
            leading: const Icon(Icons.settings_outlined),
            title: const Text('Keys and models'),
            subtitle: const Text('Settings → AI advisor'),
            onTap: () {
              Navigator.pop(ctx);
              _openSettings();
            },
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final history = s.chats[s.activeId] ?? const <ChatMsg>[];
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Row(children: [
          const _BotAvatar(size: 34),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Advisor'),
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => _pickAi(s),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: s.advisorReady ? Colors.green : cs.error),
                  ),
                  const SizedBox(width: 5),
                  Text(s.advisorReady ? s.aiName : 'Not set up',
                      style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
                  Icon(Icons.expand_more, size: 14, color: cs.onSurfaceVariant),
                ]),
              ),
            ]),
          ),
        ]),
        actions: [
          IconButton(
            tooltip: 'New chat',
            icon: const Icon(Icons.add_comment_outlined),
            onPressed: history.isEmpty || _busy
                ? null
                : () {
                    s.chats.remove(s.activeId);
                    s.save();
                  },
          ),
          const ProfileMenu(),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(children: [
        if (!s.advisorReady)
          _SetupBanner(
              onSignIn: () => signInWithOpenRouter(context, s),
              onPick: () => _pickAi(s)),
        Expanded(
          child: history.isEmpty
              ? _Welcome(
                  name: s.p.name,
                  suggestions: _suggestions,
                  onPick: (q) => _send(s, q))
              : ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                  itemCount: history.length + (_busy ? 1 : 0),
                  itemBuilder: (_, i) {
                    if (i == history.length) return _Typing(_status);
                    final m = history[i];
                    if (m.role == 'user') return _UserBubble(m);
                    return _BotMessage(
                      m,
                      onConfirm: (a, yes) => _confirm(s, a, yes),
                      onRetry: i == history.length - 1 && m.error
                          ? () => _retry(s, history)
                          : null,
                      onSettings: _openSettings,
                    );
                  },
                ),
        ),
        if (_attachLabel != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: InputChip(
                avatar: const Icon(Icons.description_rounded, size: 18),
                label: Text(_attachLabel!),
                onDeleted: () => setState(() {
                  _attachLabel = null;
                  _attachContext = null;
                }),
              ),
            ),
          ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            child: Container(
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(28),
              ),
              padding: const EdgeInsets.fromLTRB(4, 4, 6, 4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                IconButton(
                  tooltip: 'Attach bank statement (CSV)',
                  icon: const Icon(Icons.attach_file_rounded),
                  onPressed: _busy ? null : () => _attach(s),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: TextField(
                      controller: _input,
                      minLines: 1,
                      maxLines: 5,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (v) => _send(s, v),
                      decoration: InputDecoration(
                        hintText: _attachLabel != null
                            ? 'Ask about this statement, or just send'
                            : 'Ask, or tell me what to record…',
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 4, vertical: 10),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton.filled(
                  tooltip: 'Send',
                  onPressed: _busy ? null : () => _send(s, _input.text),
                  icon: const Icon(Icons.arrow_upward_rounded),
                ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

// ------------------------------------------------------------------ pieces

class _BotAvatar extends StatelessWidget {
  final double size;
  const _BotAvatar({this.size = 28});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: [cs.primary, cs.tertiary],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Icon(Icons.auto_awesome, size: size * 0.55, color: cs.onPrimary),
    );
  }
}

class _SetupBanner extends StatelessWidget {
  final VoidCallback onSignIn, onPick;
  const _SetupBanner({required this.onSignIn, required this.onPick});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.tertiaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Sign in to start chatting',
            style: TextStyle(
                fontWeight: FontWeight.w700, color: cs.onTertiaryContainer)),
        const SizedBox(height: 4),
        Text(
            'Sign in with a free OpenRouter account: no API key needed, and your password never touches PaisaPilot.',
            style: TextStyle(color: cs.onTertiaryContainer)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          FilledButton.tonal(onPressed: onSignIn, child: const Text('Sign in with OpenRouter')),
          TextButton(onPressed: onPick, child: const Text('Other options')),
        ]),
      ]),
    );
  }
}

class _Welcome extends StatelessWidget {
  final String name;
  final List<_Suggestion> suggestions;
  final void Function(String) onPick;
  const _Welcome(
      {required this.name, required this.suggestions, required this.onPick});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 24, 16, 16), children: [
      const Center(child: _BotAvatar(size: 56)),
      const SizedBox(height: 14),
      Text('Hi${name.trim().isEmpty ? '' : ' ${name.trim().split(' ').first}'}, how can I help?',
          textAlign: TextAlign.center,
          style: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      Text(
          'I can see your pay, spending, loan and goals, run the app\'s calculators, and record things for you. You confirm every change.',
          textAlign: TextAlign.center,
          style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
      const SizedBox(height: 22),
      LayoutBuilder(builder: (context, c) {
        final cols = c.maxWidth > 560 ? 2 : 1;
        final w = (c.maxWidth - (cols - 1) * 10) / cols;
        return Wrap(spacing: 10, runSpacing: 10, children: [
          for (final x in suggestions)
            SizedBox(
              width: w,
              child: Material(
                color: cs.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => onPick(x.prompt),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(children: [
                      Icon(x.icon, color: cs.primary),
                      const SizedBox(width: 12),
                      Expanded(
                          child: Text(x.label,
                              style: const TextStyle(fontWeight: FontWeight.w600))),
                      Icon(Icons.arrow_forward, size: 16, color: cs.onSurfaceVariant),
                    ]),
                  ),
                ),
              ),
            ),
        ]);
      }),
    ]);
  }
}

class _UserBubble extends StatelessWidget {
  final ChatMsg m;
  const _UserBubble(this.m);
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.78),
        margin: const EdgeInsets.fromLTRB(40, 8, 0, 8),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        decoration: BoxDecoration(
          color: cs.primary,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(20),
            topRight: Radius.circular(20),
            bottomLeft: Radius.circular(20),
            bottomRight: Radius.circular(6),
          ),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (m.attachment != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.attach_file_rounded, size: 16, color: cs.onPrimary),
                const SizedBox(width: 4),
                Flexible(
                    child: Text(m.attachment!,
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: cs.onPrimary))),
              ]),
            ),
          SelectableText(m.text, style: TextStyle(color: cs.onPrimary)),
        ]),
      ),
    );
  }
}

class _BotMessage extends StatelessWidget {
  final ChatMsg m;
  final void Function(BotAction, bool) onConfirm;
  final VoidCallback? onRetry;
  final VoidCallback onSettings;
  const _BotMessage(this.m,
      {required this.onConfirm, required this.onRetry, required this.onSettings});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final keyProblem = m.error &&
        (m.text.contains('key') || m.text.contains('Settings'));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const _BotAvatar(),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (m.error)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: cs.errorContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Icon(Icons.error_outline, size: 18, color: cs.onErrorContainer),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text(m.text,
                            style: TextStyle(color: cs.onErrorContainer))),
                  ]),
                  const SizedBox(height: 6),
                  Wrap(spacing: 8, children: [
                    if (onRetry != null)
                      TextButton.icon(
                          onPressed: onRetry,
                          icon: const Icon(Icons.refresh, size: 18),
                          label: const Text('Try again')),
                    if (keyProblem)
                      TextButton(
                          onPressed: onSettings, child: const Text('Open Settings')),
                  ]),
                ]),
              )
            else
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: MarkdownText(m.text),
              ),
            for (final a in m.actions)
              _ActionCard(a, onConfirm: (yes) => onConfirm(a, yes)),
            if (m.used.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(spacing: 6, runSpacing: 4, children: [
                  Icon(Icons.calculate_outlined, size: 14, color: cs.onSurfaceVariant),
                  for (final u in m.used)
                    Text(u, style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
                ]),
              ),
          ]),
        ),
      ]),
    );
  }
}

class _ActionCard extends StatelessWidget {
  final BotAction a;
  final void Function(bool) onConfirm;
  const _ActionCard(this.a, {required this.onConfirm});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final pending = a.status == 'pending';
    final (IconData icon, String label, Color color) = switch (a.status) {
      'done' => (Icons.check_circle, 'Saved', Colors.green),
      'cancelled' => (Icons.cancel_outlined, 'Cancelled', cs.onSurfaceVariant),
      'failed' => (Icons.error_outline, a.error ?? 'Could not save', cs.error),
      _ => (Icons.edit_note, 'Needs your OK', cs.primary),
    };
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: pending ? cs.primary.withValues(alpha: 0.6) : cs.outlineVariant),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 6),
          Flexible(
              child: Text(label,
                  style: TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w700, color: color))),
        ]),
        const SizedBox(height: 6),
        Text(a.summary, style: const TextStyle(fontWeight: FontWeight.w600)),
        if (pending) ...[
          const SizedBox(height: 10),
          Row(children: [
            FilledButton.icon(
                onPressed: () => onConfirm(true),
                icon: const Icon(Icons.check, size: 18),
                label: const Text('Confirm')),
            const SizedBox(width: 8),
            TextButton(onPressed: () => onConfirm(false), child: const Text('Cancel')),
          ]),
        ],
      ]),
    );
  }
}

class _Typing extends StatelessWidget {
  final String status;
  const _Typing(this.status);
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(children: [
        const _BotAvatar(),
        const SizedBox(width: 10),
        SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2, color: cs.primary)),
        const SizedBox(width: 10),
        Flexible(
            child: Text(status.isEmpty ? 'Thinking…' : status,
                style: TextStyle(color: cs.onSurfaceVariant))),
      ]),
    );
  }
}
