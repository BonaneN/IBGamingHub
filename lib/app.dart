import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/config.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/pin_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/shell/app_shell.dart';
import 'features/splash/splash_screen.dart';
import 'providers.dart';

class IbgApp extends ConsumerStatefulWidget {
  const IbgApp({super.key});
  @override
  ConsumerState<IbgApp> createState() => _IbgAppState();
}

class _IbgAppState extends ConsumerState<IbgApp> with WidgetsBindingObserver {
  /// The two of you see each other's entries within this time, without touching anything.
  static const _every = Duration(seconds: 45);
  /// Away from the app for longer than this and it asks for the code again.
  static const _idleLock = Duration(minutes: 10);

  Timer? _timer;
  DateTime? _hiddenAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  bool get _unlocked => ref.read(authControllerProvider).status == AuthStatus.unlocked;

  void _refresh() {
    if (_unlocked) unawaited(ref.read(repoProvider).refresh().then<void>((_) {}, onError: (Object _) {}));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final away = _hiddenAt == null ? Duration.zero : DateTime.now().difference(_hiddenAt!);
      _hiddenAt = null;
      if (_unlocked && away > _idleLock) {
        ref.read(authControllerProvider.notifier).lock();
      } else {
        _refresh();
      }
    } else if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused) {
      _hiddenAt ??= DateTime.now();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(authControllerProvider.select((s) => s.status), (prev, next) {
      _timer?.cancel();
      if (next == AuthStatus.unlocked) {
        _refresh();
        _timer = Timer.periodic(_every, (_) => _refresh());
      }
    });
    final auth = ref.watch(authControllerProvider);

    final kicked = ref.watch(kickedOffProvider);
    final (String phase, Widget home) = !kicked
        ? ('splash', SplashScreen(ready: true, user: auth.user, onKickOff: () => ref.read(kickedOffProvider.notifier).go()))
        : switch (auth.status) {
            AuthStatus.signedOut || AuthStatus.locked => ('pin', const PinScreen()),
            AuthStatus.unlocked => ('app', const AppShell()),
          };
    return MaterialApp(
      title: kAppName,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: ref.watch(themeModeProvider),
      // On a computer or tablet the app stays a phone-width column in the middle, so it never stretches.
      builder: (context, child) => ColoredBox(
        color: const Color(0xFF0B0F20),
        child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 520), child: child)),
      ),
      home: AnimatedSwitcher(
        duration: const Duration(milliseconds: 450), switchInCurve: Curves.easeOutBack,
        transitionBuilder: (w, a) => FadeTransition(opacity: a, child: ScaleTransition(scale: Tween(begin: .94, end: 1.0).animate(a), child: w)),
        child: KeyedSubtree(key: ValueKey(phase), child: home)),
    );
  }
}
