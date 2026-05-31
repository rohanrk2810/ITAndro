import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:quick_actions/quick_actions.dart';
import 'package:url_launcher/url_launcher.dart';

import '../auth/auth_service.dart';
import '../core/app_lock.dart';
import '../core/env.dart';
import '../core/offline_videos.dart';
import '../core/theme.dart';
import '../core/theme_mode.dart';
import '../widgets/async_list.dart';
import '../widgets/neu.dart';
import 'certificates_screen.dart';
import 'course_requests_screen.dart';
import 'downloads_screen.dart';
import 'files_screen.dart';
import 'finance_screen.dart';
import 'id_cards_screen.dart';
import 'my_attendance_screen.dart';
import 'notifications_screen.dart';
import 'password_screens.dart';
import 'placements_screen.dart';
import 'progress_screen.dart';

/// Profile tab: who you are, then everything about you that is not a daily tab (attendance, fees, certificates and
/// so on), then account settings. Staff see their roles and the website link for work the app does not do.
class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key});

  void _push(BuildContext context, String title, Widget body) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => Scaffold(appBar: AppBar(title: Text(title)), body: body)));
  }

  Future<void> _signOut(BuildContext context, AuthService auth) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text('You will need your password to sign in again.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Sign out')),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      final videos = context.read<OfflineVideos>();
      await context.read<AppLock>().clear();
      await videos.deleteAll();
      // The icon's shortcuts belong to this person; the next one gets their own after signing in.
      await const QuickActions().clearShortcutItems();
      await auth.logout();
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    final user = auth.user!;
    final student = user.role == 'STUDENT';

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      children: [
        _Header(name: user.fullName, email: user.email, roles: user.roles, studentApi: student ? auth : null),
        const SizedBox(height: 24),
        if (student)
          _Group(rows: [
            _Row(Icons.event_available_outlined, 'Attendance and progress', () => _push(context, 'My progress', const ProgressScreen())),
            _Row(Icons.playlist_add_outlined, 'Course requests', () => _push(context, 'Course requests', const MyCourseRequestsScreen())),
            _Row(Icons.payments_outlined, 'Fees and receipts', () => _push(context, 'Fees', const FinanceScreen())),
            _Row(Icons.workspace_premium_outlined, 'Certificates', () => _push(context, 'Certificates', const CertificatesScreen())),
            _Row(Icons.badge_outlined, 'ID card', () => _push(context, 'ID card', const IdCardsScreen())),
            _Row(Icons.work_outline, 'Jobs and placements', () => _push(context, 'Placements', const PlacementsScreen())),
            _Row(Icons.folder_outlined, 'My files', () => _push(context, 'Files', const FilesScreen())),
            _Row(Icons.person_outline, 'My details', () => _push(context, 'My details', _StudentDetails(api: auth.api.dio))),
          ])
        else
          _Group(rows: [
            _Row(Icons.fingerprint, 'My attendance', () => _push(context, 'My attendance', const MyAttendanceScreen())),
            _Row(Icons.badge_outlined, 'ID card', () => _push(context, 'ID card', const IdCardsScreen())),
            _Row(Icons.folder_outlined, 'My files', () => _push(context, 'Files', const FilesScreen())),
          ]),
        const SizedBox(height: 24),
        const _Appearance(),
        const SizedBox(height: 24),
        const _FingerprintSwitch(),
        const SizedBox(height: 24),
        _Group(rows: [
          _Row(Icons.download_for_offline_outlined, 'Downloads', () => _push(context, 'Downloads', const DownloadsScreen())),
          _Row(Icons.notifications_outlined, 'Notifications',
              () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NotificationsScreen()))),
          _Row(Icons.lock_outline, 'Change password',
              () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ChangePasswordScreen()))),
          _Row(Icons.language, 'Open the website', () => launchUrl(Uri.parse(appOrigin), mode: LaunchMode.externalApplication)),
          _Row(Icons.logout, 'Sign out', () => _signOut(context, auth), danger: true),
        ]),
        if (!student)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
            child: Text('Admissions, fees, HR and reports are on the website.',
                style: TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant)),
          ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.name, required this.email, required this.roles, this.studentApi});

  final String name;
  final String email;
  final List<String> roles;

  /// Set for a student: the header then also shows the student ID from the profile on file.
  final AuthService? studentApi;

  String get _initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    return NeuBox(
      distance: 8,
      padding: const EdgeInsets.all(18),
      child: Row(children: [
        NeuBox(
          depth: NeuDepth.pressed,
          radius: 34,
          distance: 4,
          padding: EdgeInsets.zero,
          child: SizedBox(
            width: 68,
            height: 68,
            child: Center(
              child: Text(_initials, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: AppColors.primaryText)),
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500)),
            const SizedBox(height: 2),
            Text(email, style: TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant)),
            const SizedBox(height: 2),
            if (studentApi != null)
              _StudentCode(auth: studentApi!)
            else
              Text(roles.map(_roleName).join(', '), style: TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant)),
          ]),
        ),
      ]),
    );
  }

  static String _roleName(String r) => r.isEmpty ? r : r[0] + r.substring(1).toLowerCase();
}

