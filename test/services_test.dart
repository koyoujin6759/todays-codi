import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:toy/models/outfit_analysis.dart';
import 'package:toy/services/gemini_service.dart';
import 'package:toy/services/pinterest_service.dart';

Map<String, dynamic> _item(String name, {bool fashion = true}) => {
  'isFashionItem': fashion,
  'itemName': name,
  'category': '신발',
  'colors': ['화이트'],
  'style': '캐주얼',
  'description': '설명',
  'pinterestQuery': '$name 코디',
};

final _analysisJson = {
  'items': [_item('화이트 청키 스니커즈')],
  'outfitSummary': '',
  'stylingTips': ['와이드 데님과 매치'],
  'pinterestQueries': ['화이트 스니커즈 코디'],
};

List<UploadImage> _imgs(List<List<int>> list) => [
  for (final b in list)
    UploadImage(bytes: Uint8List.fromList(b), mimeType: 'image/jpeg'),
];

String geminiResponse(Map<String, dynamic> analysis) => jsonEncode({
  'candidates': [
    {
      'content': {
        'parts': [
          {'text': jsonEncode(analysis)},
        ],
      },
      'finishReason': 'STOP',
    },
  ],
});

/// 핀터레스트 검색 응답 흉내 (핀 id 목록).
String pinterestResponse(List<String> ids) => jsonEncode({
  'resource_response': {
    'status': 'success',
    'data': {
      'results': [
        for (final id in ids)
          {
            'type': 'pin',
            'id': id,
            'grid_title': '코디 $id',
            'pinner': {'username': 'u$id'},
            'images': {
              '236x': {'url': 'https://i.pinimg.com/236x/$id.jpg'},
              '736x': {
                'url': 'https://i.pinimg.com/736x/$id.jpg',
                'width': 736,
                'height': 1104,
              },
            },
          },
      ],
    },
  },
});

http.Response jsonResponse(String body, int status) =>
    http.Response.bytes(utf8.encode(body), status);

