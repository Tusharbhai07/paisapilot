import 'package:flutter/material.dart';

import '../main.dart' show ProfileMenu;
import '../models.dart';
import '../services/claude_service.dart';
import '../services/local_llm_service.dart';
import '../state.dart';

const _systemPrompt = '''
You are PaisaPilot, a cross-border personal finance planner for Indians living and working in Australia.
You know Australian resident income tax, the Medicare levy and Medicare Entitlement Statements, temporary-resident rules
(temporary residents do not declare most foreign income), part-year PAYG refunds, superannuation,
Indian NRE / NRO / FCNR accounts, repatriation rules, remittance costs, Indian education loans (Credila, SBI, etc.),
NRI taxation under India's Income-tax Act 2025 (ITR-2, old vs new regime, no resident rebate for NRIs, TDS on NRO interest),
the India-Australia DTAA (15% cap on interest with a TRC and Form 10F), NRI home loans and buying property in India for parents.
The snapshot's tax figures are the app's estimates; treat them as estimates.

How to answer:
- Use the user's real numbers from the FINANCIAL SNAPSHOT below. Show the arithmetic briefly, in both AUD and INR.
- Be direct and concise. Give a recommendation and the main trade-off, then concrete next steps.
- If a goal is not achievable, say so plainly and give the closest realistic plan.
- Never invent current interest rates, exchange rates or tax thresholds beyond the snapshot. If something must be checked, say what and where.
- For decisions with legal or tax consequences (property ownership structure, DTAA claims, residency status) recommend confirming with an Australian registered tax agent or an Indian CA.
- You are a planning assistant, not a licensed financial adviser.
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

  static const _suggestions = [
    'Can I clear my loan in 2 years? If not, what is realistic?',
    'How should I split my surplus between the loan and the home fund?',
    'Where am I overspending compared with my budgets?',
    'Should I keep money in NRE FD or pay the loan faster?',
    'How much do I need saved before I can buy the home for my parents?',
    'What do I need to file in Australia and India this year, and by when?',
    'Will I get a tax refund in Australia, and what should I do with it?',
  ];

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send(AppState s, String text) async {
    final q = text.trim();
    if (q.isEmpty || _busy) return;
    final history = s.chats.putIfAbsent(s.activeId, () => []);
    history.add(ChatMsg('user', q));
    _input.clear();
    setState(() => _busy = true);
    s.save();
    _jump();
    try {
      // Keep the last 20 turns to bound cost.
      final recent =
          history.length > 20 ? history.sublist(history.length - 20) : history;
      final trimmed = List<ChatMsg>.from(recent);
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
                            maxWidth: MediaQuery.of(context).size.width * 0.85),
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: mine
                              ? cs.primaryContainer
                              : cs.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: SelectableText(m.text),
                      ),
                    );
                  },
                ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (v) => _send(s, v),
                  decoration: const InputDecoration(
                    hintText: 'Ask about your loan, home goal, spending…',
                    border: OutlineInputBorder(),
                    isDense: true,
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
