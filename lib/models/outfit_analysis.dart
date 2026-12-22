import 'dart:typed_data';

/// 업로드한 사진 한 장.
class UploadImage {
  const UploadImage({required this.bytes, required this.mimeType});

  final Uint8List bytes;
  final String mimeType;
}

/// 사진 한 장 속 아이템 분석 결과.
class ItemAnalysis {
  const ItemAnalysis({
    required this.isFashionItem,
    required this.itemName,
    required this.category,
    required this.colors,
    required this.style,
    required this.description,
    required this.pinterestQuery,
  });

  final bool isFashionItem;
  final String itemName;
  final String category;
  final List<String> colors;
  final String style;
  final String description;

  /// 이 아이템 하나만으로 핀터레스트 코디를 찾는 한국어 검색어.
  final String pinterestQuery;

  factory ItemAnalysis.fromJson(Map<String, dynamic> json) => ItemAnalysis(
    isFashionItem: json['isFashionItem'] == true,
    itemName: json['itemName'] as String? ?? '',
    category: json['category'] as String? ?? '',
    colors: _strings(json['colors']),
    style: json['style'] as String? ?? '',
    description: json['description'] as String? ?? '',
    pinterestQuery: json['pinterestQuery'] as String? ?? '',
  );

  static const schema = {
    'type': 'OBJECT',
    'properties': {
      'isFashionItem': {'type': 'BOOLEAN'},
      'itemName': {'type': 'STRING'},
      'category': {'type': 'STRING'},
      'colors': {
        'type': 'ARRAY',
        'items': {'type': 'STRING'},
      },
      'style': {'type': 'STRING'},
      'description': {'type': 'STRING'},
      'pinterestQuery': {'type': 'STRING'},
    },
    'required': [
      'isFashionItem',
      'itemName',
      'category',
      'colors',
      'style',
      'description',
      'pinterestQuery',
    ],
  };
}

/// Gemini가 업로드한 사진(1장 이상)을 분석한 결과.
///
/// [items]는 업로드 순서와 같은 순서로 사진마다 하나씩 들어 있고,
/// 검색어·코디 팁은 패션 아이템 전체를 하나의 코디로 묶어서 만든 것.
class OutfitAnalysis {
  const OutfitAnalysis({
    required this.items,
    required this.outfitSummary,
    required this.stylingTips,
    required this.pinterestQueries,
  });

  final List<ItemAnalysis> items;

  /// 여러 아이템을 함께 입었을 때의 조합 한 줄 평 (1장이면 비어 있을 수 있음).
  final String outfitSummary;
  final List<String> stylingTips;

  /// 핀터레스트 검색용 한국어 검색어 (전체 코디).
  final List<String> pinterestQueries;

  List<ItemAnalysis> get fashionItems =>
      items.where((i) => i.isFashionItem).toList();

  bool get hasFashionItem => items.any((i) => i.isFashionItem);

  /// 패션 아이템이 2개 이상이라 "전체 코디" 결과로 보여줄지 여부.
  bool get isMultiItem => fashionItems.length > 1;

  factory OutfitAnalysis.fromJson(Map<String, dynamic> json) => OutfitAnalysis(
    items: (json['items'] is List ? json['items'] as List : const [])
        .whereType<Map<String, dynamic>>()
        .map(ItemAnalysis.fromJson)
        .toList(),
    outfitSummary: json['outfitSummary'] as String? ?? '',
    stylingTips: _strings(json['stylingTips']),
    pinterestQueries: _strings(json['pinterestQueries']),
  );

  /// JSON 스키마 (Gemini structured output용).
  static const responseSchema = {
    'type': 'OBJECT',
    'properties': {
      'items': {'type': 'ARRAY', 'items': ItemAnalysis.schema},
      'outfitSummary': {'type': 'STRING'},
      'stylingTips': {
        'type': 'ARRAY',
        'items': {'type': 'STRING'},
      },
      'pinterestQueries': {
        'type': 'ARRAY',
        'items': {'type': 'STRING'},
      },
    },
    'required': ['items', 'outfitSummary', 'stylingTips', 'pinterestQueries'],
  };
}

List<String> _strings(Object? v) =>
    v is List ? v.whereType<String>().toList() : const [];
