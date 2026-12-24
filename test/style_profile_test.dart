import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:toy/models/chat.dart';
import 'package:toy/models/shopping.dart';
import 'package:toy/models/style_profile.dart';
import 'package:toy/providers/favorites_provider.dart';
import 'package:toy/providers/style_profile_provider.dart';
import 'package:toy/screens/style_profile_page.dart';
import 'package:toy/services/gemini_service.dart';
import 'package:toy/services/shopping_service.dart';
import 'package:toy/theme/app_theme.dart';
import 'package:toy/widgets/style_profile_banner.dart';

Future<SharedPreferences> _prefs([Map<String, Object> saved = const {}]) {
  SharedPreferences.setMockInitialValues(saved);
  return SharedPreferences.getInstance();
}

ShoppingProduct _product(double price) => ShoppingProduct(
  title: '$price',
  price: price,
  priceText: '',
  store: '',
  link: 'l',
  thumbnail: '',
  relevanceRank: 1,
);

void main() {
  group('StyleProfile', () {
    test('비어 있으면 AI에게 아무것도 붙이지 않는다', () {
      const profile = StyleProfile();
      expect(profile.isEmpty, isTrue);
      expect(profile.promptNote, '');
      expect(profile.summary, '');
      expect(GeminiService.withProfile('P', profile.promptNote, 'HOW'), 'P');
    });

    test('요약과 AI용 설명을 만든다', () {
      const profile = StyleProfile(
        gender: Gender.female,
        styles: ['미니멀', '클래식'],
        fit: '오버핏',
        maxBudget: 50000,
      );
      expect(profile.summary, '여성 · 미니멀, 클래식 · 오버핏 · 5만 원 이하');
      expect(profile.promptNote, contains('- 성별: 여성'));
      expect(profile.promptNote, contains('- 선호 스타일: 미니멀, 클래식'));
      expect(profile.promptNote, contains('5만 원 이하'));
      expect(
        GeminiService.withProfile('P', profile.promptNote, 'HOW'),
        allOf(startsWith('P\n사용자 취향'), endsWith('HOW\n')),
      );
    });

    test('스타일은 고른 순서대로 켜고 끈다', () {
      final profile = const StyleProfile()
          .toggleStyle('스트릿')
          .toggleStyle('미니멀')
          .toggleStyle('스트릿');
      expect(profile.styles, ['미니멀']);
    });

    test('저장된 값에 모르는 항목이 있으면 버린다', () {
      final profile = StyleProfile.fromJson({
        'gender': 'robot',
        'styles': ['미니멀', '없는스타일', 3],
        'fit': '와이드핏',
        'maxBudget': -1,
      });
      expect(profile.gender, Gender.unspecified);
      expect(profile.styles, ['미니멀']);
      expect(profile.fit, isNull);
      expect(profile.maxBudget, isNull);
    });

    test('예산 표기', () {
      expect(formatBudget(30000), '3만 원');
      expect(formatBudget(15000), '1.5만 원');
      expect(formatBudget(9000), '9,000원');
      expect(formatBudget(200000), '20만 원');
    });
  });

  test('바꾼 취향은 앱을 다시 켜도 남는다', () async {
    final prefs = await _prefs();
    final first = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(first.dispose);
    first.read(styleProfileProvider.notifier)
      ..setGender(Gender.male)
      ..toggleStyle('스트릿')
      ..setFit('오버핏')
      ..setFit('오버핏') // 같은 핏을 다시 누르면 해제
      ..setMaxBudget(100000);

    final again = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(again.dispose);
    final restored = again.read(styleProfileProvider);
    expect(restored.gender, Gender.male);
    expect(restored.styles, ['스트릿']);
    expect(restored.fit, isNull);
    expect(restored.maxBudget, 100000);

    final broken = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(
          await _prefs({StyleProfileNotifier.storageKey: 'not json'}),
        ),
      ],
    );
    addTearDown(broken.dispose);
    expect(broken.read(styleProfileProvider).isEmpty, isTrue);
  });

  test('가격비교: 예산을 주면 그 가격 이하만 순위에 넣는다', () {
    final products = [_product(80000), _product(30000), _product(50000)];
    expect(
      ShoppingService.rank(products, maxPrice: 50000).map((p) => p.price),
      [30000, 50000],
    );
    expect(ShoppingService.rank(products).length, 3);
  });

  test('스타일리스트 요청에 내 취향이 함께 간다', () async {
    String? instruction;
    final gemini = GeminiService(
      apiKey: 'k',
      model: 'm1',
      fallbackModels: const [],
      client: MockClient.streaming((req, body) async {
        final json =
            jsonDecode(await utf8.decodeStream(body)) as Map<String, dynamic>;
        instruction = json['systemInstruction']['parts'][0]['text'] as String;
        return http.StreamedResponse(
          Stream.value(
            utf8.encode(
              'data: ${jsonEncode({
                'candidates': [
                  {
                    'content': {
                      'parts': [
                        {'text': '네'},
                      ],
                    },
                  },
                ],
              })}\n\n',
            ),
          ),
          200,
        );
      }),
    );
    const profile = StyleProfile(gender: Gender.female, styles: ['러블리']);
    await gemini.streamChat(const [
      ChatMessage(role: ChatRole.user, text: '코디 추천해줘'),
    ], profileNote: profile.promptNote).drain<void>();
    expect(instruction, contains('- 성별: 여성'));
    expect(instruction, contains('- 선호 스타일: 러블리'));
  });

  testWidgets('취향을 고르면 다른 화면의 배너에 바로 반영된다', (tester) async {
    final prefs = await _prefs();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: const MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: EdgeInsets.all(16),
              child: StyleProfileBanner(),
            ),
          ),
        ),
      ),
    );
    expect(find.text('내 취향을 설정하면 더 잘 맞게 추천해 드려요'), findsOneWidget);

    await tester.tap(find.byType(StyleProfileBanner));
    await tester.pumpAndSettle();
    expect(find.byType(StyleProfilePage), findsOneWidget);

    await tester.tap(find.text('여성'));
    await tester.tap(find.text('미니멀'));
    await tester.tap(find.text('오버핏'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('5만 원 이하'));
    await tester.tap(find.text('5만 원 이하'));
    await tester.pumpAndSettle();

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('내 취향 반영 중 · 여성 · 미니멀 · 오버핏 · 5만 원 이하'), findsOneWidget);
  });

  testWidgets('선택한 스타일 칩은 검정 바탕에 흰 글자로 보인다', (tester) async {
    final prefs = await _prefs();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const StyleProfilePage(),
        ),
      ),
    );
    Color? labelColor(String label) => tester
        .widget<RichText>(
          find
              .descendant(
                of: find.widgetWithText(FilterChip, label),
                matching: find.byType(RichText),
              )
              .first,
        )
        .text
        .style
        ?.color;

    expect(labelColor('미니멀'), AppColors.ink);
    await tester.tap(find.text('미니멀'));
    await tester.pumpAndSettle();
    expect(labelColor('미니멀'), Colors.white);
  });
}
