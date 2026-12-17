import 'package:flutter_test/flutter_test.dart';
import 'package:paisapilot/models.dart';
import 'package:paisapilot/services/bot.dart';
import 'package:paisapilot/services/bot_tools.dart';
import 'package:paisapilot/services/llm.dart';
import 'package:paisapilot/state.dart';

AppState _state() {
  final bank = Account(name: 'CommBank', kind: AccountKind.auBank, currency: 'AUD');
  final loanAcc = Account(
      name: 'Education loan',
      kind: AccountKind.loan,
      currency: 'INR',
      openingBalance: -3500000);
  final p = Profile(name: 'Test', accounts: [bank, loanAcc]);
  p.loan
    ..enabled = true
    ..balanceInr = 3500000
    ..annualRate = 0.11
    ..plannedMonthlyAud = 2000;
  p.txns.addAll([
    Txn(
        date: DateTime(2026, 12, 3),
        description: 'Coles',
        amount: -82.5,
        accountId: bank.id,
        category: 'Groceries'),
    Txn(
        date: DateTime(2026, 12, 5),
        description: 'Uber',
        amount: -24,
        accountId: bank.id,
        category: 'Transport'),
  ]);
  final s = AppState()
    ..profiles = [p]
    ..activeId = p.id
    ..audInr = 60;
  return s;
}

