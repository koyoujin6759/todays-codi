import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/outfit_gallery.dart';
import '../widgets/favorite_button.dart';

/// 핀터레스트 사진을 크게 보는 화면 (코디 둘러보기, 코디 추천 결과).
class GalleryPhotoPage extends StatelessWidget {
  const GalleryPhotoPage({super.key, required this.title, required this.photo});

  /// 화면 제목 (예: "트렌치코트 코디").
  final String title;
  final GalleryPhoto photo;

  Future<void> _openPin(BuildContext context) async {
    final ok = await launchUrl(
      Uri.parse(photo.pinUrl),
      mode: LaunchMode.externalApplication,
    );
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('링크를 열 수 없습니다.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [FavoriteButton(photo: photo)],
      ),
      body: ListView(
        children: [
          InteractiveViewer(
            maxScale: 4,
            child: AspectRatio(
              aspectRatio: photo.aspectRatio,
              child: Image.network(
                photo.imageUrl,
                fit: BoxFit.cover,
                loadingBuilder: (context, child, progress) => progress == null
                    ? child
                    : Stack(
                        fit: StackFit.expand,
                        children: [
                          // 작은 사진을 먼저 보여주고 큰 사진으로 바꾼다.
                          Image.network(photo.thumbnailUrl, fit: BoxFit.cover),
                          const Center(child: CircularProgressIndicator()),
                        ],
                      ),
                errorBuilder: (_, _, _) => Container(
                  color: theme.colorScheme.surfaceContainerHighest,
                  alignment: Alignment.center,
                  child: const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.broken_image_outlined, size: 48),
                      SizedBox(height: 8),
                      Text('사진을 불러오지 못했어요.\n원본 핀이 삭제되었을 수 있어요.'),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (photo.title.isNotEmpty) ...[
                  Text(photo.title, style: theme.textTheme.titleMedium),
                  const SizedBox(height: 4),
                ],
                Text(
                  photo.pinner.isEmpty
                      ? '출처: Pinterest'
                      : '출처: Pinterest · @${photo.pinner}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => _openPin(context),
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Pinterest에서 보기'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
