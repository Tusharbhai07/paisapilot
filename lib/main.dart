import 'package:flutter/material.dart';

import 'screens/advisor.dart';
import 'screens/dashboard.dart';
import 'screens/onboarding.dart';
import 'screens/pay.dart';
import 'screens/plan.dart';
import 'screens/settings.dart';
import 'screens/tax.dart';
import 'screens/transactions.dart';
import 'services/reminders.dart';
import 'state.dart';
import 'theme.dart';
import 'widgets/lock_gate.dart';
import 'widgets/update_banner.dart';

/// Lets a tapped payday reminder open the Pay tab from anywhere.
final navigatorKey = GlobalKey<NavigatorState>();

/// The selected bottom tab.
final shellTab = ValueNotifier<int>(0);
const payTabIndex = 3;

/// Shows the Pay tab (closing any screen opened on top of the tabs).
void openPayTab() {
  navigatorKey.currentState?.popUntil((r) => r.isFirst);
  shellTab.value = payTabIndex;
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  Reminders.onOpen = openPayTab;
  Reminders.init();
  final state = AppState();
  state.load();
  runApp(AppScope(state: state, child: const PaisaPilotApp()));
}

class PaisaPilotApp extends StatelessWidget {
  const PaisaPilotApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: navigatorKey,
      title: 'PaisaPilot',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      builder: (context, child) => LockGate(child: SideMargins(child: child!)),
      home: const Shell(),
    );
  }
}

/// On wide windows (the Mac app, tablets) keeps about 2 cm of empty space on
/// each side so screens don't stretch edge to edge. Phones are unchanged.
class SideMargins extends StatelessWidget {
  final Widget child;
  const SideMargins({super.key, required this.child});

  /// Narrower than this counts as a phone: no extra margin.
  static const wideFrom = 600.0;

  /// About 2 cm on a 13-inch MacBook at its default display scaling.
  static const margin = 100.0;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    if (mq.size.width < wideFrom) return child;
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: margin),
        // Screens that size things from the window width see the narrower area.
        child: MediaQuery(
          data: mq.copyWith(
              size: Size(mq.size.width - 2 * margin, mq.size.height)),
          child: child,
        ),
      ),
    );
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  bool _launchChecked = false;

  @override
  void initState() {
    super.initState();
    shellTab.addListener(_onTab);
  }

  @override
  void dispose() {
    shellTab.removeListener(_onTab);
    super.dispose();
  }

  void _onTab() => setState(() {});

  /// Opened by tapping a payday reminder: go straight to the Pay tab.
  Future<void> _checkLaunch() async {
    await Reminders.init();
    if (Reminders.takeLaunch() && mounted) openPayTab();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (!s.loaded) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!s.onboarded || s.profiles.isEmpty) return const OnboardingScreen();
    if (!_launchChecked) {
      _launchChecked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _checkLaunch());
    }
    const pages = [
      DashboardScreen(),
      TransactionsScreen(),
      PlanScreen(),
      PayScreen(),
      TaxScreen(),
      AdvisorScreen(),
    ];
    return Scaffold(
      body: Column(children: [
        const UpdateBanner(),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: s.showUpdateBanner, // banner already sits below the status bar
            child: IndexedStack(index: shellTab.value, children: pages),
          ),
        ),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: shellTab.value,
        onDestinationSelected: (i) => shellTab.value = i,
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.dashboard_outlined),
              selectedIcon: Icon(Icons.dashboard),
              label: 'Home'),
          NavigationDestination(
              icon: Icon(Icons.receipt_long_outlined),
              selectedIcon: Icon(Icons.receipt_long),
              label: 'Money'),
          NavigationDestination(
              icon: Icon(Icons.flag_outlined),
              selectedIcon: Icon(Icons.flag),
              label: 'Plan'),
          NavigationDestination(
              icon: Icon(Icons.work_outline),
              selectedIcon: Icon(Icons.work),
              label: 'Pay'),
          NavigationDestination(
              icon: Icon(Icons.account_balance_outlined),
              selectedIcon: Icon(Icons.account_balance),
              label: 'Tax'),
          NavigationDestination(
              icon: Icon(Icons.auto_awesome_outlined),
              selectedIcon: Icon(Icons.auto_awesome),
              label: 'Advisor'),
        ],
      ),
    );
  }
}

/// Profile switcher + settings, shown in every AppBar.
class ProfileMenu extends StatelessWidget {
  const ProfileMenu({super.key});
  static const _settings = '__settings';
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return PopupMenuButton<String>(
      tooltip: 'Profiles and settings',
      icon: CircleAvatar(
        radius: 15,
        child: Text(s.p.name.isEmpty ? '?' : s.p.name[0].toUpperCase()),
      ),
      onSelected: (v) {
        if (v == _settings) {
          Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SettingsScreen()));
        } else {
          s.switchProfile(v);
        }
      },
      itemBuilder: (_) => [
        for (final pr in s.profiles)
          CheckedPopupMenuItem(
              value: pr.id, checked: pr.id == s.activeId, child: Text(pr.name)),
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: _settings,
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.settings_outlined),
            title: Text('Settings'),
          ),
        ),
      ],
    );
  }
}
