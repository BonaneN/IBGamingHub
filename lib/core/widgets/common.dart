import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

void haptic([bool strong = false]) => strong ? HapticFeedback.mediumImpact() : HapticFeedback.selectionClick();

/// Squishes down while pressed and springs back, like a game button.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, this.onTap, this.onLongPress, this.scale = .96, this.lift = 0});
  final Widget child;
  final VoidCallback? onTap, onLongPress;
  final double scale;
  /// How far (px) the child sinks while pressed (for cards with a ledge).
  final double lift;
  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;
  void _set(bool v) {
    if (_down != v && widget.onTap != null) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _set(true),
        onTapCancel: () => _set(false),
        onTapUp: (_) => _set(false),
        onTap: widget.onTap == null ? null : () { haptic(); widget.onTap!(); },
        onLongPress: widget.onLongPress,
        child: AnimatedScale(
          scale: _down ? widget.scale : 1, duration: Duration(milliseconds: _down ? 70 : 260),
          curve: _down ? Curves.easeOut : Curves.elasticOut,
          child: AnimatedSlide(offset: Offset(0, _down ? widget.lift / 100 : 0), duration: const Duration(milliseconds: 70), child: widget.child),
        ),
      );
}

/// A chunky game panel: soft fill, bright rim and a solid "ledge" underneath.
class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child, this.padding = const EdgeInsets.all(18), this.onTap, this.color, this.radius = 24, this.glow});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final double radius;
  /// Tints the rim and ledge, e.g. with a shape colour.
  final Color? glow;

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final card = Container(
      decoration: BoxDecoration(
        color: color ?? (glow == null ? b.surface : Color.alphaBlend(glow!.withValues(alpha: dark ? .10 : .07), b.surface)),
        borderRadius: BorderRadius.circular(radius),
        boxShadow: dark ? const [] : [BoxShadow(color: const Color(0xFF1B2250).withValues(alpha: .06), blurRadius: 20, offset: const Offset(0, 6))],
      ),
      child: Padding(padding: padding, child: child),
    );
    return onTap == null ? card : Pressable(onTap: onTap, scale: .975, lift: 2, child: card);
  }
}

class SectionHead extends StatelessWidget {
  const SectionHead(this.title, {super.key, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10, top: 4),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, crossAxisAlignment: CrossAxisAlignment.center, children: [
          Flexible(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleLarge)),
          ?trailing,
        ]),
      );
}

class LinkButton extends StatelessWidget {
  const LinkButton(this.label, {super.key, required this.onTap, this.color});
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Text(label, style: TextStyle(color: color ?? context.brand.accent, fontWeight: FontWeight.w700, fontSize: 15)),
        ),
      );
}

class AppButton extends StatelessWidget {
  const AppButton({super.key, required this.label, required this.onTap, this.busy = false, this.secondary = false, this.icon, this.color});
  final String label;
  final VoidCallback? onTap;
  final bool busy, secondary;
  final Widget? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    final base = color ?? b.accent;
    final bg = secondary ? b.surface : base;
    final fg = secondary ? b.ink : Theme.of(context).colorScheme.onPrimary;
    final on = onTap != null && !busy;
    return Opacity(
      opacity: onTap == null && !busy ? .5 : 1,
      child: Pressable(
        onTap: on ? onTap : null, scale: .97, lift: 3,
        child: Container(
          height: 56, alignment: Alignment.center, padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: bg, borderRadius: BorderRadius.circular(20),
            boxShadow: secondary ? const [] : [BoxShadow(color: base.withValues(alpha: .28), blurRadius: 18, offset: const Offset(0, 8))],
          ),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: busy
                ? SizedBox(key: const ValueKey('b'), width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.8, color: fg))
                : Row(key: const ValueKey('l'), mainAxisSize: MainAxisSize.min, children: [
                    ?icon, if (icon != null) const SizedBox(width: 8),
                    Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: TextStyle(color: fg, fontSize: 17.5, fontWeight: FontWeight.w800, letterSpacing: .2)))),
                  ]),
          ),
        ),
      ),
    );
  }
}

