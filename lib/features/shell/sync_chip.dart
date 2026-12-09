import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/game.dart';
import '../../data/repositories/ledger_repository.dart';
import '../../providers.dart';

/// One round icon: shows whether the server answered. Tap to update now.
class RefreshChip extends ConsumerStatefulWidget {
  const RefreshChip({super.key});
  @override
  ConsumerState<RefreshChip> createState() => _RefreshChipState();
}

class _RefreshChipState extends ConsumerState<RefreshChip> with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  Future<void> _tap() async {
    try {
      await ref.read(repoProvider).refresh();
      if (mounted) showToast(context, 'Up to date', good: true);
    } on ServerException catch (e) {
      if (mounted && !e.auth) showToast(context, e.offline ? 'No connection.' : e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(dataStatusProvider);
    final b = context.brand;
    late final Color c;
    late final IconData icon;
    late final String label;
    if (s.busy) {
      (c, icon, label) = (b.accent, Icons.sync_rounded, 'Updating');
    } else if (s.offline) {
      (c, icon, label) = (b.o, Icons.cloud_off_rounded, 'No connection');
    } else if (s.error != null) {
      (c, icon, label) = (b.o, Icons.error_rounded, 'Server problem');
    } else {
      (c, icon, label) = (b.t, Icons.cloud_done_rounded, 'Online');
    }
    if (s.busy && !_spin.isAnimating) {
      _spin.repeat();
    } else if (!s.busy && _spin.isAnimating) {
      _spin.animateTo(1, curve: Curves.easeOut).whenComplete(() => _spin.value = 0);
    }
    return Semantics(
      button: true, label: 'Refresh: $label',
      child: Pressable(
        onTap: _tap, scale: .86,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 300), width: 48, height: 48,
          decoration: BoxDecoration(shape: BoxShape.circle, color: c.withValues(alpha: .14)),
          child: RotationTransition(turns: _spin, child: AnimatedSwitcher(duration: const Duration(milliseconds: 250), transitionBuilder: (w, a) => ScaleTransition(scale: a, child: w), child: Icon(icon, key: ValueKey(icon), color: c, size: 24))),
        ),
      ),
    );
  }
}

/// Shown in place of a screen when the books could not be loaded.
class LoadFailed extends ConsumerWidget {
  const LoadFailed({super.key, required this.error});
  final Object? error;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offline = error is ServerException && (error! as ServerException).offline;
    final text = error is ServerException ? (error! as ServerException).message : 'Could not load the books.';
    return Callout(
      tone: CalloutTone.bad, title: offline ? 'No connection' : 'Could not load the books',
      lines: [text],
      action: 'Try again', onAction: () => ref.read(repoProvider).refresh().then((_) => null, onError: (_) => null),
    );
  }
}

/// Title row used at the top of every tab.
class ScreenHeader extends StatelessWidget {
  const ScreenHeader({super.key, this.eyebrow, required this.title, this.action});
  final String? eyebrow;
  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (eyebrow != null) Text(eyebrow!, style: TextStyle(color: context.brand.muted, fontWeight: FontWeight.w600, fontSize: 14)),
            Text(title, style: context.text.headlineMedium),
          ]),
        ),
        const RefreshChip(),
        if (action != null) ...[const SizedBox(width: 8), action!],
      ]);
}

/// Standard scrolling page with pull-to-refresh. Its cards pop in one after another each time the tab opens.
class TabPage extends ConsumerStatefulWidget {
  const TabPage({super.key, required this.children, this.tab});
  final List<Widget> children;
  /// Which bottom tab shows this page, so it can replay its entrance when opened.
  final int? tab;

  @override
  ConsumerState<TabPage> createState() => _TabPageState();
}

class _TabPageState extends ConsumerState<TabPage> {
  int _play = 0;

  @override
  Widget build(BuildContext context) {
    if (widget.tab != null) {
      ref.listen(tabProvider, (prev, next) {
        if (next == widget.tab && prev != next) setState(() => _play++);
      });
    }
    final top = MediaQuery.of(context).padding.top;
    final bg = context.brand.bg;
    return Stack(children: [
      RefreshIndicator(
        color: context.brand.accent,
        onRefresh: () async {
          try {
            await ref.read(repoProvider).refresh();
          } catch (_) {}
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
          padding: EdgeInsets.fromLTRB(18, top + 14, 18, 130),
          children: [
            for (var i = 0; i < widget.children.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 22),
                child: Entrance(play: _play, delay: Duration(milliseconds: 55 * i.clamp(0, 7)), child: widget.children[i]),
              ),
          ],
        ),
      ),
      // keeps scrolled content from running under the clock and battery icons
      Positioned(
        top: 0, left: 0, right: 0, height: top + 10,
        child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [bg, bg.withValues(alpha: 0)], stops: const [.6, 1])))),
      ),
    ]);
  }
}