void main() {
  group('Provider messages', () {
    const cfg = LlmConfig(claude: true, baseUrl: '', model: 'm', apiKey: 'k');
    final convo = [
      const LlmMsg('user', 'Add groceries'),
      const LlmMsg('assistant', '', calls: [
        ToolCall('a', 'add_transaction', {'amount': 45}),
        ToolCall('b', 'set_budget', {'amount': 100}),
      ]),
      const LlmMsg('tool', 'ok 1', callId: 'a'),
      const LlmMsg('tool', 'ok 2', callId: 'b'),
    ];
    test('Claude: tool results share one user turn', () {
      final b = claudeBody(cfg, 'sys', convo, const [ToolSpec('t', 'd', {})], 100);
      final msgs = b['messages'] as List;
      expect(msgs, hasLength(3));
      expect((msgs[1]['content'] as List).map((x) => x['type']),
          ['tool_use', 'tool_use']);
      expect((msgs[2]['content'] as List), hasLength(2));
      expect(msgs[2]['content'][1]['tool_use_id'], 'b');
      expect(b['tools'][0]['input_schema'], isA<Map>());
    });
    test('OpenAI-compatible: tool calls and tool messages', () {
      final b = openAiBody(
          const LlmConfig(claude: false, baseUrl: 'x', model: 'openai/gpt-oss-120b', apiKey: ''),
          'sys',
          convo,
          const [ToolSpec('t', 'd', {})],
          100);
      final msgs = b['messages'] as List;
      expect(msgs.first['role'], 'system');
      expect(msgs[2]['tool_calls'][0]['function']['arguments'], '{"amount":45}');
      expect(msgs[3], {'role': 'tool', 'tool_call_id': 'a', 'content': 'ok 1'});
      expect(b['reasoning_effort'], 'low');
    });
    test('parsing replies', () {
      final o = parseOpenAi({
        'choices': [
          {
            'message': {
              'content': null,
              'tool_calls': [
                {
                  'id': 'c1',
                  'function': {'name': 'loan_scenario', 'arguments': '{"extra_monthly_aud":500}'}
                }
              ]
            }
          }
        ]
      });
      expect(o.calls.single.args['extra_monthly_aud'], 500);
      final c = parseClaude({
        'content': [
          {'type': 'text', 'text': 'Checking'},
          {'type': 'tool_use', 'id': 'x', 'name': 'tax_year_estimate', 'input': {}},
        ]
      });
      expect(c.text, 'Checking');
      expect(c.calls.single.name, 'tax_year_estimate');
    });
  });

  group('Tools', () {
    test('find transactions by category and text', () {
      final s = _state();
      final (r, _) = runTool(s, const ToolCall('1', 'find_transactions', {'category': 'Groceries'}));
      expect(r, contains('Coles'));
      expect(r, isNot(contains('Uber')));
      final (r2, _) = runTool(s, const ToolCall('2', 'find_transactions', {'text': 'uber'}));
      expect(r2, startsWith('1 transactions'));
    });
    test('loan calculator answers, extra payment is faster', () {
      final s = _state();
      final (r, a) = runTool(s,
          const ToolCall('1', 'loan_scenario', {'extra_monthly_aud': 500}));
      expect(a, isNull);
      expect(r, contains('"pays_off": true'));
      expect(r, contains('without_extra'));
    });
    test('changes are proposals until confirmed', () {
      final s = _state();
      final before = s.p.txns.length;
      final (r, a) = runTool(
          s,
          const ToolCall('1', 'add_transaction',
              {'amount': 45, 'category': 'groceries', 'description': 'Coles', 'date': '2026-12-16'}));
      expect(r, contains('tap Confirm'));
      expect(s.p.txns.length, before);
      expect(a!.summary, startsWith('Add spending: A\$45 · Groceries'));
      applyAction(s, a);
      expect(a.status, 'done');
      expect(s.p.txns.length, before + 1);
      final t = s.p.txns.last;
      expect(t.amount, -45);
      expect(t.category, 'Groceries');
      expect(t.accountId, s.p.accounts.first.id);
    });
    test('weekly budget is stored as a monthly amount', () {
      final s = _state();
      final (_, a) = runTool(s, const ToolCall('1', 'set_budget',
          {'category': 'Eating out', 'amount': 50, 'period': 'weekly'}));
      applyAction(s, a!);
      expect(s.p.budgets['Eating out'], closeTo(50 * 52 / 12, 0.001));
      expect(s.p.budgetPeriods['Eating out'], BudgetPeriod.weekly);
    });
    test('loan update keeps the loan account in step', () {
      final s = _state();
      final (_, a) = runTool(s, const ToolCall('1', 'update_loan',
          {'balance_inr': 3000000, 'annual_rate_percent': 10.5}));
      applyAction(s, a!);
      expect(s.p.loan.balanceInr, 3000000);
      expect(s.p.loan.annualRate, closeTo(0.105, 1e-9));
      expect(s.accountBalance(s.p.accounts[1]), -3000000);
    });
    test('bad arguments go back to the model, nothing proposed', () {
      final s = _state();
      final (r, a) = runTool(s,
          const ToolCall('1', 'add_transaction', {'amount': 10, 'category': 'Snacks'}));
      expect(a, isNull);
      expect(r, startsWith('Error: Unknown category'));
      final (r2, a2) = runTool(s, const ToolCall('2', 'update_loan', {'annual_rate_percent': 0.105}));
      expect(a2, isNull);
      expect(r2, contains('percent'));
    });
  });

  group('Conversation', () {
    test('runs tools, then answers with a card to confirm', () async {
      final s = _state();
      var calls = 0;
      final reply = await Bot.reply(s, [const ChatMsg('user', 'I spent 45 at Coles')],
          step: (sys, msgs, tools) async {
        calls++;
        expect(sys, contains('FINANCIAL SNAPSHOT'));
        if (calls == 1) {
          expect(tools, isNotEmpty);
          return const LlmReply('', [
            ToolCall('c1', 'add_transaction', {'amount': 45, 'category': 'Groceries', 'description': 'Coles'}),
            ToolCall('c2', 'spending_for_month', {}),
          ]);
        }
        expect(msgs.where((m) => m.role == 'tool'), hasLength(2));
        return const LlmReply('Tap Confirm to save it.', []);
      });
      expect(calls, 2);
      expect(reply.text, 'Tap Confirm to save it.');
      expect(reply.actions.single.status, 'pending');
      expect(reply.used, ['Spending']);
      // Survives a save and reload.
      final again = ChatMsg.fromJson(reply.toJson());
      expect(again.actions.single.args['amount'], 45);
      expect(again.forModel, contains('pending'));
    });
    test('error replies are not sent back to the model', () async {
      final s = _state();
      await Bot.reply(s, [
        const ChatMsg('user', 'hi'),
        const ChatMsg('assistant', 'Key rejected', error: true),
        const ChatMsg('user', 'hi again'),
      ], step: (sys, msgs, tools) async {
        expect(msgs.map((m) => m.text), ['hi\n\nhi again']);
        return const LlmReply('Hello', []);
      });
    });
    test('Claude picked without a key falls back to Groq', () {
      final s = _state()
        ..aiProvider = 'claude'
        ..apiKey = ''
        ..localApiKey = 'gsk_x';
      expect(s.effectiveProvider, 'local');
      expect(s.advisorReady, isTrue);
      expect(llmConfigFor(s).claude, isFalse);
    });
  });
}
