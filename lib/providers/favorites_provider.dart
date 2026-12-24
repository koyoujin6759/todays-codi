import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/outfit_gallery.dart';

/// 기기 저장소. main()에서 미리 열어 overrideWithValue로 넣는다
/// (그래서 찜 목록을 처음부터 동기로 읽을 수 있다).
final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError('main()에서 SharedPreferences를 넣어 주세요.'),
);

/// 찜한 코디 사진 (최근에 찜한 것이 앞). 앱을 다시 켜도 남는다.
///
/// 홈 갤러리, 트렌드 상세, 코디 추천 결과, 크게 보기, 찜 목록 화면이
/// 모두 이 하나의 상태를 본다. 어디서 하트를 누르든 다른 화면에 바로 반영된다.
final favoritesProvider =
    NotifierProvider<FavoritesNotifier, List<GalleryPhoto>>(
      FavoritesNotifier.new,
    );

class FavoritesNotifier extends Notifier<List<GalleryPhoto>> {
  static const storageKey = 'favorite_photos';

  @override
  List<GalleryPhoto> build() {
    final raw = ref.watch(sharedPreferencesProvider).getString(storageKey);
    if (raw == null) return const [];
    try {
      return (jsonDecode(raw) as List)
          .whereType<Map<String, dynamic>>()
          .map(GalleryPhoto.fromJson)
          .whereType<GalleryPhoto>()
          .toList();
    } on FormatException {
      return const [];
    } on TypeError {
      return const [];
    }
  }

  bool contains(String pinUrl) => state.any((p) => p.pinUrl == pinUrl);

  /// 찜 ↔ 해제. 찜하면 true를 돌려준다.
  bool toggle(GalleryPhoto photo) {
    final saved = contains(photo.pinUrl);
    _set(
      saved
          ? [
              for (final p in state)
                if (p.pinUrl != photo.pinUrl) p,
            ]
          : [photo, ...state],
    );
    return !saved;
  }

  void clear() => _set(const []);

  void _set(List<GalleryPhoto> photos) {
    state = photos;
    ref
        .read(sharedPreferencesProvider)
        .setString(
          storageKey,
          jsonEncode([for (final p in photos) p.toJson()]),
        );
  }
}
