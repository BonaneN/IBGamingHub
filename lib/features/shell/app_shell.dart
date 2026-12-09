
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../providers.dart';
import '../add/add_screen.dart';
import '../debts/debts_screen.dart';
import '../profile/avatar_sheet.dart';
import '../home/home_screen.dart';
import '../settings/settings_screen.dart';
import '../reports/reports_screen.dart';

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  static const _pages = [HomeScreen(), ReportsScreen(), AddScreen(), DebtsScreen(), SettingsScreen()];

  @override
  void initState() {
    super.initState();
    // Right after choosing their symbols for the first time, offer a picture once.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !ref.read(avatarPromptProvider)) return;
      ref.read(avatarPromptProvider.notifier).set(false);
      showAvatarSheet(context, firstTime: true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final i = ref.watch(tabProvider);
    final b = context.brand;
    return Scaffold(
      extendBody: true,
      body: IndexedStack(index: i, children: _pages),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
          child: Container(
            height: 74,
            decoration: BoxDecoration(
              color: b.surface, borderRadius: BorderRadius.circular(32),
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: Theme.of(context).brightness == Brightness.dark ? .35 : .10), blurRadius: 28, offset: const Offset(0, 10))],
            ),
            child: Row(children: [
              _Item(0, i, Icons.home_outlined, Icons.home_rounded, 'Home', ref),
              _Item(1, i, Icons.bar_chart_outlined, Icons.bar_chart_rounded, 'Stats', ref),
              SizedBox(width: 68, child: Center(child: _AddButton(on: i == 2, onTap: () { ref.read(tabProvider.notifier).go(2); }))),
              _Item(3, i, Icons.groups_outlined, Icons.groups_rounded, 'Debts', ref),
              _Item(4, i, Icons.settings_outlined, Icons.settings_rounded, 'Settings', ref),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Item extends StatelessWidget {
  const _Item(this.idx, this.current, this.icon, this.activeIcon, this.label, this.ref);
  final int idx, current;
  final IconData icon, activeIcon;
  final String label;
  final WidgetRef ref;

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    final on = current == idx;
    return Expanded(
      flex: on ? 7 : 4,
      child: Semantics(
        selected: on, button: true, label: label,
        child: Pressable(
          onTap: () => ref.read(tabProvider.notifier).go(idx), scale: .88,
          child: ExcludeSemantics(
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic,
                height: 46, padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: on ? b.accent.withValues(alpha: .16) : Colors.transparent, borderRadius: BorderRadius.circular(18),
                ),
                child: FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisSize: MainAxisSize.min, children: [
                  AnimatedScale(scale: on ? 1.12 : 1, duration: const Duration(milliseconds: 360), curve: Curves.elasticOut, child: Icon(on ? activeIcon : icon, size: 25, color: on ? b.accent : b.muted)),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic,
                    child: on ? Padding(padding: const EdgeInsets.only(left: 5), child: Text(label, maxLines: 1, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: b.accent))) : const SizedBox.shrink(),
                  ),
                ])),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AddButton extends StatefulWidget {
  const _AddButton({required this.on, required this.onTap});
  final bool on;
  final VoidCallback onTap;
  @override
  State<_AddButton> createState() => _AddButtonState();
}

class _AddButtonState extends State<_AddButton> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200))..repeat();
  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    return Semantics(
      button: true, label: 'Add entry',
      child: Pressable(
        onTap: widget.onTap, scale: .86,
        child: SizedBox(
          width: 62, height: 62,
          child: AnimatedBuilder(
            animation: _pulse,
            builder: (_, child) => Stack(alignment: Alignment.center, children: [
              Opacity(opacity: (1 - _pulse.value) * .55, child: Container(width: 54 + 14 * _pulse.value, height: 54 + 14 * _pulse.value, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: b.accent, width: 2)))),
              child!,
            ]),
            child: AnimatedRotation(
              turns: widget.on ? .125 : 0, duration: const Duration(milliseconds: 380), curve: Curves.easeOutBack,
              child: Container(
                width: 54, height: 54,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.lerp(b.accent, Colors.white, .25)!, b.accent]),
                  boxShadow: [BoxShadow(color: b.accent.withValues(alpha: .45), blurRadius: 18, offset: const Offset(0, 8))],
                ),
                child: Icon(Icons.add_rounded, size: 32, color: Theme.of(context).colorScheme.onPrimary),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