/// "Student ID STU-…", loaded quietly: nothing shows if the profile cannot be read.
class _StudentCode extends StatefulWidget {
  const _StudentCode({required this.auth});

  final AuthService auth;

  @override
  State<_StudentCode> createState() => _StudentCodeState();
}

class _StudentCodeState extends State<_StudentCode> {
  String? _code;

  @override
  void initState() {
    super.initState();
    widget.auth.api.dio.get('/api/students/me').then((r) {
      final code = (r.data as Map)['studentCode'] as String?;
      if (mounted && code != null) setState(() => _code = code);
    }, onError: (_) {});
  }

  @override
  Widget build(BuildContext context) => _code == null
      ? const SizedBox.shrink()
      : Text('Student ID $_code', style: TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant));
}

/// Light, dark, or as the phone is set.
class _Appearance extends StatelessWidget {
  const _Appearance();

  @override
  Widget build(BuildContext context) {
    final themes = context.watch<ThemeController>();
    return NeuBox(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.dark_mode_outlined, color: AppColors.onSurface),
          const SizedBox(width: 16),
          const Text('Appearance', style: TextStyle(fontSize: 16)),
        ]),
        const SizedBox(height: 12),
        NeuSegmented(
          labels: const ['Phone setting', 'Light', 'Dark'],
          selected: themes.mode.index,
          onChanged: (i) => themes.set(AppThemeMode.values[i]),
        ),
      ]),
    );
  }
}

/// Fingerprint unlock on or off. Hidden on a phone with no fingerprint or screen lock.
class _FingerprintSwitch extends StatelessWidget {
  const _FingerprintSwitch();

  @override
  Widget build(BuildContext context) {
    final lock = context.watch<AppLock>();
    return FutureBuilder<bool>(
      future: lock.availability,
      builder: (context, snap) {
        if (snap.data != true) return const SizedBox.shrink();
        return NeuBox(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: SwitchListTile(
            secondary: Icon(Icons.fingerprint, color: AppColors.onSurface),
            title: const Text('Unlock with fingerprint'),
            subtitle: Text('Ask for the fingerprint or phone PIN when the app opens',
                style: TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant)),
            value: lock.enabled,
            onChanged: (on) async {
              final messenger = ScaffoldMessenger.of(context);
              if (!await lock.setEnabled(on) && on) {
                messenger.showSnackBar(const SnackBar(content: Text('Fingerprint not confirmed. Unlock stays off.')));
              }
            },
          ),
        );
      },
    );
  }
}

class _Row {
  const _Row(this.icon, this.label, this.onTap, {this.danger = false});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;
}

/// A white card of rows separated by thin lines, as in the design.
class _Group extends StatelessWidget {
  const _Group({required this.rows});

  final List<_Row> rows;

  @override
  Widget build(BuildContext context) {
    return NeuBox(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(children: [
        for (final (i, r) in rows.indexed) ...[
          if (i > 0) Divider(height: 1, indent: 56, endIndent: 16, color: AppColors.outlineVariant),
          ListTile(
            leading: Icon(r.icon, color: r.danger ? AppColors.error : AppColors.onSurface),
            title: Text(r.label, style: TextStyle(color: r.danger ? AppColors.error : null)),
            trailing: r.danger ? null : Icon(Icons.chevron_right, color: AppColors.outline),
            onTap: r.onTap,
          ),
        ],
      ]),
    );
  }
}

/// The profile the institute keeps on file. Read only here; the office changes it.
class _StudentDetails extends StatelessWidget {
  const _StudentDetails({required this.api});

  final dynamic api;

  static const _fields = <(String, String)>[
    ('studentCode', 'Student ID'),
    ('phone', 'Phone'),
    ('dateOfBirth', 'Date of birth'),
    ('gender', 'Gender'),
    ('highestEducation', 'Education'),
    ('college', 'College'),
    ('graduationYear', 'Graduation year'),
    ('addressLine', 'Address'),
    ('city', 'City'),
    ('state', 'State'),
    ('pincode', 'Pincode'),
    ('guardianName', 'Guardian'),
    ('guardianPhone', 'Guardian phone'),
    ('emergencyContact', 'Emergency contact'),
    ('admissionDate', 'Admission date'),
    ('status', 'Status'),
  ];

  @override
  Widget build(BuildContext context) {
    return AsyncBody<Map<String, dynamic>>(
      load: () async => (await api.get('/api/students/me')).data as Map<String, dynamic>,
      builder: (context, s, _) => ListView(
        padding: const EdgeInsets.all(20),
        children: [
          NeuBox(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(children: [
              for (final (key, label) in _fields)
                if (s[key] != null && '${s[key]}'.isNotEmpty)
                  ListTile(
                    title: Text(label, style: TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant)),
                    subtitle: Text('${s[key]}', style: TextStyle(fontSize: 16, color: AppColors.onSurface)),
                  ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
            child: Text('To change these details, contact the institute office.',
                style: TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant)),
          ),
        ],
      ),
    );
  }
}
