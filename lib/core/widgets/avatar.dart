import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../providers.dart';
import '../theme/app_theme.dart';
import 'shapes.dart';

/// How many built-in avatars there are. The server accepts "p:0" to "p:11".
const kAvatarPresets = 12;

class _Art {
  const _Art(this.a, this.b, {this.shape, this.icon});
  final Color a, b;
  final String? shape; // x o t s
  final IconData? icon;
}

const _arts = <_Art>[
  _Art(Color(0xFF45D893), Color(0xFF14975F), shape: 't'),
  _Art(Color(0xFFFF8070), Color(0xFFE5533D), shape: 'o'),
  _Art(Color(0xFF7FA0FF), Color(0xFF3B63F5), shape: 'x'),
  _Art(Color(0xFFDC8AE6), Color(0xFFA03FAB), shape: 's'),
  _Art(Color(0xFF2DD4BF), Color(0xFF0F766E), icon: Icons.sports_esports_rounded),
  _Art(Color(0xFFFBBF24), Color(0xFFEA580C), icon: Icons.bolt_rounded),
  _Art(Color(0xFFFDE047), Color(0xFFF59E0B), icon: Icons.star_rounded),
  _Art(Color(0xFF818CF8), Color(0xFF4338CA), icon: Icons.rocket_launch_rounded),
  _Art(Color(0xFFFB7185), Color(0xFFBE123C), icon: Icons.favorite_rounded),
  _Art(Color(0xFF67E8F9), Color(0xFF0369A1), icon: Icons.diamond_rounded),
  _Art(Color(0xFFC084FC), Color(0xFF6D28D9), icon: Icons.music_note_rounded),
  _Art(Color(0xFFF97316), Color(0xFFB91C1C), icon: Icons.local_fire_department_rounded),
];

final _photos = <String, MemoryImage>{};

MemoryImage? _photo(String v) {
  final cached = _photos[v];
  if (cached != null) return cached;
  final i = v.indexOf(',');
  if (!v.startsWith('data:image/') || i < 0) return null;
  try {
    return _photos[v] = MemoryImage(base64Decode(v.substring(i + 1)));
  } on FormatException {
    return null;
  }
}

/// A data address for a picked photo, or null when the bytes are not a picture the server takes.
String? photoToAvatar(Uint8List bytes) {
  String? mime;
  if (bytes.length > 4 && bytes[0] == 0xFF && bytes[1] == 0xD8) {
    mime = 'jpeg';
  } else if (bytes.length > 4 && bytes[0] == 0x89 && bytes[1] == 0x50) {
    mime = 'png';
  } else if (bytes.length > 12 && bytes[0] == 0x52 && bytes[1] == 0x49 && bytes[8] == 0x57) {
    mime = 'webp';
  }
  if (mime == null) return null;
  final v = 'data:image/$mime;base64,${base64Encode(bytes)}';
  return v.length > 80000 ? null : v;
}

/// Draws a picture: a built-in avatar ("p:3"), a photo (a data address), or the person's first letter.
class AvatarView extends StatelessWidget {
  const AvatarView(this.name, this.value, {super.key, this.size = 42});
  final String name;
  final String? value;
  final double size;

  @override
  Widget build(BuildContext context) {
    final v = value;
    final preset = v != null && v.startsWith('p:') ? int.tryParse(v.substring(2)) : null;
    if (preset != null && preset >= 0 && preset < _arts.length) {
      final art = _arts[preset];
      return Container(
        width: size, height: size, alignment: Alignment.center,
        decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [art.a, art.b])),
        child: art.shape != null ? ShapeMark(art.shape!, size: size * .5, color: Colors.white) : Icon(art.icon, color: Colors.white, size: size * .56),
      );
    }
    final img = v == null ? null : _photo(v);
    if (img != null) {
      return Container(
        width: size, height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, image: DecorationImage(image: img, fit: BoxFit.cover)),
      );
    }
    final b = context.brand;
    final c = b.shape(['x', 'o', 't', 's'][name.runes.fold<int>(0, (a, c) => a + c) % 4]);
    return Container(
      width: size, height: size, alignment: Alignment.center,
      decoration: BoxDecoration(color: c.withValues(alpha: .15), shape: BoxShape.circle),
      child: Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(), style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: size * .42)),
    );
  }
}

/// A person's avatar as they chose it (only the two sign-in profiles can choose one).
class Avatar extends ConsumerWidget {
  const Avatar(this.name, {super.key, this.size = 42});
  final String name;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AvatarView(name, ref.watch(avatarsProvider)[name], size: size);
}
