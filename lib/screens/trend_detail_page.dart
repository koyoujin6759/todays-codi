import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/outfit_gallery.dart';
import '../services/pinterest_service.dart';
import '../theme/app_theme.dart';
import '../utils/links.dart';
import '../widgets/pinterest_photo_grid.dart';

/// 트렌드 컬러·아이템 하나: 설명 + 핀터레스트 코디 사진.
class TrendDetailPage extends StatefulWidget {
  const TrendDetailPage({
    super.key,
    required this.title,
    required this.note,
    required this.query,
    this.color,
    this.pinterest,
  });

  final String title;
  final String note;

  /// 핀터레스트 검색어.
  final String query;

  /// 컬러 트렌드면 그 색.
  final Color? color;
  final PinterestService? pinterest;

  @override
  State<TrendDetailPage> createState() => _TrendDetailPageState();
}

class _TrendDetailPageState extends State<TrendDetailPage> {
  late final Future<List<GalleryPhoto>> _photos =
      (widget.pinterest ?? PinterestService()).searchAll([widget.query]);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = widget.color;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (color != null)
            Container(height: 120, color: color)
          else
            const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
            child: Text(widget.title, style: theme.textTheme.headlineSmall),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              widget.note,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: AppColors.muted,
              ),
            ),
          ),
          const SizedBox(height: 20),
          FutureBuilder<List<GalleryPhoto>>(
            future: _photos,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final photos = snapshot.data ?? const <GalleryPhoto>[];
              if (photos.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Text(
                    snapshot.hasError
                        ? '코디 사진을 불러오지 못했어요. 아래 버튼으로 핀터레스트에서 볼 수 있어요.'
                        : '코디 사진을 찾지 못했어요.',
                  ),
                );
              }
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: PinterestPhotoGrid(
                  photos: photos,
                  title: '${widget.title} 코디',
                ),
              );
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: OutlinedButton.icon(
              onPressed: () => launchUrl(
                Uri.parse(pinterestSearchUrl(widget.query)),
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
