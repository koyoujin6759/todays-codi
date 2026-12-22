import 'dart:convert';

import 'package:flutter/services.dart';

/// 시즌 트렌드 데이터 (패션 리포트·팬톤 발표를 직접 정리한 assets/trends/season_trends.json).
class TrendData {
  const TrendData({
    required this.updated,
    required this.colorsOfTheYear,
    required this.seasons,
  });

  /// 마지막으로 정리한 날짜.
  final String updated;
  final List<ColorOfTheYear> colorsOfTheYear;
  final List<TrendSeason> seasons;

  factory TrendData.fromJson(Map<String, dynamic> json) => TrendData(
    updated: json['updated'] as String? ?? '',
    colorsOfTheYear: _list(json['colorOfTheYear'], ColorOfTheYear.fromJson),
    seasons: _list(
      json['seasons'],
      TrendSeason.fromJson,
    ).where((s) => s.colors.isNotEmpty || s.items.isNotEmpty).toList(),
  );
}

class ColorOfTheYear {
  const ColorOfTheYear({
    required this.year,
    required this.name,
    required this.code,
    required this.color,
    required this.note,
    required this.source,
    required this.url,
  });

  final int year;
  final String name;
  final String code;
  final Color color;
  final String note;
  final String source;
  final String url;

  factory ColorOfTheYear.fromJson(Map<String, dynamic> json) => ColorOfTheYear(
    year: (json['year'] as num?)?.toInt() ?? 0,
    name: json['name'] as String? ?? '',
    code: json['code'] as String? ?? '',
    color: parseHexColor(json['hex']),
    note: json['note'] as String? ?? '',
    source: json['source'] as String? ?? '',
    url: json['url'] as String? ?? '',
  );
}

class TrendSeason {
  const TrendSeason({
    required this.id,
    required this.label,
    required this.title,
    required this.summary,
    required this.colors,
    required this.items,
    required this.sources,
  });

  final String id;

  /// 탭 이름 (예: "26 FW").
  final String label;

  /// 예: "2026 가을·겨울".
  final String title;
  final String summary;
  final List<TrendColor> colors;
  final List<TrendItem> items;
  final List<TrendSource> sources;

  factory TrendSeason.fromJson(Map<String, dynamic> json) => TrendSeason(
    id: json['id'] as String? ?? '',
    label: json['label'] as String? ?? '',
    title: json['title'] as String? ?? '',
    summary: json['summary'] as String? ?? '',
    colors: _list(json['colors'], TrendColor.fromJson),
    items: _list(json['items'], TrendItem.fromJson),
    sources: _list(json['sources'], TrendSource.fromJson),
  );
}

class TrendColor {
  const TrendColor({
    required this.name,
    required this.color,
    required this.note,
    required this.query,
  });

  final String name;

  /// 화면용 근사 색상.
  final Color color;
  final String note;

  /// 핀터레스트 코디 사진 검색어.
  final String query;

  factory TrendColor.fromJson(Map<String, dynamic> json) => TrendColor(
    name: json['name'] as String? ?? '',
    color: parseHexColor(json['hex']),
    note: json['note'] as String? ?? '',
    query: json['query'] as String? ?? '${json['name'] ?? ''} 코디',
  );
}

class TrendItem {
  const TrendItem({
    required this.name,
    required this.note,
    required this.query,
  });

  final String name;
  final String note;
  final String query;

  factory TrendItem.fromJson(Map<String, dynamic> json) => TrendItem(
    name: json['name'] as String? ?? '',
    note: json['note'] as String? ?? '',
    query: json['query'] as String? ?? '${json['name'] ?? ''} 코디',
  );
}

class TrendSource {
  const TrendSource({required this.name, required this.url});

  final String name;
  final String url;

  factory TrendSource.fromJson(Map<String, dynamic> json) => TrendSource(
    name: json['name'] as String? ?? '',
    url: json['url'] as String? ?? '',
  );
}

/// "#6B1F2E" → Color. 잘못된 값이면 회색.
Color parseHexColor(Object? hex) {
  final s = (hex is String ? hex : '').replaceFirst('#', '');
  final v = int.tryParse(s, radix: 16);
  if (s.length != 6 || v == null) return const Color(0xFF9E9E9E);
  return Color(0xFF000000 | v);
}

List<T> _list<T>(Object? v, T Function(Map<String, dynamic>) parse) =>
    v is List ? v.whereType<Map<String, dynamic>>().map(parse).toList() : <T>[];

const trendsAsset = 'assets/trends/season_trends.json';

TrendData parseTrends(String body) =>
    TrendData.fromJson(jsonDecode(body) as Map<String, dynamic>);

Future<TrendData> loadTrends([AssetBundle? bundle]) async =>
    parseTrends(await (bundle ?? rootBundle).loadString(trendsAsset));
