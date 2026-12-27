import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../providers.dart';
import '../auth/pin_screen.dart';

/// Where the website lives, so the admin dashboard can be opened from the phone app too.
Uri adminUrl(String token) {
  final api = Uri.parse(kApiUrl);
  final base = Uri.base;
  final origin = api.hasAuthority ? api.origin : base.scheme.startsWith('http') ? base.origin : 'http://localhost';
  return Uri.parse('$origin/admin/#t=${Uri.encodeComponent(token)}');
}

/// The owner's own pattern opens the admin dashboard. It is not the pattern used to sign in.
Future<void> showAdminSheet(BuildContext context) {
  final b = Brand.dark;
  return showModalBottomSheet<void>(
    context: context, isScrollControlled: true, useSafeArea: true, backgroundColor: b.bg, showDragHandle: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (_) => Theme(data: buildTheme(Brightness.dark), child: const _AdminSheet()),
  );
}

class _AdminSheet extends ConsumerStatefulWidget {
  const _AdminSheet();
  @override
  ConsumerState<_AdminSheet> createState() => _AdminSheetState();
}

class _AdminSheetState extends ConsumerState<_AdminSheet> {
  /// loading, enter, current (before changing), choose, confirm
  String step = 'loading', first = '', current = '', code = '';
  bool busy = false, bad = false;
  String? message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await ref.read(apiProvider).call('admin_status');
    if (!mounted) return;
    if (!r.ok) {
      setState(() { step = 'error'; message = r.error ?? 'Could not reach the server.'; });
      return;
    }
    setState(() => step = r.data['hasPattern'] == true ? 'enter' : 'choose');
  }

  Future<void> _open(String token) async {
    // On the website (and the home-screen app) it opens in the same window, so it stays inside the installed app; a new window is blocked after waiting for the server.
    final ok = await launchUrl(adminUrl(token), mode: LaunchMode.externalApplication, webOnlyWindowName: '_self');
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
    } else {
      setState(() { busy = false; bad = true; message = 'Could not open the browser.'; });
    }
  }

  void _fail(String err, {String? to}) {
    HapticFeedback.heavyImpact();
    setState(() { busy = false; bad = true; code = ''; message = err; if (to != null) step = to; });
  }

  Future<void> _tap(String kind) async {
    if (busy || code.length >= 4) return;
    HapticFeedback.lightImpact();
    setState(() { code += symbolDigit[kind]!; bad = false; message = null; });
    if (code.length < 4) return;
    final pin = code;
    if (step == 'current') {
      setState(() { current = pin; code = ''; step = 'choose'; });
      return;
    }
    if (step == 'choose') {
      setState(() { first = pin; code = ''; step = 'confirm'; });
      return;
    }
    setState(() => busy = true);
    final api = ref.read(apiProvider);
    if (step == 'confirm') {
      if (pin != first) return _fail('Those two did not match. Choose again.', to: 'choose');
      final r = await api.call('admin_set_pin', {'pin': pin, if (current.isNotEmpty) 'current': current});
      if (!mounted) return;
      if (!r.ok) return _fail(r.error ?? 'Could not save.', to: current.isNotEmpty && r.code == 'pin' ? 'current' : 'choose');
      return _open(r.data['adminToken'] as String);
    }
    final r = await api.call('admin_login', {'pin': pin});
    if (!mounted) return;
    if (!r.ok) return _fail(r.error ?? 'Wrong pattern.');
    return _open(r.data['adminToken'] as String);
  }

  void _back() {
    if (busy || code.isEmpty) return;
    setState(() => code = code.substring(0, code.length - 1));
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.dark;
    final (title, sub) = switch (step) {
      'enter' => ('Admin dashboard', 'Tap your admin pattern'),
      'current' => ('Change admin pattern', 'First tap your current admin pattern'),
      'choose' => ('Set your admin pattern', 'Choose four symbols. It must be different from the one you sign in with.'),
      'confirm' => ('Once more', 'Tap the same four symbols again'),
      'error' => ('Admin dashboard', 'Could not check the server'),
      _ => ('Admin dashboard', 'One moment…'),
    };
    final loading = step == 'loading';
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(child: Container(
            width: 56, height: 56,
            decoration: BoxDecoration(color: b.accent.withValues(alpha: .16), borderRadius: BorderRadius.circular(20)),
            child: Icon(step == 'enter' || step == 'current' || loading ? Icons.lock_rounded : Icons.shield_rounded, color: b.accent, size: 28),
          )),
          const SizedBox(height: 14),
          Text(title, textAlign: TextAlign.center, style: TextStyle(color: b.ink, fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -.5)),
          const SizedBox(height: 6),
          Text(sub, textAlign: TextAlign.center, style: TextStyle(color: b.muted, fontSize: 14.5, height: 1.3)),
          const SizedBox(height: 20),
          if (step == 'error') ...[
            Text(message ?? '', textAlign: TextAlign.center, style: TextStyle(color: b.o, fontWeight: FontWeight.w700)),
            const SizedBox(height: 16),
            AppButton(label: 'Try again', onTap: () { setState(() => step = 'loading'); _load(); }),
          ] else ...[
            Center(child: CodeSlots(length: code.length, bad: bad, ok: false)),
            SizedBox(height: 28, child: Center(child: (busy || loading) && !bad ? Row(mainAxisSize: MainAxisSize.min, children: [
              const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2.4)),
              const SizedBox(width: 10),
              Text(loading ? 'Checking…' : 'Opening the dashboard…', style: TextStyle(color: b.muted, fontWeight: FontWeight.w700, fontSize: 13.5)),
            ]) : Text(message ?? '', textAlign: TextAlign.center, style: TextStyle(color: bad ? b.o : b.muted, fontWeight: FontWeight.w700, fontSize: 13.5)))),
            const SizedBox(height: 6),
            Center(child: Opacity(opacity: loading ? .45 : 1, child: SymbolPad(onTap: _tap, onBack: _back, enabled: !busy && !loading))),
            if (step == 'enter')
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: TextButton(onPressed: () => setState(() { step = 'current'; code = ''; message = null; bad = false; }), child: const Text('Change admin pattern')),
              ),
          ],
        ]),
      ),
    );
  }
}
