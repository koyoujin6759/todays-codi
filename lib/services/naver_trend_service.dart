import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/env.dart';
import '../models/interest_trend.dart';

class NaverTrendException implements Exception {
  NaverTrendException(this.message, {this.fatal = false});

  final String message;

  /// 키 오류·한도 초과처럼 나머지 조회도 멈춰야 하는 오류.
  final bool fatal;

  @override
  String toString() => message;
}

/// 주 단위 데이터: 주 시작일 → 관심도(상대값).
typedef WeeklySeries = Map<DateTime, double>;

/// 네이버 쇼핑인사이트(NAVER API HUB)로 '관심 급상승' 키워드를 고른다.
///
/// 네이버 쇼핑 패션 전체 클릭이 작년보다 줄어서, 키워드 증가율을 그대로 쓰지 않고
/// 같은 카테고리 전체의 증가율로 나눈 '상대 증가율'(관심 비중 변화)로 비교한다.
class NaverTrendService {
  NaverTrendService({
    http.Client? client,
    String? clientId,
    String? clientSecret,
  }) : _client = client ?? http.Client(),
       _clientId = clientId ?? Env.naverClientId,
       _clientSecret = clientSecret ?? Env.naverClientSecret;

  static const _base = 'https://naverapihub.apigw.ntruss.com/shopping/v1';

  /// 화면에 보여줄 최소 상대 증가율 (+10%).
  static const minGrowth = 0.10;

  /// 주별 데이터가 이 비율 이상 있어야 (검색량이 너무 적은 키워드 제외).
  static const minCoverage = 0.85;

  /// 종류별 최대 개수.
  static const maxResults = 5;

  final http.Client _client;
  final String _clientId;
  final String _clientSecret;

  bool get isConfigured => _clientId.isNotEmpty && _clientSecret.isNotEmpty;

  Future<InterestReport> fetchRising(
    InterestCandidates candidates, {
    DateTime? today,
  }) async {
    if (!isConfigured) {
      throw NaverTrendException(
        '네이버 API 키가 없어요 (env.json의 NAVER_CLIENT_ID).',
        fatal: true,
      );
    }
    final window = SeasonWindow.forToday(today ?? DateTime.now());
    final group = candidates.forSeason(window.kind);
    final all = [...group.colors, ...group.items];
    final categories = await _categories(
      window,
      all.map((c) => c.category).toSet().toList(),
    );

    final series = <String, WeeklySeries>{};
    // 키워드마다 따로 조회해야 자기 자신 기준(최대 100)이라 작은 값도 정밀하다.
    // 동시에 5개씩 (초당 50회 한도보다 충분히 적게).
    for (var i = 0; i < all.length; i += 5) {
      final batch = all.skip(i).take(5).toList();
      final results = await Future.wait(
        batch.map(
          (c) => _keyword(window, c).catchError((Object e) {
            if (e is NaverTrendException && e.fatal) throw e;
            return <DateTime, double>{};
          }),
        ),
      );
      for (var j = 0; j < batch.length; j++) {
        series['${batch[j].category}|${batch[j].keyword}'] = results[j];
      }
    }

    List<RisingKeyword> rank(List<InterestCandidate> list) {
      final rising = <RisingKeyword>[];
      final seen = <String>{};
      for (final c in list) {
        if (!seen.add(c.keyword)) continue;
        final cat = categories[c.category];
        final kw = series['${c.category}|${c.keyword}'];
        if (cat == null || kw == null) continue;
        final r = evaluateKeyword(c.keyword, kw, cat, window);
        if (r != null) rising.add(r);
      }
      rising.sort((a, b) => b.growth.compareTo(a.growth));
      return rising.take(maxResults).toList();
    }

    return InterestReport(
      window: window,
      colors: rank(group.colors),
      items: rank(group.items),
    );
  }

  Map<String, Object> _body(SeasonWindow w) => {
    'startDate': _date(w.start.subtract(SeasonWindow.yearShift)),
    'endDate': _date(w.end),
    'timeUnit': 'week',
  };

  Future<Map<String, WeeklySeries>> _categories(
    SeasonWindow w,
    List<String> codes,
  ) async {
    final json = await _post('/categories', {
      ..._body(w),
      'category': [
        for (final c in codes)
          {
            'name': c,
            'param': [c],
          },
      ],
    });
    final out = <String, WeeklySeries>{};
    for (final r in _results(json)) {
      out[r.$1] = r.$2;
    }
    return out;
  }

  Future<WeeklySeries> _keyword(SeasonWindow w, InterestCandidate c) async {
    final json = await _post('/category/keywords', {
      ..._body(w),
      'category': c.category,
      'keyword': [
        {
          'name': c.keyword,
          'param': [c.keyword],
        },
      ],
    });
    final results = _results(json);
    return results.isEmpty ? {} : results.first.$2;
  }

