import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/style_profile_provider.dart';
import '../screens/style_profile_page.dart';
import '../theme/app_theme.dart';

/// 지금 반영 중인 내 취향 한 줄. 누르면 설정 화면으로 간다.
class StyleProfileBanner extends ConsumerWidget {
  const StyleProfileBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(styleProfileProvider);
    final theme = Theme.of(context);
    final text = profile.isEmpty
        ? '내 취향을 설정하면 더 잘 맞게 추천해 드려요'
        : '내 취향 반영 중 · ${profile.summary}';
    return Material(
      color: profile.isEmpty ? AppColors.soft : AppColors.cream,
      borderRadius: BorderRadius.circular(4),
      child: InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: () => Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const StyleProfilePage())),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              const Icon(Icons.tune, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const Icon(Icons.chevron_right, size: 18, color: AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }
}
