import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/env.dart';
import '../providers/style_profile_provider.dart';
import '../models/outfit_analysis.dart';
import '../models/shopping.dart';
import '../models/style_profile.dart';
import '../services/gemini_service.dart';
import '../services/image_host_service.dart';
import '../services/price_compare_service.dart';
import '../services/shopping_service.dart';
import '../widgets/image_source_sheet.dart';
import '../widgets/style_profile_banner.dart';

/// 사진 한 장 → 비슷한 상품을 쇼핑몰에서 찾아 가격 순위 1~10위.
class PriceComparePage extends ConsumerStatefulWidget {
  const PriceComparePage({super.key, this.gemini, this.compare});

  final GeminiService? gemini;
  final PriceCompareService? compare;

  @override
  ConsumerState<PriceComparePage> createState() => _PriceComparePageState();
}

class _PriceComparePageState extends ConsumerState<PriceComparePage> {
  late final GeminiService _gemini = widget.gemini ?? GeminiService();
  late final PriceCompareService _compareService =
      widget.compare ??
      PriceCompareService(gemini: _gemini, imageHost: FirebaseImageHost());
  final _picker = ImagePicker();

  UploadImage? _image;
  String? _loadingMessage;
  String? _error;
  ShoppingAnalysis? _analysis;

  /// 이번 결과를 만드는 데 실제로 검색한 검색어들.
  List<String> _usedQueries = const [];
  List<ShoppingProduct> _products = const [];
  ShoppingSort _sort = ShoppingSort.lowestPrice;

  /// AI가 상품 사진까지 비교했는지 (false면 상품명으로만 거른 결과).
  bool _visuallyChecked = true;

  /// 마지막 검색 정보 (사진 검색 여부, SerpApi 사용 횟수 등).
  PriceCompareResult? _lastResult;

  bool get _loading => _loadingMessage != null;

  /// 내 취향의 예산 이하 상품만 볼지 (예산을 정했을 때만 의미 있다).
  bool _withinBudget = true;

  int? get _budget => ref.watch(styleProfileProvider).maxBudget;

  List<ShoppingProduct> get _ranked => ShoppingService.rank(
    _products,
    sort: _sort,
    maxPrice: _withinBudget ? _budget?.toDouble() : null,
  );

  Future<void> _pickImage() async {
    final source = await showImageSourceSheet(context);
    if (source == null) return;
    try {
      final file = await _picker.pickImage(
        source: source,
        maxWidth: pickMaxSize,
        maxHeight: pickMaxSize,
        imageQuality: pickQuality,
      );
      if (file == null) return;
      final image = await uploadImageFromFile(file);
      setState(() {
        _image = image;
        _error = null;
      });
    } catch (e) {
      setState(() => _error = '사진을 불러오지 못했습니다: $e');
    }
  }

  void _setStatus(String message) {
    if (mounted) setState(() => _loadingMessage = message);
  }

