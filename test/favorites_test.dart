import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:toy/models/outfit_gallery.dart';
import 'package:toy/providers/favorites_provider.dart';

GalleryPhoto _photo(int n) => GalleryPhoto(
  imageUrl: 'https://i.pinimg.com/736x/$n.jpg',
  thumbnailUrl: 'https://i.pinimg.com/236x/$n.jpg',
  width: 736,
  height: 981,
  pinUrl: 'https://www.pinterest.com/pin/$n/',
  title: '코디 $n',
  pinner: 'kim',
);

Future<ProviderContainer> _container([
  Map<String, Object> saved = const {},
]) async {
  SharedPreferences.setMockInitialValues(saved);
  final prefs = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('찜하면 앞에 쌓이고, 다시 누르면 빠진다', () async {
    final container = await _container();
    final favorites = container.read(favoritesProvider.notifier);

    expect(container.read(favoritesProvider), isEmpty);
    expect(favorites.toggle(_photo(1)), isTrue);
    expect(favorites.toggle(_photo(2)), isTrue);
    expect(container.read(favoritesProvider).map((p) => p.pinUrl), [
      _photo(2).pinUrl,
      _photo(1).pinUrl,
    ]);

    expect(favorites.toggle(_photo(1)), isFalse);
    expect(container.read(favoritesProvider).map((p) => p.pinUrl), [
      _photo(2).pinUrl,
    ]);
  });

  test('앱을 다시 켜도 찜 목록이 남는다', () async {
    final first = await _container();
    first.read(favoritesProvider.notifier)
      ..toggle(_photo(1))
      ..toggle(_photo(2));

    // 같은 기기 저장소로 새로 시작
    final prefs = await SharedPreferences.getInstance();
    final again = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(again.dispose);
    final restored = again.read(favoritesProvider);
    expect(restored.map((p) => p.pinUrl), [_photo(2).pinUrl, _photo(1).pinUrl]);
    expect(restored.first.title, '코디 2');
    expect(restored.first.aspectRatio, closeTo(736 / 981, 1e-9));

    again.read(favoritesProvider.notifier).clear();
    expect(prefs.getString(FavoritesNotifier.storageKey), '[]');
  });

  test('저장된 값이 깨져 있으면 빈 목록으로 시작한다', () async {
    for (final broken in ['not json', '{"a":1}', '[1, "x", {}]']) {
      final container = await _container({
        FavoritesNotifier.storageKey: broken,
      });
      expect(container.read(favoritesProvider), isEmpty, reason: broken);
    }
  });

  test('찜 여부만 지켜보는 쪽은 다른 사진을 찜해도 알림을 받지 않는다', () async {
    final container = await _container();
    var changes = 0;
    container.listen(
      favoritesProvider.select(
        (list) => list.any((p) => p.pinUrl == _photo(1).pinUrl),
      ),
      (_, _) => changes++,
    );
    final favorites = container.read(favoritesProvider.notifier);
    favorites.toggle(_photo(2));
    favorites.toggle(_photo(3));
    expect(changes, 0);
    favorites.toggle(_photo(1));
    expect(changes, 1);
  });
}
