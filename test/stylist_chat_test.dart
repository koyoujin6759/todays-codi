import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:toy/models/chat.dart';
import 'package:toy/models/outfit_analysis.dart';
import 'package:toy/providers/favorites_provider.dart';
import 'package:toy/screens/stylist_chat_page.dart';
import 'package:toy/services/gemini_service.dart';
import 'package:toy/services/shopping_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 채팅 화면을 빈 기기 저장소(취향 없음)와 함께 띄운다.
Future<Widget> _chatApp(StylistChatPage page) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  return ProviderScope(
    overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    child: MaterialApp(home: Scaffold(body: page)),
  );
}

String _sse(List<String> chunks, {String? finishReason}) => [
  for (var i = 0; i < chunks.length; i++)
    'data: ${jsonEncode({
      'candidates': [
        {
          'content': {
            'role': 'model',
            'parts': [
              {'text': chunks[i]},
            ],
          },
          if (i == chunks.length - 1 && finishReason != null) 'finishReason': finishReason,
        },
      ],
    })}\r\n\r\n',
].join();

GeminiService _gemini(
  Future<http.Response> Function(http.Request req) handler, {
  List<String> fallbackModels = const [],
}) => GeminiService(
  apiKey: 'k',
  model: 'm1',
  fallbackModels: fallbackModels,
  retryDelay: Duration.zero,
  client: MockClient(handler),
);

http.Response _ok(String body) => http.Response.bytes(utf8.encode(body), 200);

/// 스트림에서 텍스트 조각만 이어 붙인다.
Future<String> _text(Stream<ChatEvent> events) async => (await events.toList())
    .whereType<ChatTextChunk>()
    .map((e) => e.text)
    .join();

String _sseCall(String query, {String text = ''}) =>
    'data: ${jsonEncode({
      'candidates': [
        {
          'content': {
            'role': 'model',
            'parts': [
              if (text.isNotEmpty) {'text': text},
              {
                'functionCall': {
                  'name': 'show_outfit_photos',
                  'args': {'query': query},
                },
              },
            ],
          },
          'finishReason': 'STOP',
        },
      ],
    })}\n\n';

/// 구글 이미지 검색 응답 흉내.
MockClient _images(List<String>? log, {int count = 3}) =>
    MockClient((req) async {
      log?.add(req.url.queryParameters['q']!);
      expect(req.url.queryParameters['engine'], 'google_images');
      return _ok(
        jsonEncode({
          'images_results': [
            for (var i = 0; i < count; i++)
              {
                'thumbnail': 'https://thumb/$i',
                'link': 'https://insta/p/$i',
                'title': '코디 $i',
                'source': 'Instagram',
              },
          ],
        }),
      );
    });

