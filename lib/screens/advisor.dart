import 'package:flutter/material.dart';

import '../main.dart' show ProfileMenu;
import '../models.dart';
import '../services/claude_service.dart';
import '../services/local_llm_service.dart';
import '../services/statement_summary.dart';
import '../state.dart';
import '../widgets/markdown_text.dart';
import 'transactions.dart' show pickAndImportStatement;

const _systemPrompt = '''
You are PaisaPilot, a cross-border personal finance planner for Indians living and working in Australia.
You know Australian resident income tax, the Medicare levy and Medicare Entitlement Statements, temporary-resident rules
(temporary residents do not declare most foreign income), part-year PAYG refunds, superannuation,
Indian NRE / NRO / FCNR accounts, repatriation rules, remittance costs, Indian education loans (Credila, SBI, etc.),
NRI taxation under India's Income-tax Act 2025 (ITR-2, old vs new regime, no resident rebate for NRIs, TDS on NRO interest),
the India-Australia DTAA (15% cap on interest with a TRC and Form 10F), NRI home loans and buying property in India for parents.
The snapshot's tax figures are the app's estimates; treat them as estimates.

How to answer:
- Use the user's real numbers from the FINANCIAL SNAPSHOT below, in both AUD and INR.
- The snapshot includes APP-CALCULATED figures (EMIs, payoff times, savings needed, tax estimates). Quote those; do not
  recalculate them or assume different interest rates. If a figure you need is missing, say which PaisaPilot screen to
  fill in (e.g. "Plan → Loan: enter the interest rate") instead of guessing.
- If the user attached a bank statement, analyse it: where the money goes, unusual or large items, recurring payments,
  and what it means for their goals. Give 3-5 specific actions.
- Be direct and concise. Give a recommendation and the main trade-off, then concrete next steps.
- If a goal is not achievable, say so plainly and give the closest realistic plan.
- Never invent current interest rates, exchange rates or tax thresholds beyond the snapshot. If something must be checked, say what and where.
- For decisions with legal or tax consequences (property ownership structure, DTAA claims, residency status) recommend confirming with an Australian registered tax agent or an Indian CA.
- You are a planning assistant, not a licensed financial adviser.

Format (rendered on a phone screen):
- Start with a one or two sentence answer. Then short sections with "## " headings.
- Use bullet points and **bold** for key numbers. At most one small table (max 4 columns).
- No emojis, no long preambles. Keep it under about 300 words unless asked for detail.
''';

class AdvisorScreen extends StatefulWidget {
  const AdvisorScreen({super.key});
  @override
  State<AdvisorScreen> createState() => _AdvisorScreenState();
}

