import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/env.dart';
import '../models/chat.dart';
import '../models/shopping.dart';

class ShoppingException implements Exception {
  ShoppingException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// 정렬 방식.
enum ShoppingSort { lowestPrice, similarity }

/// SerpApi(구글 쇼핑 검색 결과)로 비슷한 상품과 가격을 찾는다.
///
/// 무료 플랜은 월 250회. 검색 한 번이 1회로 계산된다.
class ShoppingService {
  ShoppingService({http.Client? client, String? apiKey})
    : _client = client ?? http.Client(),
      _apiKey = apiKey ?? Env.serpApiKey;

  final http.Client _client;
  final String _apiKey;

  bool get isConfigured => _apiKey.isNotEmpty;

  /// [query]로 검색한 상품 목록 (관련도 순, 가격 없는 상품 제외).
  Future<List<ShoppingProduct>> search(String query) async {
    final body = await _get({
      'engine': 'google_shopping',
      'q': query,
      'gl': 'kr',
      'hl': 'ko',
      'google_domain': 'google.co.kr',
    });
    return parseResponse(body);
  }

  /// 구글 렌즈로 [imageUrl]과 비슷해 보이는 상품 (가격이 있는 것만, 관련도 순).
  ///
  /// 텍스트 검색보다 색·모양이 비슷한 상품을 훨씬 잘 찾지만,
  /// 공개 URL이 필요하고 결과 중 일부만 가격을 알려준다.
  Future<List<ShoppingProduct>> lensSearch(String imageUrl) async {
    final body = await _get({
      'engine': 'google_lens',
      'url': imageUrl,
      'country': 'kr',
      'hl': 'ko',
    });
    return parseLensResponse(body);
  }

  /// 구글 이미지 검색으로 코디 사진을 찾는다 (SerpApi 1회).
  Future<List<ChatPhoto>> searchImages(String query, {int limit = 8}) async {
    final body = await _get({
      'engine': 'google_images',
      'q': query,
      'gl': 'kr',
      'hl': 'ko',
    });
    return parseImagesResponse(body, limit: limit);
  }

  static List<ChatPhoto> parseImagesResponse(String body, {int limit = 8}) {
    final decoded = jsonDecode(body) as Map<String, dynamic>;
    if (decoded['error'] is String) {
      final error = decoded['error'] as String;
      if (error.contains("hasn't returned any results")) return const [];
      throw ShoppingException('이미지 검색 오류: $error');
    }
    final results = decoded['images_results'];
    if (results is! List) return const [];
    final photos = <ChatPhoto>[];
    final seen = <String>{};
    for (final r in results.whereType<Map<String, dynamic>>()) {
      final thumbnail = r['thumbnail'] as String? ?? '';
      final link = r['link'] as String? ?? '';
      // 쇼핑몰 상품 사진(옷만 찍힌 사진)은 코디 사진이 아니라서 뺀다.
      if (r['is_product'] == true) continue;
      if (thumbnail.isEmpty || link.isEmpty || !seen.add(link)) continue;
      photos.add(
        ChatPhoto(
          thumbnail: thumbnail,
          pageUrl: link,
          title: (r['title'] as String? ?? '').trim(),
          source: (r['source'] as String? ?? '').trim(),
        ),
      );
      if (photos.length >= limit) break;
    }
    return photos;
  }

  Future<String> _get(Map<String, String> params) async {
    if (!isConfigured) {
      throw ShoppingException('SERPAPI_API_KEY가 설정되지 않았습니다.');
    }
    final uri = Uri.https('serpapi.com', '/search.json', {
      ...params,
      'api_key': _apiKey,
    });
    final http.Response res;
    try {
      res = await _client.get(uri).timeout(const Duration(seconds: 40));
    } on TimeoutException {
      throw ShoppingException('쇼핑 검색 응답이 너무 오래 걸립니다. 잠시 후 다시 시도해 주세요.');
    } catch (e) {
      throw ShoppingException('쇼핑 검색에 실패했습니다: $e');
    }
    final body = utf8.decode(res.bodyBytes, allowMalformed: true);
    if (res.statusCode != 200) {
      throw ShoppingException(
        '쇼핑 검색 오류 (${res.statusCode}): ${_errorMessage(body)}',
      );
    }
    return body;
  }

