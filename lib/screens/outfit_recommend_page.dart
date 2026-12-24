import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/env.dart';
import '../providers/style_profile_provider.dart';
import '../models/outfit_analysis.dart';
import '../services/gemini_service.dart';
import '../models/outfit_gallery.dart';
import '../services/pinterest_service.dart';
import '../utils/links.dart';
import '../widgets/image_source_sheet.dart';
import '../widgets/style_profile_banner.dart';
import '../widgets/pinterest_photo_grid.dart';

/// 사진 업로드(여러 장 가능) → AI 분석 → 코디 결과.
class OutfitRecommendPage extends ConsumerStatefulWidget {
  const OutfitRecommendPage({super.key, this.gemini, this.pinterest});

  final GeminiService? gemini;

  /// 코디 사진 검색 (핀터레스트).
  final PinterestService? pinterest;

  /// 한 번에 올릴 수 있는 사진 수 (예: 상의·하의·신발·가방).
  static const maxImages = 4;

  @override
  ConsumerState<OutfitRecommendPage> createState() =>
      _OutfitRecommendPageState();
}

class _OutfitRecommendPageState extends ConsumerState<OutfitRecommendPage> {
  late final GeminiService _gemini = widget.gemini ?? GeminiService();
  late final PinterestService _pinterest =
      widget.pinterest ?? PinterestService();
  final _picker = ImagePicker();

  final List<UploadImage> _images = [];

  /// 분석에 쓴 사진들 (분석 후 사진을 바꿔도 결과 카드의 썸네일은 유지).
  List<UploadImage> _analyzedImages = const [];
  String? _loadingMessage;
  String? _error;
  OutfitAnalysis? _analysis;
  List<GalleryPhoto> _results = const [];

  /// 핀터레스트 사진을 못 가져왔을 때의 이유 (그래도 링크로는 볼 수 있다).
  String? _photoError;

  bool get _loading => _loadingMessage != null;
  int get _remaining => OutfitRecommendPage.maxImages - _images.length;

  Future<void> _pickImages(ImageSource source) async {
    try {
      final List<XFile> files;
      if (source == ImageSource.gallery && _remaining > 1) {
        files = await _picker.pickMultiImage(
          maxWidth: pickMaxSize,
          maxHeight: pickMaxSize,
          imageQuality: pickQuality,
          limit: _remaining,
        );
      } else {
        final file = await _picker.pickImage(
          source: source,
          maxWidth: pickMaxSize,
          maxHeight: pickMaxSize,
          imageQuality: pickQuality,
        );
        files = [?file];
      }
      if (files.isEmpty) return;
      final uploads = await Future.wait(
        files.take(_remaining).map(uploadImageFromFile),
      );
      setState(() {
        _images.addAll(uploads);
        _error = null;
      });
    } catch (e) {
      setState(() => _error = '사진을 불러오지 못했습니다: $e');
    }
  }

  void _removeImage(int index) => setState(() => _images.removeAt(index));

  Future<void> _showSourcePicker() async {
    final source = await showImageSourceSheet(
      context,
      gallerySubtitle: _remaining > 1
          ? '최대 $_remaining장까지 한 번에 선택할 수 있어요'
          : null,
    );
    if (source != null) await _pickImages(source);
  }

  Future<void> _recommend() async {
    if (_images.isEmpty) return;
    final images = List<UploadImage>.of(_images);
    setState(() {
      _loadingMessage = images.length > 1
          ? 'AI가 아이템 ${images.length}개를 분석하는 중…'
          : 'AI가 아이템을 분석하는 중…';
      _error = null;
      _analysis = null;
      _results = const [];
      _photoError = null;
    });
    try {
      final analysis = await _gemini.analyze(
        images,
        profileNote: ref.read(styleProfileProvider).promptNote,
        onStatus: (message) {
          if (mounted) setState(() => _loadingMessage = message);
        },
      );
      if (!mounted) return;
      if (!analysis.hasFashionItem) {
        setState(() {
          _loadingMessage = null;
          _error = '사진에서 옷이나 신발을 찾지 못했어요. 아이템이 잘 보이는 사진으로 다시 시도해 주세요.';
        });
        return;
      }
      setState(() {
        _analysis = analysis;
        _analyzedImages = images;
        _loadingMessage = '핀터레스트에서 코디 사진을 찾는 중…';
      });
      List<GalleryPhoto> photos = const [];
      String? photoError;
      try {
        photos = await _pinterest.searchAll(analysis.pinterestQueries);
      } catch (e) {
        photoError = '$e';
      }
      if (!mounted) return;
      setState(() {
        _results = photos;
        _photoError = photoError;
        _loadingMessage = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingMessage = null;
        _error = e.toString();
      });
    }
  }

