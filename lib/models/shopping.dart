import 'outfit_analysis.dart';

/// 가격 비교용으로 Gemini가 사진 한 장을 분석한 결과.
class ShoppingAnalysis {
  const ShoppingAnalysis({
    required this.isFashionItem,
    required this.itemName,
    required this.category,
    required this.description,
    required this.shoppingQueries,
    this.productKeywords = const [],
  });

  final bool isFashionItem;
  final String itemName;
  final String category;
  final String description;

  /// 쇼핑 검색어 (가장 구체적인 것부터).
  final List<String> shoppingQueries;

  /// 상품 종류를 나타내는 핵심 단어 (예: 부츠, boots).
  /// 검색 결과 중 상품명에 이 단어가 하나도 없는 것은 다른 종류로 보고 뺀다.
  final List<String> productKeywords;

  factory ShoppingAnalysis.fromJson(Map<String, dynamic> json) =>
      ShoppingAnalysis(
        isFashionItem: json['isFashionItem'] == true,
        itemName: json['itemName'] as String? ?? '',
        category: json['category'] as String? ?? '',
        description: json['description'] as String? ?? '',
        shoppingQueries:
            (json['shoppingQueries'] is List
                    ? json['shoppingQueries'] as List
                    : const [])
                .whereType<String>()
                .where((q) => q.trim().isNotEmpty)
                .toList(),
        productKeywords: _strings(json['productKeywords']),
      );

  static const responseSchema = <String, Object>{
    'type': 'OBJECT',
    'properties': {
      'isFashionItem': {'type': 'BOOLEAN'},
      'itemName': {'type': 'STRING'},
      'category': {'type': 'STRING'},
      'description': {'type': 'STRING'},
      'shoppingQueries': {
        'type': 'ARRAY',
        'items': {'type': 'STRING'},
      },
      'productKeywords': {
        'type': 'ARRAY',
        'items': {'type': 'STRING'},
      },
    },
    'required': [
      'isFashionItem',
      'itemName',
      'category',
      'description',
      'shoppingQueries',
      'productKeywords',
    ],
  };
}

/// 쇼핑 검색 결과 상품 하나.
class ShoppingProduct {
  const ShoppingProduct({
    required this.title,
    required this.price,
    required this.priceText,
    required this.store,
    required this.link,
    required this.thumbnail,
    required this.relevanceRank,
    this.rating,
    this.reviews,
    this.similarity,
  });

  final String title;

  /// 원 단위 가격 (정렬용).
  final double price;

  /// 쇼핑몰이 표시한 가격 문자열 (예: "₩39,000").
  final String priceText;

  /// 판매처 (쇼핑몰 이름).
  final String store;
  final String link;
  final String thumbnail;

  /// 검색 결과에서의 관련도 순위 (1부터).
  final int relevanceRank;
  final double? rating;
  final int? reviews;

  /// AI가 매긴 기준 사진과의 유사도 (0~100). 비교 전이거나 실패했으면 null.
  final int? similarity;

  ShoppingProduct copyWith({int? relevanceRank, int? similarity}) =>
      ShoppingProduct(
        title: title,
        price: price,
        priceText: priceText,
        store: store,
        link: link,
        thumbnail: thumbnail,
        relevanceRank: relevanceRank ?? this.relevanceRank,
        rating: rating,
        reviews: reviews,
        similarity: similarity ?? this.similarity,
      );
}

List<String> _strings(Object? v) => v is List
    ? v
          .whereType<String>()
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList()
    : const [];

/// 유사도 비교 후보 (상품 사진 + 상품명).
class SimilarityCandidate {
  const SimilarityCandidate({required this.image, required this.title});

  final UploadImage image;
  final String title;
}

/// 후보 하나에 대한 AI 유사도 판단.
class SimilarityScore {
  const SimilarityScore({
    required this.candidate,
    required this.sameType,
    required this.similarity,
  });

  /// 후보 번호 (1부터).
  final int candidate;
  final bool sameType;

  /// 0~100.
  final int similarity;

  factory SimilarityScore.fromJson(Map<String, dynamic> json) =>
      SimilarityScore(
        candidate: (json['candidate'] as num?)?.toInt() ?? 0,
        sameType: json['sameType'] == true,
        similarity: ((json['similarity'] as num?)?.toInt() ?? 0).clamp(0, 100),
      );

  static const responseSchema = <String, Object>{
    'type': 'OBJECT',
    'properties': {
      'scores': {
        'type': 'ARRAY',
        'items': {
          'type': 'OBJECT',
          'properties': {
            'candidate': {'type': 'INTEGER'},
            'sameType': {'type': 'BOOLEAN'},
            'similarity': {'type': 'INTEGER'},
          },
          'required': ['candidate', 'sameType', 'similarity'],
        },
      },
    },
    'required': ['scores'],
  };
}
