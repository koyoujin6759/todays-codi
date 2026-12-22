import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:toy/models/interest_trend.dart';
import 'package:toy/services/naver_trend_service.dart';

/// 작년 시즌 주별 값과 올해 시즌 주별 값을 이어 붙인 시리즈.
WeeklySeries weekly(SeasonWindow w, double last, double now, {int skip = 0}) {
  final out = <DateTime, double>{};
  var i = 0;
  for (
    var d = w.start.subtract(SeasonWindow.yearShift);
    !d.isAfter(w.end);
    d = d.add(const Duration(days: 7))
  ) {
    if (i++ < skip) continue;
    out[d] = d.isBefore(w.start) ? last : now;
  }
  return out;
}

void main() {
  group('SeasonWindow', () {
    test('12월은 그해 FW, 9월 1일부터 어제까지', () {
      final w = SeasonWindow.forToday(DateTime(2026, 12, 7));
      expect(w.label, '26 FW');
      expect(w.start, DateTime(2026, 9, 1));
      expect(w.end, DateTime(2026, 12, 6));
      expect(w.rangeText, '9월 1일 ~ 12월 6일');
    });

    test('2월은 전년도 FW, 5월은 SS', () {
      expect(SeasonWindow.forToday(DateTime(2027, 2, 10)).label, '26 FW');
      final ss = SeasonWindow.forToday(DateTime(2027, 5, 20));
      expect(ss.label, '27 SS');
      expect(ss.start, DateTime(2027, 3, 1));
    });

    test('시즌 초반에는 최근 4주로 비교한다', () {
      final w = SeasonWindow.forToday(DateTime(2027, 3, 5));
      expect(w.label, '27 SS');
      expect(w.end, DateTime(2027, 3, 4));
      expect(w.end.difference(w.start).inDays, 27);
    });
  });

  group('evaluateKeyword', () {
    final w = SeasonWindow.forToday(DateTime(2026, 12, 7));

    test('카테고리가 30% 줄어도 키워드가 그대로면 관심 비중은 오른 것', () {
      final cat = weekly(w, 100, 70);
      final k = evaluateKeyword('트렌치코트', weekly(w, 10, 10), cat, w)!;
      expect(k.growth, closeTo(1 / 0.7 - 1, 0.001));
      expect(k.upBlocks, k.blocks);
      expect(k.thisSeason, isNotEmpty);
      expect(k.query, '트렌치코트 코디');
      expect(k.growthText, '+43%');
    });

    test('카테고리만큼 줄면 급상승이 아니다', () {
      final cat = weekly(w, 100, 70);
      expect(evaluateKeyword('a', weekly(w, 10, 7), cat, w), isNull);
    });

    test('데이터가 드문(검색량 적은) 키워드는 뺀다', () {
      final cat = weekly(w, 100, 100);
      final sparse = weekly(w, 10, 30)..removeWhere((d, _) => d.day.isEven);
      expect(evaluateKeyword('a', sparse, cat, w), isNull);
    });

    test('마지막 한 달만 튄 키워드는 꾸준한 상승이 아니다', () {
      final cat = weekly(w, 100, 100);
      final spike = weekly(w, 10, 10);
      final lastWeeks = spike.keys.toList()..sort();
      for (final d in lastWeeks.reversed.take(3)) {
        spike[d] = 200;
      }
      final g = relativeGrowth(spike, cat, w.start, w.end)!;
      expect(g, greaterThan(0.1));
      expect(evaluateKeyword('a', spike, cat, w), isNull);
    });
  });

  group('NaverTrendService', () {
    const candidates = InterestCandidates(
      ss: InterestGroup(colors: [], items: []),
      fw: InterestGroup(
        colors: [
          InterestCandidate(keyword: '버건디 니트', category: '50000000'),
          InterestCandidate(keyword: '그레이 코트', category: '50000000'),
        ],
        items: [
          InterestCandidate(keyword: '로퍼', category: '50000001'),
          InterestCandidate(keyword: '발레리나플랫', category: '50000001'),
        ],
      ),
    );
    final w = SeasonWindow.forToday(DateTime(2026, 12, 7));

    Map<String, Object> result(String title, WeeklySeries s) => {
      'title': title,
      'data': [
        for (final e in s.entries)
          {
            'period':
                '${e.key.year}-${e.key.month.toString().padLeft(2, '0')}-${e.key.day.toString().padLeft(2, '0')}',
            'ratio': e.value,
          },
      ],
    };

    test('카테고리 대비 많이 오른 순으로, 키는 헤더로 보낸다', () async {
      final requests = <Map<String, dynamic>>[];
      final growth = {'버건디 니트': 2.0, '그레이 코트': 0.5, '로퍼': 1.3, '발레리나플랫': 1.8};
      final client = MockClient((req) async {
        expect(req.headers['X-NCP-APIGW-API-KEY-ID'], 'id');
        expect(req.headers['X-NCP-APIGW-API-KEY'], 'secret');
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        requests.add(body);
        expect(body['timeUnit'], 'week');
        expect(body['endDate'], '2026-12-06');
        final Object results;
        if (req.url.path.endsWith('/categories')) {
          results = [
            for (final c in body['category'] as List)
              result(c['name'] as String, weekly(w, 100, 100)),
          ];
        } else {
          final kw = (body['keyword'] as List).first['name'] as String;
          results = [result(kw, weekly(w, 10, 10 * growth[kw]!))];
        }
        return http.Response.bytes(
          utf8.encode(jsonEncode({'results': results})),
          200,
        );
      });
      final svc = NaverTrendService(
        client: client,
        clientId: 'id',
        clientSecret: 'secret',
      );
      final report = await svc.fetchRising(
        candidates,
        today: DateTime(2026, 12, 7),
      );
      expect(report.window.label, '26 FW');
      expect(report.colors.map((k) => k.keyword), ['버건디 니트']);
      expect(report.items.map((k) => k.keyword), ['발레리나플랫', '로퍼']);
      expect(requests.length, 1 + 4);
    });

    test('키가 틀리면 바로 알려준다', () async {
      final svc = NaverTrendService(
        client: MockClient((_) async => http.Response('', 401)),
        clientId: 'id',
        clientSecret: 'bad',
      );
      expect(
        () => svc.fetchRising(candidates, today: DateTime(2026, 12, 7)),
        throwsA(
          isA<NaverTrendException>().having(
            (e) => e.message,
            'message',
            contains('키를 확인'),
          ),
        ),
      );
    });

    test('키가 없으면 설정 안 된 상태', () {
      expect(
        NaverTrendService(clientId: '', clientSecret: '').isConfigured,
        isFalse,
      );
    });
  });
}