  static List<ShoppingProduct> parseLensResponse(String body) {
    final decoded = jsonDecode(body) as Map<String, dynamic>;
    if (decoded['error'] is String) {
      final error = decoded['error'] as String;
      if (error.contains("hasn't returned any results")) return const [];
      throw ShoppingException('이미지 검색 오류: $error');
    }
    final matches = decoded['visual_matches'];
    if (matches is! List) return const [];
    final products = <ShoppingProduct>[];
    final seen = <String>{};
    for (final r in matches.whereType<Map<String, dynamic>>()) {
      final price = r['price'];
      if (price is! Map) continue;
      final value = (price['extracted_value'] as num?)?.toDouble();
      final title = (r['title'] as String? ?? '').trim();
      final link = r['link'] as String? ?? '';
      if (value == null || value <= 0 || title.isEmpty || link.isEmpty) {
        continue;
      }
      final product = ShoppingProduct(
        title: title,
        price: value,
        priceText: (price['value'] as String? ?? '').replaceAll('*', ''),
        store: r['source'] as String? ?? '',
        link: link,
        thumbnail: r['thumbnail'] as String? ?? '',
        relevanceRank: products.length + 1,
        rating: (r['rating'] as num?)?.toDouble(),
        reviews: (r['reviews'] as num?)?.toInt(),
      );
      if (!seen.add(dedupeKey(product))) continue;
      products.add(product);
    }
    return products;
  }

  /// 검색어를 차례로 시도해서, 같은 종류([keywords]) 상품이 [enough]개 이상 모이면 멈춘다.
  ///
  /// 구글 쇼핑(한국)은 검색어에 따라 결과가 크게 흔들려서
  /// (예: "여성 가죽 플랫 슈즈" → 담배 케이스) 검색어 하나만 믿을 수 없다.
  /// 검색어마다 무료 한도에서 1회씩 차감된다.
  Future<ShoppingSearchResult> searchBest(
    List<String> queries, {
    List<String> keywords = const [],
    int enough = 5,
    void Function(int index, String query)? onQuery,
  }) async {
    final used = <String>[];
    final merged = <ShoppingProduct>[];
    final seen = <String>{};
    for (var i = 0; i < queries.length; i++) {
      final query = queries[i];
      onQuery?.call(i, query);
      used.add(query);
      for (final p in await search(query)) {
        if (!seen.add(dedupeKey(p))) continue;
        // 앞 검색어 결과가 관련도에서 앞서도록 순위를 이어 붙인다.
        merged.add(p.copyWith(relevanceRank: merged.length + 1));
      }
      if (keywords.isEmpty ||
          filterByKeywords(merged, keywords).length >= enough) {
        break;
      }
    }
    return ShoppingSearchResult(usedQueries: used, products: merged);
  }

  static List<ShoppingProduct> parseResponse(String body) {
    final decoded = jsonDecode(body) as Map<String, dynamic>;
    if (decoded['error'] is String) {
      final error = decoded['error'] as String;
      // 결과가 없을 때도 error로 온다.
      if (error.contains("hasn't returned any results")) return const [];
      throw ShoppingException('쇼핑 검색 오류: $error');
    }
    final results = decoded['shopping_results'];
    if (results is! List) return const [];

    final products = <ShoppingProduct>[];
    final seen = <String>{};
    for (final r in results.whereType<Map<String, dynamic>>()) {
      final price = _price(r);
      final title = (r['title'] as String? ?? '').trim();
      final link = (r['link'] ?? r['product_link']) as String? ?? '';
      if (price == null || price <= 0 || title.isEmpty || link.isEmpty) {
        continue;
      }
      final store = r['source'] as String? ?? '';
      final product = ShoppingProduct(
        title: title,
        price: price,
        priceText: r['price'] as String? ?? '',
        store: store,
        link: link,
        thumbnail: r['thumbnail'] as String? ?? '',
        relevanceRank: products.length + 1,
        rating: (r['rating'] as num?)?.toDouble(),
        reviews: (r['reviews'] as num?)?.toInt(),
      );
      if (!seen.add(dedupeKey(product))) continue;
      products.add(product);
    }
    return products;
  }

