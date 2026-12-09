import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../providers.dart';

/// "Choose your avatar", like setting up a PlayStation profile: pick a built-in avatar or a photo.
Future<void> showAvatarSheet(BuildContext context, {bool firstTime = false}) =>
    showAppSheet<void>(context, (_) => AvatarSheet(firstTime: firstTime));

class AvatarSheet extends ConsumerStatefulWidget {
  const AvatarSheet({super.key, this.firstTime = false});
  final bool firstTime;
  @override
  ConsumerState<AvatarSheet> createState() => _AvatarSheetState();
}

class _AvatarSheetState extends ConsumerState<AvatarSheet> {
  late String? choice = ref.read(avatarsProvider)[ref.read(authControllerProvider).user];
  bool busy = false;
  String? error;

  Future<void> _photo() async {
    try {
      final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 256, maxHeight: 256, imageQuality: 80);
      if (f == null || !mounted) return;
      final v = photoToAvatar(await f.readAsBytes());
      if (!mounted) return;
      setState(() {
        if (v == null) {
          error = 'That picture could not be used. Try a different one.';
        } else {
          choice = v;
          error = null;
        }
      });
    } catch (_) {
      if (mounted) setState(() => error = 'Could not open your photos.');
    }
  }

  Future<void> _save() async {
    setState(() { busy = true; error = null; });
    final err = await ref.read(authControllerProvider.notifier).setAvatar(choice);
    if (!mounted) return;
    if (err == null) {
      Navigator.of(context).pop();
    } else {
      setState(() { busy = false; error = err; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    final user = ref.watch(authControllerProvider).user ?? '';
    final isPhoto = choice != null && choice!.startsWith('data:');
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 22),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(widget.firstTime ? 'Welcome, $user' : 'Choose your avatar', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, letterSpacing: -.5)),
        const SizedBox(height: 4),
        Text(widget.firstTime ? 'Pick a picture for your profile.' : 'This is the picture on the sign-in screen.', style: TextStyle(color: b.muted, fontWeight: FontWeight.w600)),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: b.accent, width: 3), boxShadow: [BoxShadow(color: b.accent.withValues(alpha: .45), blurRadius: 24)]),
          child: AvatarView(user, choice, size: 104),
        ),
        const SizedBox(height: 20),
        Wrap(
          alignment: WrapAlignment.center, spacing: 12, runSpacing: 12,
          children: [
            for (var i = 0; i < kAvatarPresets; i++)
              Semantics(
                button: true, selected: choice == 'p:$i', label: 'Avatar ${i + 1}',
                child: GestureDetector(
                  onTap: () { haptic(); setState(() { choice = 'p:$i'; error = null; }); },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: choice == 'p:$i' ? b.accent : Colors.transparent, width: 3)),
                    child: AvatarView(user, 'p:$i', size: 56),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 18),
        Row(children: [
          Expanded(child: AppButton(label: isPhoto ? 'Change photo' : 'Use a photo', icon: const Icon(Icons.photo_library_rounded, size: 20), secondary: true, onTap: busy ? null : _photo)),
          if (choice != null) ...[
            const SizedBox(width: 10),
            Expanded(child: AppButton(label: 'Remove', secondary: true, onTap: busy ? null : () => setState(() { choice = null; error = null; }))),
          ],
        ]),
        if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, textAlign: TextAlign.center, style: TextStyle(color: b.o, fontWeight: FontWeight.w800))),
        const SizedBox(height: 14),
        AppButton(label: 'Save', busy: busy, onTap: busy ? null : _save),
        if (widget.firstTime) TextButton(onPressed: busy ? null : () => Navigator.of(context).pop(), child: Text('Not now', style: TextStyle(color: b.muted, fontWeight: FontWeight.w700))),
      ]),
    );
  }
}
