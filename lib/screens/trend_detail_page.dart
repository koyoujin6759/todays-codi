import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../providers/app_providers.dart';
import '../theme/app_theme.dart';
import '../utils/links.dart';
import '../widgets/pinterest_photo_grid.dart';

/// 트렌드 컬러·아이템 하나: 설명 + 핀터레스트 코디 사진 ([trendPhotosProvider]).
class TrendDetailPage extends ConsumerWidget {
  const TrendDetailPage({
    super.key,
    required this.title,
    required this.note,
    required this.query,
    this.color,
  });

  final String title;
  final String note;

  /// 핀터레스트 검색어.
  final String query;

  /// 컬러 트렌드면 그 색.
  final Color? color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final color = this.color;
    final photos = ref.watch(trendPhotosProvider(query));
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (color != null)
            Container(height: 120, color: color)
          else
            const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
            child: Text(title, style: theme.textTheme.headlineSmall),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              note,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: AppColors.muted,
              ),
            ),
          ),
          const SizedBox(height: 20),
          switch (photos) {
            AsyncData(:final value) when value.isNotEmpty => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: PinterestPhotoGrid(photos: value, title: '$title 코디'),
            ),
            AsyncData() => const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: Text('코디 사진을 찾지 못했어요.'),
            ),
            AsyncError() => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  const Expanded(
                    child: Text('코디 사진을 불러오지 못했어요. 아래 버튼으로 핀터레스트에서 볼 수 있어요.'),
                  ),
                  TextButton(
                    onPressed: () => ref.invalidate(trendPhotosProvider(query)),
                    child: const Text('다시 시도'),
                  ),
                ],
              ),
            ),
            _ => const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            ),
          },
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: OutlinedButton.icon(
              onPressed: () => launchUrl(
                Uri.parse(pinterestSearchUrl(query)),
                mode: LaunchMode.externalApplication,
              ),
              icon: const Icon(Icons.open_in_new, size: 18),
              label: const Text('핀터레스트에서 더 보기'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