void main() {
  group('GeminiService', () {
    test('이미지와 스키마를 보내고 분석 결과를 파싱한다', () async {
      late http.Request sent;
      final client = MockClient((req) async {
        sent = req;
        return jsonResponse(geminiResponse(_analysisJson), 200);
      });
      final service = GeminiService(client: client, apiKey: 'k', model: 'm');

      final result = await service.analyze(
        _imgs([
          [1, 2, 3],
        ]),
      );

      expect(sent.url.path, '/v1beta/models/m:generateContent');
      expect(sent.headers['x-goog-api-key'], 'k');
      final body = jsonDecode(sent.body);
      final parts = body['contents'][0]['parts'] as List;
      expect(parts[0]['text'], '사진 1:');
      expect(parts[1]['inline_data']['data'], base64Encode([1, 2, 3]));
      expect(body['generationConfig']['responseMimeType'], 'application/json');
      expect(result.items.single.itemName, '화이트 청키 스니커즈');
      expect(result.isMultiItem, isFalse);
      expect(result.pinterestQueries, ['화이트 스니커즈 코디']);
    });

    test('사진 여러 장을 번호를 붙여 한 요청으로 보내고 전체 코디로 받는다', () async {
      late http.Request sent;
      final client = MockClient((req) async {
        sent = req;
        return jsonResponse(
          geminiResponse({
            'items': [
              _item('화이트 셔츠'),
              _item('와이드 데님'),
              _item('풍경', fashion: false),
            ],
            'outfitSummary': '깔끔한 캐주얼 조합',
            'stylingTips': ['팁'],
            'pinterestQueries': ['화이트 셔츠 와이드 데님 코디'],
          }),
          200,
        );
      });
      final service = GeminiService(client: client, apiKey: 'k', model: 'm');

      final result = await service.analyze(
        _imgs([
          [1],
          [2],
          [3],
        ]),
      );

      final parts = jsonDecode(sent.body)['contents'][0]['parts'] as List;
      expect(
        parts.where((p) => p['text'] != null).map((p) => p['text']).take(3),
        ['사진 1:', '사진 2:', '사진 3:'],
      );
      expect(parts.where((p) => p['inline_data'] != null), hasLength(3));
      expect(parts[3]['inline_data']['data'], base64Encode([2]));
      expect(result.items, hasLength(3));
      expect(result.fashionItems.map((i) => i.itemName), ['화이트 셔츠', '와이드 데님']);
      expect(result.isMultiItem, isTrue);
      expect(result.outfitSummary, '깔끔한 캐주얼 조합');
    });

    test('사진이 없으면 요청하지 않는다', () async {
      final service = GeminiService(
        client: MockClient((_) async => fail('호출되면 안 됨')),
        apiKey: 'k',
        model: 'm',
      );
      expect(() => service.analyze(const []), throwsA(isA<GeminiException>()));
    });

    test('쇼핑 분석은 사진 한 장과 쇼핑 스키마로 요청하고 검색어를 받는다', () async {
      late http.Request sent;
      final client = MockClient((req) async {
        sent = req;
        return jsonResponse(
          geminiResponse({
            'isFashionItem': true,
            'itemName': '블랙 첼시부츠',
            'category': '신발',
            'description': '가죽 부츠',
            'shoppingQueries': ['블랙 레더 첼시부츠 남성', ' ', '첼시부츠'],
            'productKeywords': ['부츠', ' boots '],
          }),
          200,
        );
      });
      final service = GeminiService(client: client, apiKey: 'k', model: 'm');

      final result = await service.analyzeForShopping(
        _imgs([
          [7],
        ]).single,
      );

      final body = jsonDecode(sent.body);
      expect(
        (body['generationConfig']['responseSchema']['properties'] as Map).keys,
        contains('shoppingQueries'),
      );
      expect(result.itemName, '블랙 첼시부츠');
      expect(result.shoppingQueries, ['블랙 레더 첼시부츠 남성', '첼시부츠']);
      expect(result.productKeywords, ['부츠', 'boots']);
    });

    test('API 오류 메시지를 전달한다', () async {
      final client = MockClient(
        (_) async => http.Response(
          jsonEncode({
            'error': {'message': 'API key not valid'},
          }),
          400,
        ),
      );
      final service = GeminiService(
        client: client,
        apiKey: 'bad',
        model: 'm',
        fallbackModels: ['x'],
      );

      expect(
        () => service.analyze(
          _imgs([
            [1],
          ]),
        ),
        throwsA(
          isA<GeminiException>().having(
            (e) => e.message,
            'message',
            contains('API key not valid'),
          ),
        ),
      );
    });

    test('키가 없으면 요청하지 않고 실패한다', () async {
      var called = false;
      final client = MockClient((_) async {
        called = true;
        return http.Response('', 200);
      });
      final service = GeminiService(client: client, apiKey: '', model: 'm');

      await expectLater(
        service.analyze(
          _imgs([
            [1],
          ]),
        ),
        throwsA(isA<GeminiException>()),
      );
      expect(called, isFalse);
    });

    test('후보가 없으면 차단 사유를 알려준다', () {
      expect(
        () => GeminiService.parseResponse(
          jsonEncode({
            'promptFeedback': {'blockReason': 'SAFETY'},
          }),
        ),
        throwsA(
          isA<GeminiException>().having(
            (e) => e.message,
            'message',
            contains('SAFETY'),
          ),
        ),
      );
    });
    test('503이면 같은 모델로 재시도한 뒤 예비 모델로 넘어간다', () async {
      final calls = <String>[];
      final client = MockClient((req) async {
        final model = req.url.pathSegments.last.split(':').first;
        calls.add(model);
        if (model == 'main') {
          return jsonResponse(
            jsonEncode({
              'error': {'message': 'high demand'},
            }),
            503,
          );
        }
        return jsonResponse(geminiResponse(_analysisJson), 200);
      });
      final statuses = <String>[];
      final service = GeminiService(
        client: client,
        apiKey: 'k',
        model: 'main',
        fallbackModels: ['backup'],
        retryDelay: Duration.zero,
      );

      final result = await service.analyze(
        _imgs([
          [1],
        ]),
        onStatus: statuses.add,
      );

      expect(calls, ['main', 'main', 'backup']);
      expect(result.items.single.itemName, '화이트 청키 스니커즈');
      expect(statuses.last, contains('backup'));
    });

    test('429면 같은 모델 재시도 없이 바로 예비 모델로', () async {
      final calls = <String>[];
      final client = MockClient((req) async {
        final model = req.url.pathSegments.last.split(':').first;
        calls.add(model);
        return model == 'main'
            ? jsonResponse('{}', 429)
            : jsonResponse(geminiResponse(_analysisJson), 200);
      });
      final service = GeminiService(
        client: client,
        apiKey: 'k',
        model: 'main',
        fallbackModels: ['backup'],
        retryDelay: Duration.zero,
      );

      await service.analyze(
        _imgs([
          [1],
        ]),
      );
      expect(calls, ['main', 'backup']);
    });

    test('모든 모델이 붐비면 안내 메시지와 함께 실패한다', () async {
      final client = MockClient(
        (_) async => jsonResponse(
          jsonEncode({
            'error': {'message': 'high demand'},
          }),
          503,
        ),
      );
      final service = GeminiService(
        client: client,
        apiKey: 'k',
        model: 'a',
        fallbackModels: ['b'],
        retryDelay: Duration.zero,
      );

      expect(
        () => service.analyze(
          _imgs([
            [1],
          ]),
        ),
        throwsA(
          isA<GeminiException>().having(
            (e) => e.message,
            'message',
            allOf(contains('붐벼요'), contains('high demand')),
          ),
        ),
      );
    });
  });

  group('PinterestService', () {
    test('검색 결과에서 광고·동영상을 빼고 사진 정보를 읽는다', () {
      final body = jsonDecode(pinterestResponse(['1'])) as Map<String, dynamic>;
      final results = (body['resource_response']['data']['results'] as List);
      results.addAll([
        {...results.first as Map, 'id': 'ad', 'is_promoted': true},
        {...results.first as Map, 'id': 'v', 'videos': {}},
        {'type': 'story', 'id': 's'},
      ]);
      final photos = PinterestService.parseSearchResponse(jsonEncode(body));
      expect(photos, hasLength(1));
      final p = photos.single;
      expect(p.imageUrl, 'https://i.pinimg.com/736x/1.jpg');
      expect(p.thumbnailUrl, 'https://i.pinimg.com/236x/1.jpg');
      expect(p.pinUrl, 'https://www.pinterest.com/pin/1/');
      expect(p.aspectRatio, closeTo(736 / 1104, 1e-9));
      expect(p.title, '코디 1');
      expect(p.pinner, 'u1');
    });

    test('검색어별 결과를 번갈아 섞고 중복을 빼며 최대 개수까지', () async {
      final queries = <String>[];
      final client = MockClient((req) async {
        final data = jsonDecode(req.url.queryParameters['data']!);
        final q = data['options']['query'] as String;
        queries.add(q);
        expect(req.url.path, '/resource/BaseSearchResource/get/');
        return jsonResponse(
          pinterestResponse(switch (q) {
            'a 코디' => ['1', '2', '3'],
            'b 코디' => ['2', '4'],
            _ => ['5'],
          }),
          200,
        );
      });
      final service = PinterestService(client: client);

      final photos = await service.searchAll(['a', 'b', 'c', 'd'], limit: 4);

      expect(queries, unorderedEquals(['a 코디', 'b 코디', 'c 코디'])); // 최대 3개
      expect(photos.map((p) => p.pinUrl.split('/')[4]), ['1', '2', '5', '4']);
    });

    test('검색어에 "코디"가 없으면 붙인다 (스타일링·룩은 바꾼다)', () {
      expect(PinterestService.outfitQuery(' 브라운 플랫 슈즈 코디 '), '브라운 플랫 슈즈 코디');
      expect(PinterestService.outfitQuery('다크 브라운 단화 스타일링'), '다크 브라운 단화 코디');
      expect(
        PinterestService.outfitQuery('브라운 플랫 슈즈 미니멀 룩'),
        '브라운 플랫 슈즈 미니멀 코디',
      );
      expect(PinterestService.outfitQuery('화이트 셔츠'), '화이트 셔츠 코디');
      expect(PinterestService.outfitQuery('  '), '');
    });

    test('한 검색어가 실패해도 나머지로, 모두 실패하면 오류', () async {
      final partly = PinterestService(
        client: MockClient(
          (req) async => req.url.queryParameters['data']!.contains('"a 코디"')
              ? http.Response('blocked', 403)
              : jsonResponse(pinterestResponse(['9']), 200),
        ),
      );
      expect(
        (await partly.searchAll(['a', 'b'])).single.pinUrl,
        contains('/9/'),
      );

      final blocked = PinterestService(
        client: MockClient((_) async => http.Response('blocked', 403)),
      );
      expect(blocked.searchAll(['a', 'b']), throwsA(isA<PinterestException>()));
      expect(await blocked.searchAll(['  ']), isEmpty);
    });
  });
}
