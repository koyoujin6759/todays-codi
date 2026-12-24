import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/style_profile.dart';
import 'favorites_provider.dart';

/// 내 취향. 바꾸면 바로 저장되고, 코디 추천·스타일리스트·가격비교가
/// 다음 요청부터 이 값을 함께 보낸다.
final styleProfileProvider =
    NotifierProvider<StyleProfileNotifier, StyleProfile>(
      StyleProfileNotifier.new,
    );

class StyleProfileNotifier extends Notifier<StyleProfile> {
  static const storageKey = 'style_profile';

  @override
  StyleProfile build() {
    final raw = ref.watch(sharedPreferencesProvider).getString(storageKey);
    if (raw == null) return const StyleProfile();
    try {
      final json = jsonDecode(raw);
      return json is Map<String, dynamic>
          ? StyleProfile.fromJson(json)
          : const StyleProfile();
    } on FormatException {
      return const StyleProfile();
    }
  }

  void setGender(Gender gender) => _set(state.copyWith(gender: gender));

  void toggleStyle(String style) => _set(state.toggleStyle(style));

  /// 이미 고른 핏을 다시 고르면 해제.
  void setFit(String fit) =>
      _set(state.copyWith(fit: () => state.fit == fit ? null : fit));

  void setMaxBudget(int? won) => _set(state.copyWith(maxBudget: () => won));

  void reset() => _set(const StyleProfile());

  void _set(StyleProfile profile) {
    state = profile;
    ref
        .read(sharedPreferencesProvider)
        .setString(storageKey, jsonEncode(profile.toJson()));
  }
}