void main() {
  group('GeminiService.parseSse', () {
    test('조각 텍스트를 순서대로 꺼내고 생각(thought) 조각은 뺀다', () async {
      final thought =
          'data: ${jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': '고민 중', 'thought': true},
                  ],
                },
              },
            ],
          })}\n\n';
      final events = await GeminiService.parseSse(
        Stream.value(utf8.encode(thought + _sse(['안녕', '하세요']))),
      ).toList();
      expect(events.map((e) => (e as ChatTextChunk).text), ['안녕', '하세요']);
    });

    test('바이트가 글자 중간에서 끊겨 와도 한글이 깨지지 않는다', () async {
      final bytes = utf8.encode(_sse(['니트 추천']));
      final text = await _text(
        GeminiService.parseSse(
          Stream.fromIterable([bytes.sublist(0, 60), bytes.sublist(60)]),
        ),
      );
      expect(text, '니트 추천');
    });

    test('사진 함수 호출은 사진 요청으로, 한 답변에 한 번만', () async {
      final events = await GeminiService.parseSse(
        Stream.value(
          utf8.encode(
            _sseCall('블랙 숏패딩 데님 코디', text: '이런 코디 어때요?') + _sseCall('두 번째 검색'),
          ),
        ),
      ).toList();
      expect(events, hasLength(2));
      expect((events[0] as ChatTextChunk).text, '이런 코디 어때요?');
      expect((events[1] as ChatPhotoRequest).query, '블랙 숏패딩 데님 코디');
    });

    test('텍스트가 하나도 없으면 오류 (안전 차단은 따로 안내)', () async {
      final blocked =
          'data: ${jsonEncode({
            'candidates': [
              {'finishReason': 'SAFETY'},
            ],
          })}\n\n';
      expect(
        GeminiService.parseSse(Stream.value(utf8.encode(blocked))).toList(),
        throwsA(
          isA<GeminiException>().having(
            (e) => e.message,
            'message',
            contains('답변할 수 없어요'),
          ),
        ),
      );
    });
  });

  group('GeminiService.streamChat', () {
    test('스타일리스트 지시문과 대화 기록(사진 포함, 오류 메시지 제외)을 보낸다', () async {
      late Map<String, dynamic> sent;
      late Uri url;
      final gemini = _gemini((req) async {
        url = req.url;
        sent = jsonDecode(req.body) as Map<String, dynamic>;
        return _ok(_sse(['좋아요']));
      });

      final reply = await _text(
        gemini.streamChat([
          ChatMessage(
            role: ChatRole.user,
            text: '이거랑 뭐 입어?',
            image: UploadImage(
              bytes: Uint8List.fromList([1, 2]),
              mimeType: 'image/png',
            ),
          ),
          const ChatMessage(role: ChatRole.model, text: '오류', isError: true),
          const ChatMessage(
            role: ChatRole.model,
            text: '이런 코디는 어떠세요?',
            photoQuery: '트렌치 코디',
            photos: [
              ChatPhoto(thumbnail: 't', pageUrl: 'p', title: '', source: ''),
            ],
          ),
          const ChatMessage(role: ChatRole.user, text: '다시'),
        ]),
      );

      expect(reply, '좋아요');
      expect(url.path, endsWith('/m1:streamGenerateContent'));
      expect(url.queryParameters['alt'], 'sse');
      expect(
        sent['systemInstruction']['parts'][0]['text'],
        contains('패션 스타일리스트'),
      );
      final contents = sent['contents'] as List;
      expect(contents, hasLength(3));
      expect(contents[0]['role'], 'user');
      expect(contents[0]['parts'][0]['inline_data']['mime_type'], 'image/png');
      expect(contents[0]['parts'][1]['text'], '이거랑 뭐 입어?');
      // 지난번에 사진을 보여줬다는 사실을 글로 알려준다.
      expect(contents[1]['role'], 'model');
      expect(contents[1]['parts'][0]['text'], contains('"트렌치 코디" 코디 사진 1장'));
      expect(contents[2]['parts'][0]['text'], '다시');
      final tool = sent['tools'][0]['functionDeclarations'][0];
      expect(tool['name'], 'show_outfit_photos');
    });

    test('붐비면(503) 재시도 후 다음 모델로 넘어간다', () async {
      final models = <String>[];
      final gemini = _gemini((req) async {
        final model = req.url.pathSegments.last.split(':').first;
        models.add(model);
        return model == 'm1'
            ? http.Response('{"error":{"message":"busy"}}', 503)
            : _ok(_sse(['ok']));
      }, fallbackModels: ['m2']);

      final statuses = <String>[];
      final reply = await _text(
        gemini.streamChat([
          const ChatMessage(role: ChatRole.user, text: 'hi'),
        ], onStatus: statuses.add),
      );

      expect(reply, 'ok');
      expect(models, ['m1', 'm1', 'm2']);
      expect(statuses.last, contains('m2'));
    });

    test('키가 잘못되면(400) 바로 오류', () async {
      final gemini = _gemini(
        (_) async =>
            http.Response('{"error":{"message":"API key not valid"}}', 400),
      );
      expect(
        gemini.streamChat([
          const ChatMessage(role: ChatRole.user, text: 'hi'),
        ]).toList(),
        throwsA(isA<GeminiException>()),
      );
    });
  });

  test('cleanMarkdown: 굵게·제목 기호를 지우고 목록은 • 로', () {
    expect(cleanMarkdown('## 추천\n**니트**\n* 슬랙스\n- 로퍼'), '추천\n니트\n• 슬랙스\n• 로퍼');
  });

  test('이미지 검색 결과: 상품 사진, 썸네일·링크 없는 것과 같은 게시물 중복을 빼고 최대 개수까지', () {
    final photos = ShoppingService.parseImagesResponse(
      jsonEncode({
        'images_results': [
          {
            'thumbnail': 'https://t/1',
            'link': 'https://a',
            'source': 'Instagram',
          },
          {
            'thumbnail': 'https://t/2',
            'link': 'https://a',
            'source': 'Instagram',
          },
          {'link': 'https://b'},
          {
            'thumbnail': 'https://t/p',
            'link': 'https://shop',
            'source': 'H&M',
            'is_product': true,
          },
          {'thumbnail': 'https://t/3', 'link': 'https://c', 'source': '무신사'},
          {'thumbnail': 'https://t/4', 'link': 'https://d', 'source': 'x'},
        ],
      }),
      limit: 2,
    );
    expect(photos.map((p) => p.pageUrl), ['https://a', 'https://c']);
    expect(photos.last.source, '무신사');
  });

  group('StylistChatPage', () {
    testWidgets('추천 질문을 누르면 질문과 실시간 답변이 보이고 새 대화로 지울 수 있다', (tester) async {
      final gemini = _gemini(
        (_) async => _ok(_sse(['아이보리 니트에 ', '차콜 슬랙스 어때요?'])),
      );
      await tester.pumpWidget(await _chatApp(StylistChatPage(gemini: gemini)));

      expect(find.text('무엇이든 물어보세요'), findsOneWidget);
      await tester.tap(find.text(StylistChatPage.suggestions.first));
      await tester.pumpAndSettle();

      expect(find.text(StylistChatPage.suggestions.first), findsOneWidget);
      expect(find.text('아이보리 니트에 차콜 슬랙스 어때요?'), findsOneWidget);

      await tester.tap(find.text('새 대화'));
      await tester.pumpAndSettle();
      expect(find.text('무엇이든 물어보세요'), findsOneWidget);
    });

    testWidgets('오류는 빨간 말풍선으로 보여주고 다음 질문은 계속할 수 있다', (tester) async {
      var calls = 0;
      final gemini = _gemini((_) async {
        calls++;
        return calls == 1
            ? http.Response('{"error":{"message":"bad"}}', 400)
            : _ok(_sse(['두 번째 답변']));
      });
      await tester.pumpWidget(await _chatApp(StylistChatPage(gemini: gemini)));

      await tester.enterText(find.byType(TextField), '첫 질문');
      await tester.tap(find.byTooltip('보내기'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Gemini 오류 (400)'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '둘째 질문');
      await tester.tap(find.byTooltip('보내기'));
      await tester.pumpAndSettle();
      expect(find.text('두 번째 답변'), findsOneWidget);
    });

    testWidgets('AI가 사진을 요청하면 코디 사진과 Pinterest 버튼을 보여주고, 같은 검색어는 다시 찾지 않는다', (
      tester,
    ) async {
      // 답변 두 개가 한 화면에 다 보이도록 화면을 길게.
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final searched = <String>[];
      final gemini = _gemini((_) async => _ok(_sseCall('블랙 숏패딩 와이드 데님 코디')));
      await tester.pumpWidget(
        await _chatApp(
          StylistChatPage(
            gemini: gemini,
            shopping: ShoppingService(apiKey: 'k', client: _images(searched)),
          ),
        ),
      );

      for (final q in ['코디 사진 보여줘', '한 번 더']) {
        await tester.enterText(find.byType(TextField), q);
        await tester.tap(find.byTooltip('보내기'));
        await tester.pumpAndSettle();
      }

      // 텍스트 없이 사진만 요청해도 한 문장 소개가 붙는다.
      expect(find.text('이런 코디는 어떠세요?'), findsNWidgets(2));
      expect(find.text('"블랙 숏패딩 와이드 데님 코디" 코디 사진'), findsNWidgets(2));
      expect(find.text('Pinterest에서 더 보기'), findsNWidgets(2));
      expect(find.byType(Image), findsWidgets);
      expect(searched, ['블랙 숏패딩 와이드 데님 코디']);
    });

    testWidgets('사진 검색 키가 없으면 안내 문구를 보여준다', (tester) async {
      final gemini = _gemini((_) async => _ok(_sseCall('트렌치 코디')));
      await tester.pumpWidget(
        await _chatApp(
          StylistChatPage(
            gemini: gemini,
            shopping: ShoppingService(apiKey: ''),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), '사진 보여줘');
      await tester.tap(find.byTooltip('보내기'));
      await tester.pumpAndSettle();
      expect(find.textContaining('SERPAPI_API_KEY'), findsOneWidget);
    });
  });
}
