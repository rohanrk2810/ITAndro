import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'env.dart';
import 'theme.dart';

/// Asks the server for the newest build the admin has published and, when this phone is behind, tells the user to
/// update. A build older than the admin's "oldest allowed" one cannot be dismissed; a merely older one can, once
/// per launch. The check fails quietly: no network must never stop the app opening.
class AppUpdate {
  AppUpdate(this.navigatorKey);

  final GlobalKey<NavigatorState> navigatorKey;
  bool _checking = false;
  bool _shownThisLaunch = false;

  Future<void> check() async {
    if (_checking) return;
    _checking = true;
    try {
      final info = await PackageInfo.fromPlatform();
      final mine = int.tryParse(info.buildNumber) ?? 0;
      final res = await Dio(BaseOptions(
        baseUrl: apiBaseUrl,
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 8),
      )).get<Map<String, dynamic>>('/api/public/branding');
      final data = res.data ?? const {};
      final latest = (data['appLatestBuild'] as num?)?.toInt() ?? 0;
      final oldest = (data['appMinBuild'] as num?)?.toInt() ?? 0;
      if (latest <= mine) return;
      final forced = mine < oldest;
      if (!forced && _shownThisLaunch) return;
      _shownThisLaunch = true;
      await _show(
        forced: forced,
        url: (data['appApkUrl'] as String?) ?? '',
        note: (data['appUpdateNote'] as String?) ?? '',
        name: (data['name'] as String?) ?? 'the app',
      );
    } catch (_) {
      // Offline or the server is busy: try again next time.
    } finally {
      _checking = false;
    }
  }

  Future<void> _show({required bool forced, required String url, required String note, required String name}) async {
    final context = navigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: !forced,
      builder: (ctx) => PopScope(
        canPop: !forced,
        child: AlertDialog(
          backgroundColor: AppColors.surface,
          title: Text('Update available', style: TextStyle(color: AppColors.onSurface)),
          content: Text(
            [
              forced
                  ? 'This version of $name is too old to keep working. Please update to continue.'
                  : 'A newer version of $name is ready. Please update the app.',
              if (note.trim().isNotEmpty) note.trim(),
            ].join('\n\n'),
            style: TextStyle(color: AppColors.onSurfaceVariant),
          ),
          actions: [
            if (!forced) TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Later')),
            FilledButton(
              onPressed: () {
                final target = url.isNotEmpty ? url : appOrigin;
                launchUrl(Uri.parse(target), mode: LaunchMode.externalApplication).catchError((_) => false);
                if (!forced) Navigator.of(ctx).pop();
              },
              child: const Text('Update now'),
            ),
          ],
        ),
      ),
    );
  }
}
