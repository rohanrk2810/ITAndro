import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../core/api_client.dart';

const _length = 6;

/// The server keeps a code for this long.
const _life = Duration(minutes: 10);

/// The second step of signing in for everyone but a student: the emailed code, on a see-through card. The same look
/// as the website's (frontend/src/components/login-code-step.tsx).
class LoginCodeScreen extends StatefulWidget {
  const LoginCodeScreen({super.key, required this.owed, required this.onBack});

  final LoginChallenge owed;
  final VoidCallback onBack;

  @override
  State<LoginCodeScreen> createState() => _LoginCodeScreenState();
}

class _LoginCodeScreenState extends State<LoginCodeScreen> {
  final _code = TextEditingController();
  final _focus = FocusNode();
  final _endsAt = DateTime.now().add(_life);
  late final Timer _tick;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _tick.cancel();
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  int get _secondsLeft {
    final left = _endsAt.difference(DateTime.now()).inSeconds;
    return left < 0 ? 0 : left;
  }

  bool get _ready => !_busy && _secondsLeft > 0 && _code.text.length == _length;

  Future<void> _verify() async {
    if (!_ready) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.read<AuthService>().verifyLoginCode(widget.owed.challenge, _code.text);
    } catch (e) {
      if (mounted) {
        _code.clear();
        setState(() => _error = apiErrorMessage(e, 'Could not check the code.'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final quiet = theme.textTheme.bodySmall?.copyWith(color: colors.onSurface.withOpacity(0.7));
    final left = _secondsLeft;
    return Scaffold(
      body: Stack(
        children: [
          // Soft colour behind the glass, so there is something to see through it.
          Positioned(top: -80, left: -90, child: _Glow(colors.primary, 300)),
          Positioned(bottom: -100, right: -80, child: _Glow(colors.tertiary, 320)),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(28),
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(20, 28, 20, 16),
                        decoration: BoxDecoration(
                          color: colors.surface.withOpacity(0.6),
                          borderRadius: BorderRadius.circular(28),
                          border: Border.all(color: colors.onSurface.withOpacity(0.12)),
                        ),
                        child: Column(
                          children: [
                            Container(
                              width: 68,
                              height: 68,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: colors.primary.withOpacity(0.1),
                                border: Border.all(color: colors.primary.withOpacity(0.4)),
                              ),
                              child: Icon(Icons.mark_email_read_outlined, size: 32, color: colors.primary),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              "Verify it's you",
                              textAlign: TextAlign.center,
                              style: theme.textTheme.headlineSmall?.copyWith(fontFamily: 'serif', fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 10),
                            _Ornament(colors.primary),
                            const SizedBox(height: 10),
                            Text('We sent a 6-digit code to', textAlign: TextAlign.center, style: quiet),
                            Text(widget.owed.email,
                                textAlign: TextAlign.center, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                            const SizedBox(height: 20),
                            _boxes(theme),
                            const SizedBox(height: 14),
                            Text(
                              left == 0
                                  ? 'The code has expired. Sign in again for a new one.'
                                  : 'Code expires in ${left ~/ 60}:${(left % 60).toString().padLeft(2, '0')}',
                              textAlign: TextAlign.center,
                              style: quiet,
                            ),
                            if (_error != null) ...[
                              const SizedBox(height: 10),
                              Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: colors.error)),
                            ],
                            const SizedBox(height: 16),
                            SizedBox(
                              width: double.infinity,
                              height: 48,
                              child: FilledButton(
                                onPressed: _ready ? _verify : null,
                                child: _busy
                                    ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                                    : const Text('Verify and sign in'),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text('Cannot find the email? Check the spam folder.', textAlign: TextAlign.center, style: quiet),
                            TextButton.icon(
                              onPressed: _busy ? null : widget.onBack,
                              icon: const Icon(Icons.arrow_back, size: 18),
                              label: const Text('Sign in again to get a new code'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Six boxes drawn under one real, invisible text field, so paste and the keyboard work as usual.
  Widget _boxes(ThemeData theme) {
    final colors = theme.colorScheme;
    final text = _code.text;
    final active = text.length < _length ? text.length : _length - 1;
    return Stack(
      children: [
        Row(
          children: [
            for (var i = 0; i < _length; i++)
              Expanded(
                child: Container(
                  height: 52,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: colors.surface.withOpacity(0.7),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: (_focus.hasFocus && i == active) || i < text.length ? colors.primary : colors.onSurface.withOpacity(0.2),
                      width: _focus.hasFocus && i == active ? 2 : 1,
                    ),
                  ),
                  child: Text(i < text.length ? text[i] : '', style: theme.textTheme.headlineSmall?.copyWith(fontFamily: 'serif')),
                ),
              ),
          ],
        ),
        Positioned.fill(
          child: Opacity(
            opacity: 0,
            alwaysIncludeSemantics: true,
            child: TextField(
              controller: _code,
              focusNode: _focus,
              autofocus: true,
              expands: true,
              maxLines: null,
              keyboardType: TextInputType.number,
              autofillHints: const [AutofillHints.oneTimeCode],
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(_length)],
              decoration: const InputDecoration(labelText: 'Sign-in code', border: InputBorder.none),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _verify(),
            ),
          ),
        ),
      ],
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow(this.color, this.size);
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(colors: [color.withOpacity(0.35), color.withOpacity(0)]),
        ),
      );
}

/// A thin rule with a diamond in the middle.
class _Ornament extends StatelessWidget {
  const _Ornament(this.color);
  final Color color;

  Widget _rule(List<Color> colors) =>
      Container(width: 44, height: 1, decoration: BoxDecoration(gradient: LinearGradient(colors: colors)));

  @override
  Widget build(BuildContext context) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _rule([color.withOpacity(0), color]),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Transform.rotate(angle: 0.785398, child: Container(width: 6, height: 6, color: color)),
          ),
          _rule([color, color.withOpacity(0)]),
        ],
      );
}