  Future<void> _open(String url) async {
    final ok = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
    if (!ok && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('링크를 열 수 없습니다.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final analysis = _analysis;
    final multi = analysis?.isMultiItem ?? false;
    return Scaffold(
      appBar: AppBar(title: const Text('코디 추천받기')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (!Env.hasGeminiKey) const _MissingKeyBanner(),
          const StyleProfileBanner(),
          const SizedBox(height: 16),
          _UploadArea(
            images: _images,
            enabled: !_loading,
            onAdd: _remaining > 0 ? _showSourcePicker : null,
            onRemove: _removeImage,
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _images.isEmpty || _loading ? null : _recommend,
            icon: const Icon(Icons.auto_awesome),
            label: Text(analysis == null ? '코디 추천받기' : '다시 추천받기'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
            ),
          ),
          if (_loading) ...[
            const SizedBox(height: 24),
            const Center(child: CircularProgressIndicator()),
            const SizedBox(height: 12),
            Text(_loadingMessage!, textAlign: TextAlign.center),
          ],
          if (_error != null) ...[
            const SizedBox(height: 16),
            _ErrorCard(message: _error!),
          ],
          if (analysis != null) ...[
            const SizedBox(height: 24),
            _OutfitCard(analysis: analysis),
            const SizedBox(height: 16),
            Text(
              multi ? '아이템별 분석' : 'AI 분석 결과',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < analysis.items.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _ItemCard(
                  item: analysis.items[i],
                  image: i < _analyzedImages.length ? _analyzedImages[i] : null,
                  // 여러 아이템일 때만 아이템 하나 기준 링크도 따로 제공.
                  onSearch: multi && analysis.items[i].pinterestQuery.isNotEmpty
                      ? () => _open(
                          pinterestSearchUrl(analysis.items[i].pinterestQuery),
                        )
                      : null,
                ),
              ),
          ],
          if (analysis != null && !_loading) ...[
            const SizedBox(height: 16),
            _ResultsSection(photos: _results, error: _photoError),
            const SizedBox(height: 24),
            _PinterestSection(
              title: '핀터레스트에서 더 보기',
              queries: analysis.pinterestQueries,
              onOpen: _open,
            ),
          ],
        ],
      ),
    );
  }
}

class _MissingKeyBanner extends StatelessWidget {
  const _MissingKeyBanner();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(bottom: 16),
      child: _ErrorCard(
        message:
            'GEMINI_API_KEY가 없습니다. env.json에 키를 넣고\n'
            'flutter run --dart-define-from-file=env.json 으로 실행하세요.',
      ),
    );
  }
}

class _UploadArea extends StatelessWidget {
  const _UploadArea({
    required this.images,
    required this.enabled,
    required this.onAdd,
    required this.onRemove,
  });

  final List<UploadImage> images;
  final bool enabled;