class Pill extends StatelessWidget {
  const Pill(this.label, {super.key, this.selected = false, this.onTap, this.leading, this.trailingText, this.small = false});
  final String label;
  final bool selected, small;
  final VoidCallback? onTap;
  final Widget? leading;
  final String? trailingText;

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    return Pressable(
      onTap: onTap, scale: .92,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic,
        padding: EdgeInsets.symmetric(horizontal: small ? 13 : 15, vertical: small ? 9 : 11),
        decoration: BoxDecoration(
          color: selected ? b.accent : b.surface2, borderRadius: BorderRadius.circular(999),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (leading != null) ...[leading!, const SizedBox(width: 8)],
          AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 200),
            style: TextStyle(color: selected ? Theme.of(context).colorScheme.onPrimary : b.ink, fontWeight: FontWeight.w700, fontSize: 14.5),
            child: Text(label),
          ),
          if (trailingText != null) ...[
            const SizedBox(width: 7),
            Text(trailingText!, style: TextStyle(color: (selected ? Theme.of(context).colorScheme.onPrimary : b.muted), fontWeight: FontWeight.w700, fontSize: 12.5)),
          ],
        ]),
      ),
    );
  }
}

class Avatar extends StatelessWidget {
  const Avatar(this.name, {super.key, this.size = 42});
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    final k = ['x', 'o', 't', 's'][name.runes.fold<int>(0, (a, c) => a + c) % 4];
    final c = b.shape(k);
    return Container(
      width: size, height: size, alignment: Alignment.center,
      decoration: BoxDecoration(color: c.withValues(alpha: .15), shape: BoxShape.circle),
      child: Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(), style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: size * .42)),
    );
  }
}

enum CalloutTone { good, warn, bad, info }

class Callout extends StatelessWidget {
  const Callout({super.key, required this.tone, required this.title, this.lines = const [], this.action, this.onAction, this.onTap});
  final CalloutTone tone;
  final String title;
  final List<String> lines;
  final String? action;
  final VoidCallback? onAction, onTap;

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    final c = switch (tone) { CalloutTone.good => b.t, CalloutTone.warn => b.o, CalloutTone.bad => b.o, CalloutTone.info => b.accent };
    final icon = switch (tone) { CalloutTone.good => Icons.check_rounded, CalloutTone.info => Icons.info_outline_rounded, _ => Icons.error_outline_rounded };
    return Semantics(
      container: true,
      child: Material(
        color: c.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(width: 30, height: 30, decoration: BoxDecoration(color: c, shape: BoxShape.circle), child: Icon(icon, size: 18, color: Colors.white)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Padding(padding: const EdgeInsets.only(top: 4), child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5))),
                  for (final l in lines) Padding(padding: const EdgeInsets.only(top: 3), child: Text(l, style: TextStyle(color: b.muted, fontSize: 14))),
                  if (action != null) Padding(padding: const EdgeInsets.only(top: 4), child: InkWell(onTap: onAction, child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(action!, style: TextStyle(color: c, fontWeight: FontWeight.w800))))),
                ]),
              ),
              if (onTap != null && action == null) Icon(Icons.chevron_right_rounded, color: c),
            ]),
          ),
        ),
      ),
    );
  }
}

class Skeleton extends StatefulWidget {
  const Skeleton({super.key, this.height = 80, this.width, this.radius = 20});
  final double height, radius;
  final double? width;

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    return AnimatedBuilder(
      animation: _c,
      builder: (_, _) => Container(
        height: widget.height, width: widget.width,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(widget.radius),
          gradient: LinearGradient(
            begin: Alignment(-1 + _c.value * 3, 0), end: Alignment(_c.value * 3, 0),
            colors: [b.surface2, b.surface, b.surface2],
          ),
        ),
      ),
    );
  }
}

void showToast(BuildContext context, String msg, {bool good = false}) {
  final m = ScaffoldMessenger.of(context);
  m.hideCurrentSnackBar();
  m.showSnackBar(SnackBar(
    content: Row(children: [if (good) const Padding(padding: EdgeInsets.only(right: 10), child: Icon(Icons.check_circle_rounded, color: Color(0xFF45D893), size: 20)), Expanded(child: Text(msg))]),
    duration: const Duration(milliseconds: 2400),
    margin: const EdgeInsets.fromLTRB(18, 0, 18, 110), elevation: 0,
  ));
}

