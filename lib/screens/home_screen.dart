import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:quick_actions/quick_actions.dart';

import '../auth/auth_service.dart';
import '../core/theme.dart';
import '../widgets/neu.dart';

import 'account_screen.dart';
import 'assessments_screen.dart';
import 'batches_screen.dart';
import 'courses_screen.dart';
import 'finance_screen.dart';
import 'dashboard_screen.dart';
import 'live_classes_screen.dart';
import 'results_screen.dart';

/// The signed-in app: five native tabs behind a bottom bar. Each tab keeps its place when you switch away.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;

  static const _studentTitles = ['Home', 'My courses', 'Live classes', 'Tests', 'Profile'];
  static const _staffTitles = ['Home', 'My batches', 'Live classes', 'Test results', 'Profile'];

  void _go(int i) => setState(() => _tab = i);

  final _quickActions = const QuickActions();

  @override
  void initState() {
    super.initState();
    _setUpShortcuts();
  }

  /// Long-press the app icon: straight to live classes, courses or batches, and fees for a student.
  void _setUpShortcuts() {
    final student = context.read<AuthService>().user!.role == 'STUDENT';
    _quickActions.initialize(_openShortcut);
    _quickActions.setShortcutItems([
      const ShortcutItem(type: 'live', localizedTitle: 'Live classes', icon: 'ic_shortcut_live'),
      if (student) ...const [
        ShortcutItem(type: 'courses', localizedTitle: 'My courses', icon: 'ic_shortcut_courses'),
        ShortcutItem(type: 'fees', localizedTitle: 'Pay fees', icon: 'ic_shortcut_fees'),
      ] else
        const ShortcutItem(type: 'batches', localizedTitle: 'My batches', icon: 'ic_shortcut_batches'),
    ]);
  }

  void _openShortcut(String type) {
    if (!mounted) return;
    switch (type) {
      case 'live':
        _go(HomeTab.live);
      case 'courses':
        _go(HomeTab.courses);
      case 'batches':
        _go(HomeTab.batches);
      case 'fees':
        Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => Scaffold(appBar: AppBar(title: const Text('Fees')), body: const FinanceScreen()),
        ));
    }
  }

  @override
  Widget build(BuildContext context) {
    // Students learn; everyone else (trainers first of all) teaches: batches and results in place of courses and tests.
    final student = context.read<AuthService>().user!.role == 'STUDENT';
    final titles = student ? _studentTitles : _staffTitles;
    return Scaffold(
      // The dashboard draws its own greeting header; the other tabs get a plain title bar.
      appBar: _tab == 0 ? null : AppBar(title: Text(titles[_tab])),
      body: SafeArea(
        bottom: false,
        child: IndexedStack(
          index: _tab,
          children: [
            DashboardScreen(onOpenTab: _go),
            student ? const CoursesScreen() : const BatchesScreen(),
            const LiveClassesScreen(),
            student ? const AssessmentsScreen() : const ResultsScreen(),
            const AccountScreen(),
          ],
        ),
      ),
      bottomNavigationBar: _NeuNavBar(items: student ? _NeuNavBar.studentItems : _NeuNavBar.staffItems, selected: _tab, onSelect: _go),
    );
  }
}

/// Tab indexes, so a dashboard card can jump to a tab without magic numbers.
abstract final class HomeTab {
  static const courses = 1;
  static const live = 2;
  static const tests = 3;

  /// The same places in the staff bar.
  static const batches = 1;
  static const results = 3;
  static const profile = 4;
}

/// The bottom bar: five icons on the grey ground; the open tab sits pressed in, in orange.
class _NeuNavBar extends StatelessWidget {
  const _NeuNavBar({required this.items, required this.selected, required this.onSelect});

  final List<(IconData, IconData, String)> items;
  final int selected;
  final ValueChanged<int> onSelect;

  static const studentItems = <(IconData, IconData, String)>[
    (Icons.home_outlined, Icons.home, 'Home'),
    (Icons.menu_book_outlined, Icons.menu_book, 'Courses'),
    (Icons.videocam_outlined, Icons.videocam, 'Live'),
    (Icons.assignment_outlined, Icons.assignment, 'Tests'),
    (Icons.person_outline, Icons.person, 'Profile'),
  ];

  static const staffItems = <(IconData, IconData, String)>[
    (Icons.home_outlined, Icons.home, 'Home'),
    (Icons.groups_outlined, Icons.groups, 'Batches'),
    (Icons.videocam_outlined, Icons.videocam, 'Live'),
    (Icons.fact_check_outlined, Icons.fact_check, 'Results'),
    (Icons.person_outline, Icons.person, 'Profile'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        boxShadow: [BoxShadow(color: AppColors.shadowDark, offset: Offset(0, -4), blurRadius: 12)],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
          child: Row(children: [
            for (final (i, (icon, activeIcon, label)) in items.indexed)
              Expanded(
                child: Semantics(
                  selected: i == selected,
                  button: true,
                  label: label,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onSelect(i),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      NeuBox(
                        depth: i == selected ? NeuDepth.pressed : NeuDepth.flat,
                        radius: 14,
                        distance: 3,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                        child: Icon(i == selected ? activeIcon : icon, size: 22,
                            color: i == selected ? AppColors.primaryText : AppColors.onSurfaceVariant),
                      ),
                      const SizedBox(height: 4),
                      ExcludeSemantics(
                        child: Text(label,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: i == selected ? FontWeight.w700 : FontWeight.w500,
                              color: i == selected ? AppColors.primaryText : AppColors.onSurfaceVariant,
                            )),
                      ),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}
