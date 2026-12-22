import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/outfit_gallery.dart';

class PinterestException implements Exception {
  PinterestException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// 핀터레스트 검색 결과 사진을 가져온다 (로그인 없이 웹사이트와 같은 검색 요청).
///
/// 공식 API가 아니어서 핀터레스트가 구조를 바꾸거나 막으면 실패할 수 있다.
/// 실패하면 화면에서는 핀터레스트 검색 링크만 보여준다.
/// 사용자가 요청할 때만 검색하고(한 번에 최대 3개 검색어), 이미지는 저장하지 않고 원본 핀으로 출처를 연결한다.
class PinterestService {
  PinterestService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const _userAgent =
      'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) '
      'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1';

  /// 검색어 여러 개의 결과를 번갈아 섞어 최대 [limit]장 (중복 제외).
  /// 검색어 하나가 실패해도 나머지 결과로 보여주고, 모두 실패하면 오류.
  Future<List<GalleryPhoto>> searchAll(
    List<String> queries, {
    int limit = 20,
  }) async {
    final targets = queries
        .map(outfitQuery)
        .where((q) => q.isNotEmpty)
        .take(3)
        .toList();
    if (targets.isEmpty) return const [];
    Object? lastError;
    final results = await Future.wait(
      targets.map((q) async {
        try {
          return await search(q);
        } catch (e) {
          lastError = e;
          return const <GalleryPhoto>[];
        }
      }),
    );
    if (results.every((r) => r.isEmpty) && lastError != null) {
      throw lastError!;
    }
    final merged = <GalleryPhoto>[];
    final seen = <String>{};
    for (var i = 0; merged.length < limit; i++) {
      var added = false;
      for (final list in results) {
        if (i >= list.length) continue;
        added = true;
        if (seen.add(list[i].imageUrl)) merged.add(list[i]);
        if (merged.length >= limit) break;
      }
      if (!added) break;
    }
    return merged;
  }

  /// 옷 코디 사진이 나오도록 검색어 끝에 "코디"를 붙인다.
  /// ("다크 브라운 단화 스타일링"처럼 쓰면 헤어 사진이 섞여 나온다.)
  static String outfitQuery(String query) {
    final q = query.trim().replaceFirst(RegExp(r'\s*(스타일링|룩)$'), '');
    if (q.isEmpty || q.contains('코디')) return q;
    return '$q 코디';
  }

  /// 검색어 하나의 첫 페이지 (최대 25장, 광고·동영상 제외).
  Future<List<GalleryPhoto>> search(String query) async {
    final uri = Uri.https(
      'www.pinterest.com',
      '/resource/BaseSearchResource/get/',
      {
        'source_url': '/search/pins/?q=$query',
        'data': jsonEncode({
          'options': {
            'query': query,
            'scope': 'pins',
            'page_size': 25,
            'bookmarks': <String>[],
          },
          'context': <String, Object>{},
        }),
      },
    );
    final http.Response res;
    try {
      res = await _client
          .get(
            uri,
            headers: {
              'User-Agent': _userAgent,
              'Accept': 'application/json',
              'X-Requested-With': 'XMLHttpRequest',
              'X-Pinterest-PWS-Handler': 'www/search/[scope].js',
            },
          )
          .timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw PinterestException('핀터레스트 응답이 너무 오래 걸려요.');
    } catch (e) {
      throw PinterestException('핀터레스트 검색에 실패했어요: $e');
    }
    if (res.statusCode != 200) {
      throw PinterestException('핀터레스트 검색에 실패했어요 (${res.statusCode}).');
    }
    return parseSearchResponse(
      utf8.decode(res.bodyBytes, allowMalformed: true),
    );
  }

  static List<GalleryPhoto> parseSearchResponse(String body) {
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      throw PinterestException('핀터레스트 응답을 읽지 못했어요.');
    }
    final response =
        (decoded is Map ? decoded['resource_response'] : null) as Map?;
    if (response == null || response['status'] != 'success') {
      throw PinterestException('핀터레스트 검색에 실패했어요.');
    }
    final results = (response['data'] as Map?)?['results'];
    if (results is! List) return const [];
    final photos = <GalleryPhoto>[];
    final seen = <String>{};
    for (final r in results.whereType<Map<String, dynamic>>()) {
      if (r['type'] != 'pin' ||
          r['is_promoted'] == true ||
          r['videos'] != null) {
        continue; // 광고, 동영상 핀은 건너뛴다
      }
      final images = r['images'];
      if (images is! Map) continue;
      final main = (images['736x'] ?? images['orig']) as Map?;
      final url = main?['url'] as String?;
      final id = r['id'];
      if (url == null || id == null || !seen.add(url)) continue;
      final pinner = r['pinner'];
      photos.add(
        GalleryPhoto(
          imageUrl: url,
          thumbnailUrl: ((images['236x'] as Map?)?['url'] as String?) ?? url,
          width: (main?['width'] as num?)?.toInt() ?? 0,
          height: (main?['height'] as num?)?.toInt() ?? 0,
          pinUrl: 'https://www.pinterest.com/pin/$id/',
          title: ((r['grid_title'] ?? r['title']) as String? ?? '').trim(),
          pinner: (pinner is Map ? pinner['username'] as String? : null) ?? '',
        ),
      );
    }
    return photos;
  }
}