  Future<void> _compare() async {
    final image = _image;
    if (image == null) return;
    setState(() {
      _loadingMessage = 'AI가 상품을 분석하는 중…';
      _error = null;
      _analysis = null;
      _usedQueries = const [];
      _products = const [];
    });
    try {
      final analysis = await _gemini.analyzeForShopping(
        image,
        profileNote: ref.read(styleProfileProvider).promptNote,
        onStatus: _setStatus,
      );
      if (!mounted) return;
      if (!analysis.isFashionItem || analysis.shoppingQueries.isEmpty) {
        setState(() {
          _loadingMessage = null;
          _error = '사진에서 상품을 찾지 못했어요. 아이템이 잘 보이는 사진으로 다시 시도해 주세요.';
        });
        return;
      }
      setState(() => _analysis = analysis);
      // 첫 검색은 검색어를 차례로 시도해서 같은 종류 상품을 충분히 모은다.
      await _search();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingMessage = null;
        _error = e.toString();
      });
    }
  }

  /// 쇼핑 검색 + AI 사진 비교. [queries]를 주면 그 검색어로만 검색한다
  /// (검색어마다 SerpApi 무료 한도에서 1회 차감).
  Future<void> _search([List<String>? queries]) async {
    final image = _image;
    final analysis = _analysis;
    if (image == null || analysis == null) return;
    setState(() {
      _usedQueries = const [];
      _loadingMessage = '쇼핑몰에서 비슷한 상품을 찾는 중…';
      _error = null;
      _products = const [];
    });
    try {
      final result = await _compareService.findSimilar(
        image,
        analysis,
        queries: queries,
        onStatus: _setStatus,
      );
      if (!mounted) return;
      setState(() {
        _usedQueries = result.usedQueries;
        _products = result.products;
        _visuallyChecked = result.visuallyChecked;
        _lastResult = result;
        _loadingMessage = null;
        if (result.products.isEmpty) {
          _error = result.candidateCount == 0
              ? '검색 결과가 없어요. 다른 검색어를 눌러 보세요.'
              : '상품 ${result.candidateCount}개를 비교했지만 충분히 비슷한 상품이 없었어요. '
                    '다른 검색어를 눌러 보세요.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingMessage = null;
        _error = e.toString();
      });
    }
  }

  String _footerText() {
    final r = _lastResult;
    final lines = <String>[
      _visuallyChecked
          ? 'AI가 상품 사진을 올린 사진과 비교해서 비슷한 상품만 골랐어요.'
          : 'AI 사진 비교에 실패해서 상품명으로만 거른 결과예요.',
      '가격은 검색 시점 기준이며 배송비가 빠져 있을 수 있어요.',
      if (r != null && r.lensError != null)
        '사진 검색을 못 해서 검색어로만 찾았어요: ${r.lensError}',
      if (r != null)
        '검색 결과: ${r.lensUsed ? 'Google 렌즈' : ''}'
            '${r.lensUsed && r.usedQueries.isNotEmpty ? ' + ' : ''}'
            '${r.usedQueries.isNotEmpty ? 'Google 쇼핑' : ''} (SerpApi ${r.searchCount}회 사용)',
    ];
    return lines.join('\n');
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
    final theme = Theme.of(context);
    final analysis = _analysis;
    final ranked = _ranked;
    final budget = _budget;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          '사진 한 장으로 최저가 찾기',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '옷이나 신발 사진을 올리면 비슷한 상품을 쇼핑몰에서 찾아 가격 순위로 보여드려요.',
          style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        const StyleProfileBanner(),
        const SizedBox(height: 16),
        if (!Env.hasGeminiKey || !_compareService.isConfigured)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: _Notice(
              message:
                  '${[if (!Env.hasGeminiKey) 'GEMINI_API_KEY', if (!_compareService.isConfigured) 'SERPAPI_API_KEY'].join(', ')}'
                  '가 없습니다. env.json에 키를 넣고\n'
                  'flutter run --dart-define-from-file=env.json 으로 실행하세요.',
            ),
          ),
        _SingleUploadArea(image: _image, enabled: !_loading, onTap: _pickImage),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _image == null || _loading ? null : _compare,
          icon: const Icon(Icons.price_check),
          label: const Text('비슷한 상품 가격 비교'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        ),
        if (analysis != null) ...[
          const SizedBox(height: 24),
          _QueryCard(
            analysis: analysis,
            selected: _usedQueries,
            enabled: !_loading,
            onSelect: (q) {
              if (_usedQueries.length != 1 || _usedQueries.first != q) {
                _search([q]);
              }
            },
          ),
        ],
        if (_loading) ...[
          const SizedBox(height: 24),
          const Center(child: CircularProgressIndicator()),
          const SizedBox(height: 12),
          Text(_loadingMessage!, textAlign: TextAlign.center),
        ],
        if (_error != null) ...[
          const SizedBox(height: 16),
          _Notice(message: _error!),
        ],
        if (budget != null && _products.isNotEmpty && !_loading) ...[
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: FilterChip(
              label: Text('예산 ${formatBudget(budget)} 이하만'),
              selected: _withinBudget,
              onSelected: (v) => setState(() => _withinBudget = v),
            ),
          ),
          if (ranked.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: _Notice(
                message:
                    '예산 이하 상품이 없어요. 필터를 끄면 상품 ${_products.length}개를 모두 볼 수 있어요.',
              ),
            ),
        ],
        if (ranked.isNotEmpty && !_loading) ...[
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: Text(
                  '가격 순위 TOP ${ranked.length}',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              SegmentedButton<ShoppingSort>(
                showSelectedIcon: false,
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
                segments: const [
                  ButtonSegment(
                    value: ShoppingSort.lowestPrice,
                    label: Text('최저가순'),
                  ),
                  ButtonSegment(
                    value: ShoppingSort.similarity,
                    label: Text('유사도순'),
                  ),
                ],
                selected: {_sort},
                onSelectionChanged: (s) => setState(() => _sort = s.first),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < ranked.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _ProductTile(
                rank: i + 1,
                product: ranked[i],
                onTap: () => _open(ranked[i].link),
              ),
            ),
          Text(
            _footerText(),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

class _SingleUploadArea extends StatelessWidget {
  const _SingleUploadArea({
    required this.image,
    required this.enabled,
    required this.onTap,
  });

  final UploadImage? image;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        height: 220,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: image == null
            ? Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.add_photo_alternate_outlined,
                    size: 56,
                    color: scheme.primary,
                  ),
                  const SizedBox(height: 12),
                  const Text('가격을 비교할 아이템 사진을 올려주세요'),
                  const SizedBox(height: 4),
                  Text(
                    '탭해서 앨범에서 선택하거나 촬영',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ],
              )
            : Stack(
                fit: StackFit.expand,
                children: [
                  Image.memory(image!.bytes, fit: BoxFit.contain),
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: FilledButton.tonalIcon(
                      onPressed: enabled ? onTap : null,
                      icon: const Icon(Icons.refresh),
                      label: const Text('사진 변경'),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// AI가 분석한 상품 + 검색어 선택 칩.
class _QueryCard extends StatelessWidget {
  const _QueryCard({
    required this.analysis,
    required this.selected,
    required this.enabled,
    required this.onSelect,
  });

  final ShoppingAnalysis analysis;
  final List<String> selected;
  final bool enabled;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('AI 분석 결과', style: theme.textTheme.labelLarge),
            const SizedBox(height: 4),
            Text(
              analysis.itemName,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            if (analysis.description.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(analysis.description),
            ],
            const SizedBox(height: 12),
            Text('검색어 (눌러서 바꿔 검색)', style: theme.textTheme.titleSmall),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final q in analysis.shoppingQueries)
                  ChoiceChip(
                    label: Text(q),
                    selected: selected.contains(q),
                    onSelected: enabled ? (_) => onSelect(q) : null,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ProductTile extends StatelessWidget {
  const _ProductTile({
    required this.rank,
    required this.product,
    required this.onTap,
  });

  final int rank;
  final ShoppingProduct product;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final top3 = rank <= 3;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 28,
                child: Text(
                  '$rank',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: top3 ? scheme.primary : scheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 72,
                  height: 72,
                  child: product.thumbnail.isEmpty
                      ? ColoredBox(
                          color: scheme.surfaceContainerHighest,
                          child: const Icon(Icons.image_not_supported_outlined),
                        )
                      : Image.network(
                          product.thumbnail,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => ColoredBox(
                            color: scheme.surfaceContainerHighest,
                            child: const Icon(Icons.broken_image_outlined),
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Text(
                          formatWon(product),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (product.similarity != null) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.secondaryContainer,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '유사도 ${product.similarity}%',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.onSecondaryContainer,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (product.store.isNotEmpty) product.store,
                        if (product.rating != null)
                          '★ ${product.rating!.toStringAsFixed(1)}'
                              '${product.reviews != null ? ' (${product.reviews})' : ''}',
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.message});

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
            Icon(Icons.info_outline, color: scheme.onErrorContainer),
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

/// 원화 가격 표시. 쇼핑몰이 원화로 표시했으면 그대로, 아니면 숫자로 만든다.
String formatWon(ShoppingProduct p) {
  if (p.priceText.contains('₩') || p.priceText.contains('원')) {
    return p.priceText;
  }
  final digits = p.price.round().toString();
  final buf = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buf.write(',');
    buf.write(digits[i]);
  }
  return '$buf원';
}