class _AdvisorScreenState extends State<AdvisorScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  bool _busy = false;
  // Statement waiting to be sent with the next message.
  String? _attachLabel;
  String? _attachContext;

  static const _suggestions = [
    'Can I clear my loan in 2 years? If not, what is realistic?',
    'How should I split my surplus between the loan and the home fund?',
    'Where am I overspending compared with my budgets?',
    'Should I keep money in NRE FD or pay the loan faster?',
    'How much do I need saved before I can buy the home for my parents?',
    'What do I need to file in Australia and India this year, and by when?',
    'Will I get a tax refund in Australia, and what should I do with it?',
    'Analyse my spending this month and tell me where to cut back.',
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
            'Statement attached and imported into ${acc?.name ?? 'the account'} (${r.added} new). Ask a question or just tap send.')));
  }

  Future<void> _send(AppState s, String text) async {
    var q = text.trim();
    if (_busy) return;
    if (q.isEmpty && _attachContext == null) return;
    if (q.isEmpty) {
      q = 'Analyse this statement: where is my money going, anything unusual, and what should I change for my goals?';
    }
    final history = s.chats.putIfAbsent(s.activeId, () => []);
    history.add(ChatMsg('user', q,
        attachment: _attachLabel, context: _attachContext));
    _input.clear();
    setState(() {
      _busy = true;
      _attachLabel = null;
      _attachContext = null;
    });
    s.save();
    _jump();
    try {
      // Free plans have small per-minute token limits, so send fewer turns.
      final maxTurns = s.aiProvider == 'local' ? 8 : 20;
      final recent = history.length > maxTurns
          ? history.sublist(history.length - maxTurns)
          : history;
      final trimmed = <ChatMsg>[];
      for (int i = 0; i < recent.length; i++) {
        // Only the latest two messages carry attached statement summaries.
        trimmed.add(i >= recent.length - 2 ? recent[i] : recent[i].withoutContext());
      }
      while (trimmed.isNotEmpty && trimmed.first.role != 'user') {
        trimmed.removeAt(0);
      }
      final system =
          '$_systemPrompt\n\nFINANCIAL SNAPSHOT\n${s.advisorContext()}';
      final answer = s.aiProvider == 'local'
          ? await LocalLlmService.chat(
              baseUrl: s.localBaseUrl,
              model: s.localModel,
              apiKey: s.localApiKey,
              system: system,
              history: trimmed,
            )
          : await ClaudeService.chat(
              apiKey: s.apiKey,
              model: s.model,
              system: system,
              history: trimmed,
            );
      history.add(ChatMsg('assistant', answer));
    } catch (e) {
      history.add(ChatMsg('assistant', '⚠️ $e'));
    }
    if (mounted) setState(() => _busy = false);
    s.save();
    _jump();
  }

  void _jump() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final history = s.chats[s.activeId] ?? const <ChatMsg>[];
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('AI advisor'),
        actions: [
          IconButton(
            tooltip: 'Clear chat',
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: history.isEmpty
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
          Container(
            width: double.infinity,
            color: cs.tertiaryContainer,
            padding: const EdgeInsets.all(12),
            child: Text(
                'Add your free Groq key in Settings → AI advisor to chat (get one at console.groq.com/keys). The planners work without it.',
                style: TextStyle(color: cs.onTertiaryContainer)),
          ),
        Expanded(
          child: history.isEmpty
              ? ListView(padding: const EdgeInsets.all(16), children: [
                  Text(
                      'Ask anything about your money. The advisor sees your salary, spending, accounts and goals for "${s.p.name}".',
                      style: Theme.of(context).textTheme.bodyLarge),
                  const SizedBox(height: 16),
                  for (final q in _suggestions)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: ActionChip(
                          label: Text(q), onPressed: () => _send(s, q)),
                    ),
                ])
              : ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.all(12),
                  itemCount: history.length + (_busy ? 1 : 0),
                  itemBuilder: (_, i) {
                    if (i == history.length) {
                      return const Padding(
                        padding: EdgeInsets.all(12),
                        child: Align(
                            alignment: Alignment.centerLeft,
                            child: SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(strokeWidth: 2))),
                      );
                    }
                    final m = history[i];
                    final mine = m.role == 'user';
                    return Align(
                      alignment:
                          mine ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        constraints: BoxConstraints(
                            maxWidth: MediaQuery.of(context).size.width *
                                (mine ? 0.8 : 0.94)),
                        margin: const EdgeInsets.symmetric(vertical: 6),
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                        decoration: BoxDecoration(
                          color: mine
                              ? cs.primaryContainer
                              : Theme.of(context).cardTheme.color,
                          borderRadius: BorderRadius.only(
                            topLeft: const Radius.circular(20),
                            topRight: const Radius.circular(20),
                            bottomLeft: Radius.circular(mine ? 20 : 6),
                            bottomRight: Radius.circular(mine ? 6 : 20),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (m.attachment != null)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Row(mainAxisSize: MainAxisSize.min, children: [
                                  const Icon(Icons.attach_file_rounded, size: 16),
                                  const SizedBox(width: 4),
                                  Flexible(
                                      child: Text(m.attachment!,
                                          style: const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600))),
                                ]),
                              ),
                            mine ? SelectableText(m.text) : MarkdownText(m.text),
                          ],
                        ),
                      ),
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
            padding: const EdgeInsets.fromLTRB(8, 4, 12, 8),
            child: Row(children: [
              IconButton(
                tooltip: 'Attach bank statement (CSV)',
                icon: const Icon(Icons.attach_file_rounded),
                onPressed: _busy ? null : () => _attach(s),
              ),
              Expanded(
                child: TextField(
                  controller: _input,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (v) => _send(s, v),
                  decoration: InputDecoration(
                    hintText: _attachLabel != null
                        ? 'Ask about this statement, or just send'
                        : 'Ask about your loan, home, spending…',
                    isDense: true,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: _busy ? null : () => _send(s, _input.text),
                icon: const Icon(Icons.send),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}