  /// 순위를 매긴다 (AI가 비슷하다고 고른 상품 대상).
  ///
  /// 최저가순: 가격 오름차순. 유사도순: 유사도 내림차순, 같으면 싼 것부터.
  /// [maxPrice]를 주면 그 가격(원) 이하 상품만.
  static List<ShoppingProduct> rank(
    List<ShoppingProduct> products, {
    ShoppingSort sort = ShoppingSort.lowestPrice,
    int limit = 10,
    double? maxPrice,
  }) {
    final sorted = [
      for (final p in products)
        if (maxPrice == null || p.price <= maxPrice) p,
    ];
    switch (sort) {
      case ShoppingSort.lowestPrice:
        sorted.sort((a, b) => a.price.compareTo(b.price));
      case ShoppingSort.similarity:
        sorted.sort((a, b) {
          final bySimilarity = (b.similarity ?? -1).compareTo(
            a.similarity ?? -1,
          );
          return bySimilarity != 0 ? bySimilarity : a.price.compareTo(b.price);
        });
    }
    return sorted.take(limit).toList();
  }

  /// 상품명에 [keywords] 중 하나라도 들어간 상품 (대소문자·띄어쓰기 무시).
  static List<ShoppingProduct> filterByKeywords(
    List<ShoppingProduct> products,
    List<String> keywords,
  ) {
    final keys = keywords.map(_normalize).where((k) => k.isNotEmpty).toList();
    if (keys.isEmpty) return products;
    return products.where((p) {
      final title = _normalize(p.title);
      return keys.any(title.contains);
    }).toList();
  }

  static String _normalize(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'\s+'), '');

  /// 같은 쇼핑몰·같은 가격·같은 상품명(사이즈/옵션만 다름)은 같은 상품으로 본다.
  static String dedupeKey(ShoppingProduct p) =>
      '${p.store}|${p.price}|${_baseTitle(p.title)}';

  /// "빌츠 레더 첼시 부츠 블랙 / 250" · "레더 플랫슈즈 브라운-230"
  /// → 옵션/사이즈 표기를 뺀 상품명.
  static String _baseTitle(String title) {
    var t = title.split(RegExp(r'\s[/|]\s')).first;
    t = t.replaceAll(RegExp(r'[\s\-_/]*\(?\d{2,3}(mm)?\)?\s*$'), '');
    return _normalize(t);
  }

  static double? _price(Map<String, dynamic> r) {
    final extracted = r['extracted_price'];
    if (extracted is num) return extracted.toDouble();
    final text = r['price'];
    if (text is String) {
      final digits = text.replaceAll(RegExp(r'[^0-9.]'), '');
      return double.tryParse(digits);
    }
    return null;
  }

  static String _errorMessage(String body) {
    try {
      return (jsonDecode(body) as Map)['error'] as String;
    } catch (_) {
      return body.length > 200 ? '${body.substring(0, 200)}…' : body;
    }
  }
}

class ShoppingSearchResult {
  const ShoppingSearchResult({
    required this.usedQueries,
    required this.products,
  });

  /// 실제로 검색한 검색어 (무료 한도 차감 횟수와 같다).
  final List<String> usedQueries;
  final List<ShoppingProduct> products;
}
