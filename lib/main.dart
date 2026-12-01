import 'package:flutter/material.dart';

import 'screens/advisor.dart';
import 'screens/dashboard.dart';
import 'screens/onboarding.dart';
import 'screens/plan.dart';
import 'screens/settings.dart';
import 'screens/tax.dart';
import 'screens/transactions.dart';
import 'state.dart';
import 'widgets/update_banner.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState();
  state.load();
  runApp(AppScope(state: state, child: const PaisaPilotApp()));
}

class PaisaPilotApp extends StatelessWidget {
  const PaisaPilotApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF0F7B6C);
    return MaterialApp(
      title: 'PaisaPilot',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: seed),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme:
            ColorScheme.fromSeed(seedColor: seed, brightness: Brightness.dark),
        useMaterial3: true,
      ),
      home: const Shell(),
    );
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (!s.loaded) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!s.onboarded || s.profiles.isEmpty) return const OnboardingScreen();
    const pages = [
      DashboardScreen(),
      TransactionsScreen(),
      PlanScreen(),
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
            child: IndexedStack(index: _tab, children: pages),
          ),
        ),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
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
