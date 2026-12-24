import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/outfit_gallery.dart';
import '../providers/favorites_provider.dart';
import '../theme/app_theme.dart';

/// 찜(하트) 버튼. [overlay]면 사진 위에 얹는 작은 원형 버튼.
class FavoriteButton extends ConsumerWidget {
  const FavoriteButton({super.key, required this.photo, this.overlay = false});

  final GalleryPhoto photo;
  final bool overlay;

  static const activeColor = Color(0xFFD94A4A);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 이 사진의 찜 여부만 본다: 다른 사진을 찜해도 이 버튼은 다시 그리지 않는다.
    final saved = ref.watch(
      favoritesProvider.select(
        (list) => list.any((p) => p.pinUrl == photo.pinUrl),
      ),
    );
    void toggle() => ref.read(favoritesProvider.notifier).toggle(photo);
    final icon = Icon(
      saved ? Icons.favorite : Icons.favorite_border,
      color: saved ? activeColor : (overlay ? AppColors.ink : null),
      size: overlay ? 18 : null,
    );
    final tooltip = saved ? '찜 해제' : '찜하기';
    if (!overlay) {
      return IconButton(onPressed: toggle, tooltip: tooltip, icon: icon);
    }
    return Semantics(
      button: true,
      selected: saved,
      label: tooltip,
      excludeSemantics: true,
      child: Material(
        color: Colors.white.withValues(alpha: 0.88),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: toggle,
          child: Padding(padding: const EdgeInsets.all(7), child: icon),
        ),
      ),
    );
  }
}
