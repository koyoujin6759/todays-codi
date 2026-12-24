import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/interest_trend.dart';
import '../models/outfit_gallery.dart';
import '../models/trends.dart';
import '../services/naver_trend_service.dart';
import '../services/pinterest_service.dart';

/// 실패해도 자동으로 다시 부르지 않는다.
/// 외부 API는 호출 횟수가 한정되어 있어서, 다시 시도는 사용자가 직접 한다.
Duration? noRetry(int retryCount, Object error) => null;

// ── 서비스 ─────────────────────────────────────────────
// 테스트에서는 overrideWithValue로 가짜 서비스(MockClient)를 끼운다.

/// 앱 에셋을 읽는 번들. 테스트에서 작은 가짜 데이터로 바꿔 끼운다.
final assetBundleProvider = Provider<AssetBundle>((ref) => rootBundle);

final pinterestServiceProvider = Provider<PinterestService>(
  (ref) => PinterestService(),
);

final naverTrendServiceProvider = Provider<NaverTrendService>(
  (ref) => NaverTrendService(),
);

// ── 데이터 ─────────────────────────────────────────────

/// 트렌드 탭의 올해의 컬러·시즌 트렌드 (앱 에셋).
final trendsProvider = FutureProvider<TrendData>(
  (ref) => loadTrends(ref.watch(assetBundleProvider)),
  retry: noRetry,
);

/// 관심 급상승 후보 키워드 (앱 에셋).
final interestCandidatesProvider = FutureProvider<InterestCandidates>(
  (ref) => loadInterestCandidates(ref.watch(assetBundleProvider)),
  retry: noRetry,
);

/// 네이버 쇼핑인사이트로 순위를 매긴 "지금 관심 급상승".
/// 네이버 키가 없으면 null (섹션을 숨긴다).
final interestReportProvider = FutureProvider<InterestReport?>((ref) async {
  final naver = ref.watch(naverTrendServiceProvider);
  if (!naver.isConfigured) return null;
  final candidates = await ref.watch(interestCandidatesProvider.future);
  return naver.fetchRising(candidates);
}, retry: noRetry);

/// 검색어 하나로 찾은 핀터레스트 코디 사진 (트렌드 상세 화면).
/// 화면을 닫으면 버리고, 같은 검색어로 다시 열면 새로 찾는다.
final trendPhotosProvider = FutureProvider.autoDispose
    .family<List<GalleryPhoto>, String>(
      (ref, query) => ref.watch(pinterestServiceProvider).searchAll([query]),
      retry: noRetry,
    );