Future<T?> showAppSheet<T>(BuildContext context, Widget Function(BuildContext) builder) {
  final b = context.brand;
  return showModalBottomSheet<T>(
    context: context, isScrollControlled: true, useSafeArea: true, backgroundColor: b.bg, showDragHandle: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (c) => Padding(padding: EdgeInsets.only(bottom: MediaQuery.of(c).viewInsets.bottom), child: builder(c)),
  );
}

/// One tappable list row used in every card list.
class ListRow extends StatelessWidget {
  const ListRow({super.key, this.leading, required this.title, this.subtitle, this.trailing, this.onTap, this.divider = true, this.dividerIndent = 16, this.titleColor});
  final Widget? leading, trailing;
  final double dividerIndent;
  final Color? titleColor;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      InkWell(
        onTap: onTap == null ? null : () { haptic(); onTap!(); },
        splashColor: b.accent.withValues(alpha: .12), highlightColor: b.accent.withValues(alpha: .06),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(children: [
            if (leading != null) ...[leading!, const SizedBox(width: 12)],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: titleColor)),
                if (subtitle != null && subtitle!.isNotEmpty) Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: b.muted, fontSize: 13.5)),
              ]),
            ),
            ?trailing,
          ]),
        ),
      ),
      if (divider) Divider(height: 1, thickness: 1, indent: dividerIndent, endIndent: 16, color: b.line),
    ]);
  }
}

/// A card holding rows, with the last divider removed.
class RowCard extends StatelessWidget {
  const RowCard({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => AppCard(
        padding: EdgeInsets.zero,
        child: ClipRRect(borderRadius: BorderRadius.circular(22), child: Column(children: children)),
      );
}


class SegmentItem<T> {
  const SegmentItem(this.value, this.label, {this.icon, this.badge});
  final T value;
  final String label;
  final IconData? icon;
  final int? badge;
}

/// A soft track with a thumb that glides to the chosen option.
class Segmented<T> extends StatelessWidget {
  const Segmented({super.key, required this.items, required this.value, required this.onChanged});
  final List<SegmentItem<T>> items;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final on = Theme.of(context).colorScheme.onPrimary;
    final n = items.length;
    final i = items.indexWhere((e) => e.value == value).clamp(0, n - 1);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: b.surface2, borderRadius: BorderRadius.circular(20)),
      child: Stack(children: [
        AnimatedAlign(
          duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic,
          alignment: Alignment(n == 1 ? 0 : -1 + 2 * i / (n - 1), 0),
          child: FractionallySizedBox(
            widthFactor: 1 / n,
            child: Container(
              height: 48,
              decoration: BoxDecoration(
                color: b.accent, borderRadius: BorderRadius.circular(16),
                boxShadow: dark ? const [] : [BoxShadow(color: b.accent.withValues(alpha: .25), blurRadius: 12, offset: const Offset(0, 4))],
              ),
            ),
          ),
        ),
        Row(children: [
          for (final (k, e) in items.indexed)
            Expanded(
              child: Semantics(
                button: true, selected: k == i, label: e.badge == null ? e.label : '${e.label}, ${e.badge}', excludeSemantics: true,
                child: Pressable(
                  onTap: k == i ? null : () => onChanged(e.value), scale: .95,
                  child: SizedBox(
                    height: 48,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            if (e.icon != null) ...[Icon(e.icon, size: 19, color: k == i ? on : b.ink), const SizedBox(width: 6)],
                            AnimatedDefaultTextStyle(
                              duration: const Duration(milliseconds: 200), curve: Curves.easeOutCubic,
                              style: TextStyle(color: k == i ? on : b.ink, fontWeight: k == i ? FontWeight.w800 : FontWeight.w600, fontSize: 15),
                              child: Text(e.label),
                            ),
                            if (e.badge != null) ...[
                              const SizedBox(width: 6),
                              AnimatedDefaultTextStyle(
                                duration: const Duration(milliseconds: 200), curve: Curves.easeOutCubic,
                                style: num(TextStyle(color: k == i ? on.withValues(alpha: .85) : b.muted, fontWeight: FontWeight.w700, fontSize: 13.5)),
                                child: Text('${e.badge}'),
                              ),
                            ],
                          ]),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      ]),
    );
  }
}
