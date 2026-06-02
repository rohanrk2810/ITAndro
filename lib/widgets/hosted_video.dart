import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../core/env.dart';

/// The player page for a YouTube, Vimeo or Google Drive link, the same embed the website uses. Null when the
/// link is not one of those (or has no video id).
String? embedUrl(String raw) {
  final trimmed = raw.trim();
  final uri = Uri.tryParse(RegExp(r'^https?://', caseSensitive: false).hasMatch(trimmed) ? trimmed : 'https://$trimmed');
  if (uri == null) return null;
  final host = uri.host.replaceFirst(RegExp(r'^(www|m|music)\.'), '');
  if (host == 'youtu.be') {
    final id = uri.pathSegments.firstOrNull;
    return id == null || id.isEmpty ? null : 'https://www.youtube.com/embed/$id';
  }
  if (host == 'youtube.com') {
    final v = uri.queryParameters['v'];
    if (v != null && v.isNotEmpty) return 'https://www.youtube.com/embed/$v';
    final m = RegExp(r'^/(?:embed|shorts|live)/([\w-]+)').firstMatch(uri.path);
    if (m != null) return 'https://www.youtube.com/embed/${m.group(1)}';
  }
  if (host == 'vimeo.com') {
    final m = RegExp(r'^/(\d+)').firstMatch(uri.path);
    if (m != null) return 'https://player.vimeo.com/video/${m.group(1)}';
  }
  if (host == 'drive.google.com') {
    final id = RegExp(r'/file/d/([\w-]+)').firstMatch(uri.path)?.group(1) ?? uri.queryParameters['id'];
    if (id != null && id.isNotEmpty) return 'https://drive.google.com/file/d/$id/preview';
  }
  return null;
}

/// Plays a hosted video inside the app. The player's own full-screen button turns the phone sideways.
class HostedVideoBox extends StatefulWidget {
  const HostedVideoBox({super.key, required this.embed});

  /// From [embedUrl].
  final String embed;

  @override
  State<HostedVideoBox> createState() => _HostedVideoBoxState();
}

class _HostedVideoBoxState extends State<HostedVideoBox> {
  late final WebViewController _web;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..setNavigationDelegate(NavigationDelegate(
        onPageFinished: (_) {
          if (mounted) setState(() => _loading = false);
        },
        // Stay on the player: a tap on the title or logo would otherwise wander off to the full site.
        onNavigationRequest: (r) => r.isMainFrame && !_samePlayer(r.url) ? NavigationDecision.prevent : NavigationDecision.navigate,
      ));
    final android = _web.platform;
    if (android is AndroidWebViewController) {
      android.setMediaPlaybackRequiresUserGesture(false);
      android.setCustomWidgetCallbacks(onShowCustomWidget: _showFull, onHideCustomWidget: _hideFull);
      // Drive's preview gets the video from a frame on another Google address; let it keep its cookies.
      final cookies = WebViewCookieManager().platform;
      if (cookies is AndroidWebViewCookieManager) cookies.setAcceptThirdPartyCookies(android, true);
    }
    if (widget.embed.startsWith('https://drive.google.com/')) {
      _web.loadHtmlString(_wideFrame(widget.embed), baseUrl: appOrigin);
    } else {
      _web.loadRequest(Uri.parse(widget.embed));
    }
  }

  /// Drive's player does not fit a phone-sized box: the picture is cut and its buttons cover all of it. So it is
  /// given a 960 pixel wide page, which the WebView then shrinks to fit.
  static String _wideFrame(String src) => '<!DOCTYPE html><meta name="viewport" content="width=960">'
      '<style>html,body{margin:0;height:100%;background:#000;overflow:hidden}iframe{border:0;width:100%;height:100%}</style>'
      '<iframe src="${const HtmlEscape(HtmlEscapeMode.attribute).convert(src)}" '
      'allow="autoplay; fullscreen; encrypted-media" allowfullscreen></iframe>';

  /// The player itself, or a consent or sign-in step it needs; not the full YouTube, Vimeo or Drive site.
  bool _samePlayer(String url) {
    final u = Uri.tryParse(url);
    if (u == null) return false;
    if (u.host.startsWith('consent.') || u.host == 'accounts.google.com') return true;
    return u.host == 'player.vimeo.com' || u.path.startsWith('/embed/') || u.path.endsWith('/preview');
  }

  void _showFull(Widget player, void Function() onHidden) {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    Navigator.of(context).push(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => PopScope(
        onPopInvokedWithResult: (_, __) => onHidden(),
        child: Scaffold(backgroundColor: Colors.black, body: player),
      ),
    ));
  }

  void _hideFull() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(const <DeviceOrientation>[]);
    final nav = Navigator.of(context);
    if (nav.canPop()) nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: ColoredBox(
        color: Colors.black,
        child: Stack(children: [
          WebViewWidget(controller: _web),
          if (_loading) const Center(child: CircularProgressIndicator(color: Colors.white)),
        ]),
      ),
    );
  }
}
