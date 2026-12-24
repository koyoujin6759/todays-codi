import 'package:flutter/material.dart';

import '../models/outfit_gallery.dart';
import '../screens/gallery_photo_page.dart';
import 'favorite_button.dart';

/// 핀터레스트 사진을 2열로 쌓는다 (높이가 제각각인 핀터레스트식 배치).
/// 사진 크기를 미리 알고 있어서 로딩 중에도 자리가 흔들리지 않는다.
/// 사진을 누르면 크게 보는 화면([GalleryPhotoPage])을 열고, 오른쪽 위 하트로 찜한다.
class PinterestPhotoGrid extends StatelessWidget {
  const PinterestPhotoGrid({
    super.key,
    required this.photos,
    required this.title,
  });

  final List<GalleryPhoto> photos;

  /// 크게 보기 화면 제목 겸 접근성 설명 (예: "트렌치코트 코디").
  final String title;

  static const _gap = 8.0;

  @override
  Widget build(BuildContext context) {
    final columns = [<GalleryPhoto>[], <GalleryPhoto>[]];
    final heights = [0.0, 0.0];
    for (final photo in photos) {
      final col = heights[0] <= heights[1] ? 0 : 1;
      columns[col].add(photo);
      heights[col] += 1 / photo.aspectRatio;
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var c = 0; c < 2; c++) ...[
          if (c > 0) const SizedBox(width: _gap),
          Expanded(
            child: Column(
              children: [
                for (final photo in columns[c])
                  Padding(
                    padding: const EdgeInsets.only(bottom: _gap),
                    child: _Tile(
                      key: ValueKey(photo.pinUrl),
                      title: title,
                      photo: photo,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({super.key, required this.title, required this.photo});

  final String title;
  final GalleryPhoto photo;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: '$title 사진 크게 보기',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: Stack(
          children: [
            Material(
              color: scheme.surfaceContainerHighest,
              child: InkWell(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        GalleryPhotoPage(title: title, photo: photo),
                  ),
                ),
                child: AspectRatio(
                  aspectRatio: photo.aspectRatio,
                  child: Ink.image(
                    image: ResizeImage(
                      NetworkImage(photo.imageUrl),
                      width: 480,
                      policy: ResizeImagePolicy.fit,
                    ),
                    fit: BoxFit.cover,
                    onImageError: (_, _) {},
                  ),
                ),
              ),
            ),
            Positioned(
              top: 6,
              right: 6,
              child: FavoriteButton(photo: photo, overlay: true),
            ),
          ],
        ),
      ),
    );
  }
}
