import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:toy/models/interest_trend.dart';
import 'package:toy/models/trends.dart';
import 'package:toy/providers/app_providers.dart';
import 'package:toy/screens/trend_detail_page.dart';
import 'package:toy/screens/trend_page.dart';
import 'package:toy/services/naver_trend_service.dart';
import 'package:toy/services/pinterest_service.dart';
import 'package:toy/theme/app_theme.dart';

void main() {
  test('앱에 넣은 시즌 트렌드 파일을 읽을 수 있다', () {
    final data = parseTrends(File(trendsAsset).readAsStringSync());
    expect(data.colorsOfTheYear.first.year, 2027);
    expect(data.seasons.map((s) => s.label), containsAll(['26 FW', '27 SS']));
    for (final s in data.seasons) {
      expect(s.sources, isNotEmpty, reason: '${s.label} 출처');
      for (final c in s.colors) {
        expect(c.query, endsWith('코디'));
      }
      for (final i in s.items) {
        expect(i.query, endsWith('코디'));
      }
    }
  });

  test('잘못된 색상 값은 회색, 빈 시즌은 뺀다', () {
    expect(parseHexColor('#6B1F2E'), const Color(0xFF6B1F2E));
    expect(parseHexColor('zz'), const Color(0xFF9E9E9E));
    final data = parseTrends(
      jsonEncode({
        'seasons': [
          {'label': '빈 시즌'},
          {
            'label': 'A',
            'colors': [
              {'name': '레드'},
            ],
          },
        ],
      }),
    );
    expect(data.seasons.map((s) => s.label), ['A']);
    expect(data.seasons.single.colors.single.query, '레드 코디');
  });

  testWidgets('시즌 탭을 바꾸고 컬러를 누르면 코디 사진 화면으로 간다', (tester) async {
    final searched = <String>[];
    final pinterest = PinterestService(
      client: MockClient((req) async {
        final data = jsonDecode(req.url.queryParameters['data']!) as Map;
        searched.add((data['options'] as Map)['query'] as String);
        return http.Response(
          jsonEncode({
            'resource_response': {
              'status': 'success',
              'data': {'results': []},
            },
          }),
          200,
        );
      }),
    );
    final data = parseTrends(File(trendsAsset).readAsStringSync());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          trendsProvider.overrideWith((ref) => data),
          pinterestServiceProvider.overrideWithValue(pinterest),
          // 네이버 키가 없는 상태 (관심 급상승 섹션 없음)
          naverTrendServiceProvider.overrideWithValue(
            NaverTrendService(clientId: '', clientSecret: ''),
          ),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const Scaffold(body: TrendPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Aqua Splash'), findsOneWidget);
    expect(find.text('지금 관심 급상승'), findsNothing);
    expect(find.text('2026 가을·겨울'), findsOneWidget);

    await tester.tap(find.text('27 SS'));
    await tester.pumpAndSettle();
    expect(find.text('2027 봄·여름'), findsOneWidget);

    await tester.ensureVisible(find.text('코발트 블루'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('코발트 블루'));
    await tester.pumpAndSettle();

    expect(find.byType(TrendDetailPage), findsOneWidget);
    expect(searched, ['코발트 블루 코디']);
    expect(find.text('코디 사진을 찾지 못했어요.'), findsOneWidget);
  });

  testWidgets('네이버 키가 있으면 지금 관심 급상승을 보여준다', (tester) async {
    final w = SeasonWindow.forToday(DateTime.now());
    String day(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    List<Map<String, Object>> weeks(double last, double now) => [
      for (
        var d = w.start.subtract(SeasonWindow.yearShift);
        !d.isAfter(w.end);
        d = d.add(const Duration(days: 7))
      )
        {'period': day(d), 'ratio': d.isBefore(w.start) ? last : now},
    ];
    final naver = NaverTrendService(
      clientId: 'id',
      clientSecret: 'secret',
      client: MockClient((req) async {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        final results = req.url.path.endsWith('/categories')
            ? [
                for (final c in body['category'] as List)
                  {'title': c['name'], 'data': weeks(100, 100)},
              ]
            : [
                {
                  'title': (body['keyword'] as List).first['name'],
                  'data': weeks(10, 20),
                },
              ];
        return http.Response.bytes(
          utf8.encode(jsonEncode({'results': results})),
          200,
        );
      }),
    );
    final candidate = [
      const InterestCandidate(keyword: '버건디 니트', category: '50000000'),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          trendsProvider.overrideWith(
            (ref) => parseTrends(File(trendsAsset).readAsStringSync()),
          ),
          naverTrendServiceProvider.overrideWithValue(naver),
          interestCandidatesProvider.overrideWith(
            (ref) => InterestCandidates(
              ss: InterestGroup(colors: candidate, items: const []),
              fw: InterestGroup(colors: candidate, items: const []),
            ),
          ),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const Scaffold(body: TrendPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('지금 관심 급상승'), findsOneWidget);
    expect(find.text('버건디 니트'), findsOneWidget);
    expect(find.text('+100%'), findsOneWidget);
    expect(find.text('이번 시즌에 뚜렷하게 오른 키워드가 아직 없어요.'), findsOneWidget);
  });
}
