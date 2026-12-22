import 'dart:convert';

import 'package:flutter/services.dart';

/// 관심 급상승 후보 키워드 하나 (assets/trends/interest_keywords.json).
class InterestCandidate {
  const InterestCandidate({required this.keyword, required this.category});

  /// 네이버 쇼핑 검색어 (예: "버건디 니트").
  final String keyword;

  /// 네이버 쇼핑 카테고리 코드 (50000000 패션의류, 50000001 패션잡화).
  final String category;

  factory InterestCandidate.fromJson(Map<String, dynamic> json) =>
      InterestCandidate(
        keyword: json['keyword'] as String? ?? '',
        category: json['category'] as String? ?? '50000000',
      );
}

/// 시즌 종류별(SS/FW) 후보 목록.
class InterestCandidates {
  const InterestCandidates({required this.ss, required this.fw});

  final InterestGroup ss;
  final InterestGroup fw;

  InterestGroup forSeason(SeasonKind kind) => kind == SeasonKind.ss ? ss : fw;

  factory InterestCandidates.fromJson(Map<String, dynamic> json) =>
      InterestCandidates(
        ss: InterestGroup.fromJson(json['SS']),
        fw: InterestGroup.fromJson(json['FW']),
      );
}

class InterestGroup {
  const InterestGroup({required this.colors, required this.items});

  final List<InterestCandidate> colors;
  final List<InterestCandidate> items;

  factory InterestGroup.fromJson(Object? json) {
    List<InterestCandidate> list(Object? v) => v is List
        ? v
              .whereType<Map<String, dynamic>>()
              .map(InterestCandidate.fromJson)
              .where((c) => c.keyword.isNotEmpty)
              .toList()
        : const [];
    final map = json is Map ? json : const {};
    return InterestGroup(
      colors: list(map['colors']),
      items: list(map['items']),
    );
  }
}

const interestKeywordsAsset = 'assets/trends/interest_keywords.json';

InterestCandidates parseInterestCandidates(String body) =>
    InterestCandidates.fromJson(jsonDecode(body) as Map<String, dynamic>);

Future<InterestCandidates> loadInterestCandidates([
  AssetBundle? bundle,
]) async => parseInterestCandidates(
  await (bundle ?? rootBundle).loadString(interestKeywordsAsset),
);

enum SeasonKind { ss, fw }

/// 비교할 기간: 이번 시즌 시작일 ~ 어제, 그리고 작년 같은 기간.
class SeasonWindow {
  const SeasonWindow({
    required this.kind,
    required this.year,
    required this.start,
    required this.end,
  });

  final SeasonKind kind;

  /// 시즌 연도 (1·2월은 전년도 FW).
  final int year;

  /// 이번 시즌 비교 시작일과 마지막 날 (포함).
  final DateTime start;
  final DateTime end;

  /// 요일을 맞추려고 1년 = 364일로 본다.
  static const yearShift = Duration(days: 364);

  /// 예: "26 FW".
  String get label =>
      '${(year % 100).toString().padLeft(2, '0')} ${kind == SeasonKind.ss ? 'SS' : 'FW'}';

  /// 예: "9월 1일 ~ 12월 6일".
  String get rangeText =>
      '${start.month}월 ${start.day}일 ~ ${end.month}월 ${end.day}일';

  /// 3~8월은 SS, 9~2월은 FW. 시즌 초반(4주 미만)이면 최근 4주로 비교한다.
  factory SeasonWindow.forToday(DateTime today) {
    final day = DateTime(today.year, today.month, today.day);
    final end = day.subtract(const Duration(days: 1));
    final SeasonKind kind;
    final int year;
    if (end.month >= 3 && end.month <= 8) {
      kind = SeasonKind.ss;
      year = end.year;
    } else {
      kind = SeasonKind.fw;
      year = end.month >= 9 ? end.year : end.year - 1;
    }
    var start = kind == SeasonKind.ss
        ? DateTime(year, 3, 1)
        : DateTime(year, 9, 1);
    if (end.difference(start).inDays < 27) {
      start = end.subtract(const Duration(days: 27));
    }
    return SeasonWindow(kind: kind, year: year, start: start, end: end);
  }
}

/// 작년 같은 기간보다 관심이 오른 키워드 하나.
class RisingKeyword {
  const RisingKeyword({
    required this.keyword,
    required this.growth,
    required this.upBlocks,
    required this.blocks,
    required this.thisSeason,
    required this.lastSeason,
  });

  final String keyword;

  /// 카테고리 전체 흐름을 뺀 상대 증가율 (0.5 = +50%).
  final double growth;

  /// 4주 단위로 나눴을 때 작년보다 높았던 구간 수 / 전체 구간 수.
  final int upBlocks;
  final int blocks;

  /// 주별 관심 비중 (그래프용, 카테고리 대비).
  final List<double> thisSeason;
  final List<double> lastSeason;

  /// 핀터레스트 코디 사진 검색어.
  String get query => '$keyword 코디';

  String get growthText => '+${(growth * 100).round()}%';
}

class InterestReport {
  const InterestReport({
    required this.window,
    required this.colors,
    required this.items,
  });

  final SeasonWindow window;
  final List<RisingKeyword> colors;
  final List<RisingKeyword> items;
}
