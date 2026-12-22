import 'dart:async';

import 'package:http/http.dart' as http;

import '../models/outfit_analysis.dart';
import '../models/shopping.dart';
import 'gemini_service.dart';
import 'image_host_service.dart';
import 'shopping_service.dart';

class PriceCompareResult {
  const PriceCompareResult({
    required this.usedQueries,
    required this.products,
    required this.visuallyChecked,
    required this.candidateCount,
    this.lensUsed = false,
    this.lensError,
  });

  /// 실제로 검색한 검색어 (SerpApi 사용 횟수와 같다).
  final List<String> usedQueries;

  /// 기준 사진과 비슷하다고 판단된 상품 (유사도 포함).
  final List<ShoppingProduct> products;

  /// AI가 상품 사진을 직접 비교했는지. false면 상품명으로만 거른 결과.
  final bool visuallyChecked;

  /// AI 비교에 넣은 후보 수.
  final int candidateCount;

  /// 이미지 검색(구글 렌즈)을 했는지.
  final bool lensUsed;

  /// 이미지 검색을 못 했다면 그 이유 (텍스트 검색만 한 경우).
  final String? lensError;

  /// SerpApi 사용 횟수.
  int get searchCount => usedQueries.length + (lensUsed ? 1 : 0);
}

/// 사진 한 장 → 쇼핑 검색 → 후보 상품 사진을 AI로 비교 → 비슷한 상품만 남긴다.
///
/// 구글 쇼핑 결과는 상품명만으로는 색·모양을 알 수 없어서
/// (예: 브라운 플랫슈즈를 찾는데 블랙 로퍼나 티셔츠가 섞임) 상품 사진을 직접 비교한다.
class PriceCompareService {
  PriceCompareService({
    GeminiService? gemini,
    ShoppingService? shopping,
    this.imageHost,
    http.Client? imageClient,
    this.minSimilarity = 60,
    this.maxCandidates = 20,
  }) : _gemini = gemini ?? GeminiService(),
       _shopping = shopping ?? ShoppingService(),
       _imageClient = imageClient ?? http.Client();

  final GeminiService _gemini;
  final ShoppingService _shopping;
  final http.Client _imageClient;

  /// 이미지 검색용 사진 업로드. null이면 텍스트 검색만 한다.
  final ImageHost? imageHost;

  /// 이미지 검색 결과가 이만큼 있으면 텍스트 검색은 하지 않는다 (SerpApi 횟수 절약).
  static const _enoughFromLens = 8;

  /// 이 점수 이상인 상품만 결과에 남긴다.
  final int minSimilarity;

  /// AI 비교에 넣을 최대 후보 수 (많을수록 느려진다).
  final int maxCandidates;

  bool get isConfigured => _shopping.isConfigured;

  /// [queries]를 주면 이미지 검색 없이 그 검색어로만 텍스트 검색한다.
  Future<PriceCompareResult> findSimilar(
    UploadImage reference,
    ShoppingAnalysis analysis, {
    List<String>? queries,
    void Function(String message)? onStatus,
  }) async {
    final keywords = analysis.productKeywords;

    // 1) 이미지 검색: 사진을 잠깐 올려 구글 렌즈로 비슷해 보이는 상품을 찾는다.
    var lensProducts = <ShoppingProduct>[];
    var lensUsed = false;
    String? lensError;
    final host = imageHost;
    if (queries == null && host != null) {
      HostedImage? hosted;
      try {
        onStatus?.call('사진으로 비슷한 상품을 찾는 중…');
        hosted = await host.upload(reference);
        lensUsed = true;
        lensProducts = await _shopping.lensSearch(hosted.url);
      } catch (e) {
        lensError = '$e';
      } finally {
        // 검색이 끝나면 올린 사진은 바로 지운다.
        if (hosted != null) {
          try {
            await hosted.delete();
          } catch (_) {}
        }
      }
    }

    // 2) 텍스트 검색: 이미지 검색 결과가 부족할 때만 (검색어마다 SerpApi 1회).
    var usedQueries = <String>[];
    var textProducts = <ShoppingProduct>[];
    if (lensProducts.length < _enoughFromLens) {
      final search = await _shopping.searchBest(
        queries ?? analysis.shoppingQueries,
        keywords: keywords,
        enough: 8,
        onQuery: (i, q) {
          onStatus?.call(
            i == 0 ? '검색어로 상품을 더 찾는 중…' : '비슷한 상품이 적어서 "$q"(으)로 더 찾는 중…',
          );
        },
      );
      usedQueries = search.usedQueries;
      // 상품명에 종류가 맞는 상품이 충분하면 그중에서, 아니면 전체에서 고른다
      // (상품명에 종류가 안 적힌 정상 상품도 있어서 사진 비교로 한 번 더 기회를 준다).
      final matched = ShoppingService.filterByKeywords(
        search.products,
        keywords,
      );
      textProducts = matched.length >= 5 ? matched : search.products;
    }

    // 이미지 검색 결과를 앞에 두고 합친다 (중복 제거).
    final seen = <String>{};
    final pool = [
      for (final p in [...lensProducts, ...textProducts])
        if (seen.add(ShoppingService.dedupeKey(p))) p,
    ].take(maxCandidates).toList();

    PriceCompareResult byTitleOnly() => PriceCompareResult(
      usedQueries: usedQueries,
      products: [
        ...lensProducts,
        ...ShoppingService.filterByKeywords(textProducts, keywords),
      ],
      visuallyChecked: false,
      candidateCount: pool.length,
      lensUsed: lensUsed,
      lensError: lensError,
    );

    if (pool.isEmpty) return byTitleOnly();

    // 3) AI가 후보 상품 사진을 올린 사진과 직접 비교한다.
    onStatus?.call('상품 사진 ${pool.length}개를 가져오는 중…');
    final images = await Future.wait(
      pool.map((p) => _downloadImage(p.thumbnail)),
    );
    final withImages = [
      for (var i = 0; i < pool.length; i++)
        if (images[i] != null) (pool[i], images[i]!),
    ];
    if (withImages.isEmpty) return byTitleOnly();

    onStatus?.call('AI가 상품 사진 ${withImages.length}개를 비교하는 중…');
    final List<SimilarityScore> scores;
    try {
      scores = await _gemini.scoreSimilarity(reference, [
        for (final (p, img) in withImages)
          SimilarityCandidate(image: img, title: p.title),
      ], onStatus: onStatus);
    } on GeminiException {
      return byTitleOnly();
    }

    final kept = <ShoppingProduct>[];
    final scored = <int>{};
    for (final s in scores) {
      if (!s.sameType || s.similarity < minSimilarity) continue;
      if (!scored.add(s.candidate)) continue;
      kept.add(
        withImages[s.candidate - 1].$1.copyWith(similarity: s.similarity),
      );
    }
    return PriceCompareResult(
      usedQueries: usedQueries,
      products: kept,
      visuallyChecked: true,
      candidateCount: withImages.length,
      lensUsed: lensUsed,
      lensError: lensError,
    );
  }

  Future<UploadImage?> _downloadImage(String url) async {
    if (url.isEmpty) return null;
    try {
      final res = await _imageClient
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200 || res.bodyBytes.isEmpty) return null;
      final type = (res.headers['content-type'] ?? '').split(';').first.trim();
      const supported = {'image/jpeg', 'image/png', 'image/webp'};
      return UploadImage(
        bytes: res.bodyBytes,
        mimeType: supported.contains(type) ? type : 'image/jpeg',
      );
    } catch (_) {
      return null;
    }
  }
}
