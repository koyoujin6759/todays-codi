import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:toy/models/outfit_analysis.dart';
import 'package:toy/models/shopping.dart';
import 'package:toy/services/gemini_service.dart';
import 'package:toy/services/image_host_service.dart';
import 'package:toy/services/price_compare_service.dart';
import 'package:toy/services/shopping_service.dart';

class FakeHost implements ImageHost {
  FakeHost({this.fail = false});
  final bool fail;
  int uploads = 0;
  int deletes = 0;

  @override
  Future<HostedImage> upload(UploadImage image) async {
    if (fail) throw Exception('upload failed');
    uploads++;
    return HostedImage(
      url: 'https://host/img.jpg',
      delete: () async => deletes++,
    );
  }
}

const _analysis = ShoppingAnalysis(
  isFashionItem: true,
  itemName: '브라운 플랫슈즈',
  category: '신발',
  description: '',
  shoppingQueries: ['q1', 'q2'],
  productKeywords: ['플랫'],
);

final _ref = UploadImage(bytes: Uint8List(1), mimeType: 'image/jpeg');

Map<String, dynamic> _lensItem(String title, int price) => {
  'title': title,
  'link': 'https://shop/$title',
  'source': 's',
  'thumbnail': 'https://thumb/$title',
  'price': {'value': '₩$price', 'extracted_value': price},
};

Map<String, dynamic> _shopItem(String title, int price) => {
  'title': title,
  'product_link': 'https://g/$title',
  'source': 's',
  'extracted_price': price,
  'price': '₩$price',
  'thumbnail': 'https://thumb/$title',
};

/// SerpApi 응답을 엔진·검색어별로 흉내 낸다.
MockClient _serp({
  List<Map<String, dynamic>> lens = const [],
  Map<String, List<Map<String, dynamic>>> shopping = const {},
  List<String>? log,
}) {
  return MockClient((req) async {
    final p = req.url.queryParameters;
    log?.add(p['engine'] == 'google_lens' ? 'lens' : 'shop:${p['q']}');
    final body = p['engine'] == 'google_lens'
        ? {'visual_matches': lens}
        : {'shopping_results': shopping[p['q']] ?? []};
    return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
  });
}

/// Gemini가 후보마다 [similarity]의 점수를 주는 척한다 (상품명 → 점수).
GeminiService _gemini(Map<String, int> similarity, {bool fail = false}) {
  return GeminiService(
    apiKey: 'k',
    model: 'm',
    fallbackModels: const [],
    retryDelay: Duration.zero,
    client: MockClient((req) async {
      if (fail) return http.Response('{}', 400);
      final parts = jsonDecode(req.body)['contents'][0]['parts'] as List;
      final titles = [
        for (final p in parts)
          if (p['text'] is String && (p['text'] as String).startsWith('후보 '))
            (p['text'] as String).split(': ').last,
      ];
      final scores = [
        for (var i = 0; i < titles.length; i++)
          {
            'candidate': i + 1,
            'sameType': (similarity[titles[i]] ?? 0) > 0,
            'similarity': similarity[titles[i]] ?? 0,
          },
      ];
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {
                      'text': jsonEncode({'scores': scores}),
                    },
                  ],
                },
              },
            ],
          }),
        ),
        200,
      );
    }),
  );
}

final _images = MockClient(
  (_) async => http.Response.bytes(
    [1, 2, 3],
    200,
    headers: {'content-type': 'image/webp'},
  ),
);

void main() {
  test('렌즈 결과가 충분하면 텍스트 검색 없이, 비슷한 것만 남기고 사진은 지운다', () async {
    final log = <String>[];
    final host = FakeHost();
    final service = PriceCompareService(
      gemini: _gemini({for (var i = 0; i < 8; i++) '플랫$i': i < 5 ? 80 : 30}),
      shopping: ShoppingService(
        apiKey: 'k',
        client: _serp(
          lens: [for (var i = 0; i < 8; i++) _lensItem('플랫$i', 10000 + i)],
          log: log,
        ),
      ),
      imageHost: host,
      imageClient: _images,
    );

    final result = await service.findSimilar(_ref, _analysis);

    expect(log, ['lens']);
    expect(host.uploads, 1);
    expect(host.deletes, 1);
    expect(result.lensUsed, isTrue);
    expect(result.searchCount, 1);
    expect(result.visuallyChecked, isTrue);
    expect(result.products.map((p) => p.title), [
      '플랫0',
      '플랫1',
      '플랫2',
      '플랫3',
      '플랫4',
    ]);
    expect(result.products.first.similarity, 80);
  });

  test('렌즈 결과가 부족하면 텍스트 검색으로 보충한다', () async {
    final log = <String>[];
    final service = PriceCompareService(
      gemini: _gemini({'렌즈플랫': 90, '플랫A': 70}),
      shopping: ShoppingService(
        apiKey: 'k',
        client: _serp(
          lens: [_lensItem('렌즈플랫', 50000)],
          shopping: {
            'q1': [_shopItem('플랫A', 30000), _shopItem('티셔츠', 10000)],
          },
          log: log,
        ),
      ),
      imageHost: FakeHost(),
      imageClient: _images,
    );

    final result = await service.findSimilar(_ref, _analysis);

    expect(log.first, 'lens');
    expect(log, contains('shop:q1'));
    expect(result.products.map((p) => p.title), ['렌즈플랫', '플랫A']);
  });

  test('업로드가 실패해도 텍스트 검색으로 계속하고 이유를 남긴다', () async {
    final log = <String>[];
    final service = PriceCompareService(
      gemini: _gemini({'플랫A': 70}),
      shopping: ShoppingService(
        apiKey: 'k',
        client: _serp(
          shopping: {
            'q1': [_shopItem('플랫A', 30000)],
          },
          log: log,
        ),
      ),
      imageHost: FakeHost(fail: true),
      imageClient: _images,
    );

    final result = await service.findSimilar(_ref, _analysis);

    expect(log, isNot(contains('lens')));
    expect(result.lensUsed, isFalse);
    expect(result.lensError, contains('upload failed'));
    expect(result.products.single.title, '플랫A');
  });

  test('검색어를 직접 고르면 이미지 검색 없이 그 검색어로만', () async {
    final log = <String>[];
    final host = FakeHost();
    final service = PriceCompareService(
      gemini: _gemini({'플랫B': 75}),
      shopping: ShoppingService(
        apiKey: 'k',
        client: _serp(
          shopping: {
            'q2': [_shopItem('플랫B', 1)],
          },
          log: log,
        ),
      ),
      imageHost: host,
      imageClient: _images,
    );

    await service.findSimilar(_ref, _analysis, queries: ['q2']);

    expect(host.uploads, 0);
    expect(log, ['shop:q2']);
  });

  test('AI 비교가 실패하면 상품명으로 거른 결과를 돌려준다', () async {
    final service = PriceCompareService(
      gemini: _gemini({}, fail: true),
      shopping: ShoppingService(
        apiKey: 'k',
        client: _serp(
          shopping: {
            'q1': [_shopItem('플랫A', 1), _shopItem('티셔츠', 1)],
          },
        ),
      ),
      imageClient: _images,
    );

    final result = await service.findSimilar(_ref, _analysis);

    expect(result.visuallyChecked, isFalse);
    expect(result.products.map((p) => p.title), ['플랫A']);
  });
}