  /// 더 추가할 수 없으면 null.
  final VoidCallback? onAdd;
  final ValueChanged<int> onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final decoration = BoxDecoration(
      color: scheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: scheme.outlineVariant),
    );

    if (images.isEmpty) {
      return InkWell(
        onTap: enabled ? onAdd : null,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          height: 240,
          decoration: decoration,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.add_photo_alternate_outlined,
                size: 56,
                color: scheme.primary,
              ),
              const SizedBox(height: 12),
              const Text('옷이나 신발 사진을 올려주세요'),
              const SizedBox(height: 4),
              Text(
                '상의·하의·신발처럼 여러 장을 올리면\n하나의 코디로 묶어서 찾아드려요 (최대 ${OutfitRecommendPage.maxImages}장)',
                textAlign: TextAlign.center,
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '올린 사진 ${images.length}/${OutfitRecommendPage.maxImages}',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 160,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: images.length + (onAdd != null ? 1 : 0),
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              if (i == images.length) {
                return InkWell(
                  onTap: enabled ? onAdd : null,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    width: 120,
                    decoration: decoration.copyWith(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.add, color: scheme.primary),
                        const SizedBox(height: 4),
                        const Text('사진 추가'),
                      ],
                    ),
                  ),
                );
              }
              return _Thumbnail(
                image: images[i],
                label: '${i + 1}',
                onRemove: enabled ? () => onRemove(i) : null,
              );
            },
          ),
        ),
      ],
    );
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.image, required this.label, this.onRemove});

  final UploadImage image;
  final String label;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: 120,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.memory(image.bytes, fit: BoxFit.cover),
            Positioned(
              left: 6,
              top: 6,
              child: CircleAvatar(
                radius: 12,
                backgroundColor: Colors.black54,
                child: Text(
                  label,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
              ),
            ),
            if (onRemove != null)
              Positioned(
                right: 2,
                top: 2,
                child: IconButton.filledTonal(
                  tooltip: '사진 빼기',
                  visualDensity: VisualDensity.compact,
                  iconSize: 18,
                  onPressed: onRemove,
                  icon: const Icon(Icons.close),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.errorContainer,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.error_outline, color: scheme.onErrorContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: TextStyle(color: scheme.onErrorContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 전체 코디 요약 + 코디 팁.
class _OutfitCard extends StatelessWidget {
  const _OutfitCard({required this.analysis});

  final OutfitAnalysis analysis;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final multi = analysis.isMultiItem;
    final names = analysis.fashionItems.map((i) => i.itemName).join(' + ');
    return Card(
      margin: EdgeInsets.zero,
      color: theme.colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(multi ? '전체 코디' : '코디 추천', style: theme.textTheme.labelLarge),
            const SizedBox(height: 4),
            Text(
              names,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            if (analysis.outfitSummary.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(analysis.outfitSummary),
            ],
            if (analysis.stylingTips.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('코디 팁', style: theme.textTheme.titleSmall),
              for (final tip in analysis.stylingTips)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('• $tip'),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 사진 한 장의 아이템 분석.
class _ItemCard extends StatelessWidget {
  const _ItemCard({required this.item, this.image, this.onSearch});

  final ItemAnalysis item;
  final UploadImage? image;
  final VoidCallback? onSearch;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (image != null) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.memory(
                  image!.bytes,
                  width: 72,
                  height: 96,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: item.isFashionItem
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.itemName,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final tag in [
                              item.category,
                              item.style,
                              ...item.colors,
                            ])
                              if (tag.isNotEmpty)
                                Chip(
                                  label: Text(tag),
                                  visualDensity: VisualDensity.compact,
                                ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(item.description),
                        if (onSearch != null)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: onSearch,
                              icon: const Icon(Icons.open_in_new, size: 16),
                              label: const Text('이 아이템만 핀터레스트에서 보기'),
                            ),
                          ),
                      ],
                    )
                  : Text(
                      '이 사진에서는 패션 아이템을 찾지 못해서 코디에서 뺐어요.',
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ResultsSection extends StatelessWidget {
  const _ResultsSection({required this.photos, this.error});

  final List<GalleryPhoto> photos;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('핀터레스트 코디 사진', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        if (photos.isEmpty)
          Text(
            error == null
                ? '비슷한 코디 사진을 찾지 못했어요. 아래 핀터레스트 검색을 이용해 보세요.'
                : '코디 사진을 불러오지 못했어요. 아래 핀터레스트 검색을 이용해 보세요.\n($error)',
          )
        else ...[
          PinterestPhotoGrid(photos: photos, title: '추천 코디'),
          Text(
            '사진 출처: Pinterest · 사진을 누르면 크게 보고 원본 핀으로 이동할 수 있어요.',
            style: muted,
          ),
        ],
      ],
    );
  }
}

class _PinterestSection extends StatelessWidget {
  const _PinterestSection({
    required this.title,
    required this.queries,
    required this.onOpen,
  });

  final String title;
  final List<String> queries;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    if (queries.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final q in queries)
              ActionChip(
                avatar: const Icon(Icons.open_in_new, size: 16),
                label: Text(q),
                onPressed: () => onOpen(pinterestSearchUrl(q)),
              ),
          ],
        ),
      ],
    );
  }
}