  Future<Object?> _post(String path, Map<String, Object> body) async {
    final http.Response res;
    try {
      res = await _client
          .post(
            Uri.parse('$_base$path'),
            headers: {
              'Content-Type': 'application/json',
              'X-NCP-APIGW-API-KEY-ID': _clientId,
              'X-NCP-APIGW-API-KEY': _clientSecret,
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw NaverTrendException('네이버 응답이 너무 오래 걸려요.', fatal: true);
    } catch (e) {
      throw NaverTrendException('네이버 데이터를 가져오지 못했어요: $e', fatal: true);
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw NaverTrendException(
        '네이버 API 키를 확인해 주세요 (${res.statusCode}).',
        fatal: true,
      );
    }
    if (res.statusCode == 429) {
      throw NaverTrendException('네이버 API 사용 한도를 넘었어요.', fatal: true);
    }
    if (res.statusCode != 200) {
      throw NaverTrendException('네이버 데이터 조회 실패 (${res.statusCode}).');
    }
    try {
      return jsonDecode(utf8.decode(res.bodyBytes));
    } on FormatException {
      throw NaverTrendException('네이버 응답을 읽지 못했어요.');
    }
  }

  /// 응답의 results → (제목, 주별 데이터) 목록.
  static List<(String, WeeklySeries)> _results(Object? json) {
    final results = json is Map ? json['results'] : null;
    if (results is! List) return const [];
    return [
      for (final r in results.whereType<Map>())
        ('${r['title'] ?? ''}', _weekly(r['data'])),
    ];
  }

  static WeeklySeries _weekly(Object? data) {
    final out = <DateTime, double>{};
    for (final d in (data is List ? data : const []).whereType<Map>()) {
      final p = DateTime.tryParse('${d['period']}');
      if (p != null) out[p] = (d['ratio'] as num?)?.toDouble() ?? 0;
    }
    return out;
  }

  static String _date(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

/// 한 키워드가 '관심 급상승'인지 판단한다. 아니면 null.
///
/// - 상대 증가율 = (키워드 올해/작년) ÷ (카테고리 올해/작년) − 1
/// - 주별 데이터가 [NaverTrendService.minCoverage] 이상 있고,
/// - 상대 증가율이 [NaverTrendService.minGrowth] 이상이며,
/// - 4주 단위 구간의 3/4 이상에서 작년보다 높아야 한다 (꾸준한 상승).
RisingKeyword? evaluateKeyword(
  String keyword,
  WeeklySeries kw,
  WeeklySeries cat,
  SeasonWindow w,
) {
  if (cat.isEmpty || kw.length < cat.length * NaverTrendService.minCoverage) {
    return null;
  }
  final end = w.end.add(const Duration(days: 1));
  final growth = relativeGrowth(kw, cat, w.start, end);
  if (growth == null || growth < NaverTrendService.minGrowth) return null;

  var blocks = 0;
  var up = 0;
  for (var a = w.start; a.isBefore(end); a = a.add(const Duration(days: 28))) {
    var b = a.add(const Duration(days: 28));
    if (b.isAfter(end)) b = end;
    if (b.difference(a).inDays < 7) break;
    blocks++;
    if ((relativeGrowth(kw, cat, a, b) ?? 0) > 0) up++;
  }
  if (blocks == 0 || up < (blocks * 0.75).ceil()) return null;

  List<double> share(DateTime from, DateTime to) => [
    for (final p in cat.keys.where((p) => !p.isBefore(from) && p.isBefore(to)))
      (cat[p] ?? 0) > 0 ? (kw[p] ?? 0) / cat[p]! : 0,
  ];
  return RisingKeyword(
    keyword: keyword,
    growth: growth,
    upBlocks: up,
    blocks: blocks,
    thisSeason: share(w.start, end),
    lastSeason: share(
      w.start.subtract(SeasonWindow.yearShift),
      end.subtract(SeasonWindow.yearShift),
    ),
  );
}

/// [from, to) 기간의 카테고리 대비 상대 증가율. 작년 값이 없으면 null.
double? relativeGrowth(
  WeeklySeries kw,
  WeeklySeries cat,
  DateTime from,
  DateTime to,
) {
  double sum(WeeklySeries s, DateTime a, DateTime b) => s.entries
      .where((e) => !e.key.isBefore(a) && e.key.isBefore(b))
      .fold(0, (t, e) => t + e.value);
  final lastFrom = from.subtract(SeasonWindow.yearShift);
  final lastTo = to.subtract(SeasonWindow.yearShift);
  final kwNow = sum(kw, from, to), kwLast = sum(kw, lastFrom, lastTo);
  final catNow = sum(cat, from, to), catLast = sum(cat, lastFrom, lastTo);
  if (kwLast <= 0 || catNow <= 0 || catLast <= 0) return null;
  return (kwNow / kwLast) / (catNow / catLast) - 1;
}
