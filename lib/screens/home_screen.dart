import 'package:flutter/material.dart';

import 'account_screen.dart';
import 'assessments_screen.dart';
import 'courses_screen.dart';
import 'dashboard_screen.dart';
import 'live_classes_screen.dart';

/// The signed-in app: five native tabs behind a bottom bar. Each tab keeps its place when you switch away.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;

  static const _titles = ['Home', 'My courses', 'Live classes', 'Tests', 'Profile'];

  void _go(int i) => setState(() => _tab = i);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // The dashboard draws its own greeting header; the other tabs get a plain title bar.
      appBar: _tab == 0 ? null : AppBar(title: Text(_titles[_tab])),
      body: SafeArea(
        bottom: false,
        child: IndexedStack(
          index: _tab,
          children: [
            DashboardScreen(onOpenTab: _go),
            const CoursesScreen(),
            const LiveClassesScreen(),
            const AssessmentsScreen(),
            const AccountScreen(),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: _go,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.menu_book_outlined), selectedIcon: Icon(Icons.menu_book), label: 'Courses'),
          NavigationDestination(icon: Icon(Icons.videocam_outlined), selectedIcon: Icon(Icons.videocam), label: 'Live'),
          NavigationDestination(icon: Icon(Icons.assignment_outlined), selectedIcon: Icon(Icons.assignment), label: 'Tests'),
          NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'Profile'),
        ],
      ),
    );
  }
}

/// Tab indexes, so a dashboard card can jump to a tab without magic numbers.
abstract final class HomeTab {
  static const courses = 1;
  static const live = 2;
  static const tests = 3;
  static const profile = 4;
}
