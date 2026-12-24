import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:toy/main.dart';
import 'package:toy/models/outfit_gallery.dart';
import 'package:toy/providers/favorites_provider.dart';
import 'package:toy/screens/favorites_page.dart';
import 'package:toy/screens/home_page.dart';
import 'package:toy/screens/gallery_photo_page.dart';
import 'package:toy/screens/outfit_recommend_page.dart';
import 'package:toy/screens/price_compare_page.dart';
import 'package:toy/screens/stylist_chat_page.dart';
import 'package:toy/widgets/pinterest_photo_grid.dart';

GalleryPhoto _photo(int n) => GalleryPhoto(
  imageUrl: 'https://i.pinimg.com/736x/$n.jpg',
  thumbnailUrl: 'https://i.pinimg.com/236x/$n.jpg',
  width: 736,
  height: 981,
  pinUrl: 'https://www.pinterest.com/pin/$n/',
);

/// 기기 저장소에 [saved]가 들어 있는 상태로 [child]를 띄운다.
Future<Widget> _scope(
  Widget child, {
  Map<String, Object> saved = const {},
}) async {
  SharedPreferences.setMockInitialValues(saved);
  final prefs = await SharedPreferences.getInstance();
  return ProviderScope(
    overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    child: child,
  );
}

Future<Widget> _app({Map<String, Object> saved = const {}}) =>
    _scope(const ToyApp(), saved: saved);

Finder _tile(int n) =>
    find.byKey(ValueKey('https://www.pinterest.com/pin/$n/'));

void main() {
  testWidgets('헤더, 하단 네비게이션, 탭 전환이 동작한다', (tester) async {
    await tester.pumpWidget(await _app());

    expect(find.byIcon(Icons.menu), findsOneWidget);
    expect(find.bySemanticsLabel('오늘의코디'), findsOneWidget);
    expect(find.text('가격비교'), findsOneWidget);
    expect(find.text('스타일리스트'), findsOneWidget);
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      1,
    );

    await tester.tap(find.text('스타일리스트'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      2,
    );
    expect(find.byType(StylistChatPage), findsOneWidget);
    expect(find.text('AI 스타일리스트'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    expect(find.text('찜한 코디'), findsWidgets);
  });

  testWidgets('홈의 코디 추천받기 버튼이 업로드 화면을 연다', (tester) async {
    await tester.pumpWidget(await _app());

    await tester.tap(find.widgetWithText(FilledButton, '코디 추천받기'));
    await tester.pumpAndSettle();

    expect(find.byType(OutfitRecommendPage), findsOneWidget);
    expect(find.text('옷이나 신발 사진을 올려주세요'), findsOneWidget);
    // 사진을 올리기 전엔 추천 버튼 비활성화
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '코디 추천받기'),
    );
    expect(button.onPressed, isNull);

    // 업로드 영역을 탭하면 앨범/카메라 선택지가 뜬다
    await tester.tap(find.text('옷이나 신발 사진을 올려주세요'));
    await tester.pumpAndSettle();
    expect(find.text('앨범에서 선택'), findsOneWidget);
    expect(find.text('카메라로 촬영'), findsOneWidget);
  });

  testWidgets('가격비교 탭은 가격 비교 화면이다', (tester) async {
    await tester.pumpWidget(await _app());

    await tester.tap(find.text('가격비교'));
    await tester.pumpAndSettle();

    expect(find.byType(PriceComparePage), findsOneWidget);
    expect(find.text('가격을 비교할 아이템 사진을 올려주세요'), findsOneWidget);
    expect(find.text('내 취향을 설정하면 더 잘 맞게 추천해 드려요'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('비슷한 상품 가격 비교'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(PriceComparePage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '비슷한 상품 가격 비교'),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('홈의 코디 둘러보기는 카테고리 칩을 보여준다', (tester) async {
    await tester.pumpWidget(await _app());
    await tester.pumpAndSettle();

    final homeScroll = find
        .descendant(
          of: find.byType(HomePage),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('로퍼'),
      300,
      scrollable: homeScroll,
    );
    expect(find.text('코디 둘러보기'), findsOneWidget);
    expect(find.byType(ActionChip), findsNWidgets(browseCategories.length));
    expect(find.text('트렌치코트'), findsOneWidget);
  });

  testWidgets('사진 상세 화면은 출처와 원본 핀 링크를 보여준다', (tester) async {
    const photo = GalleryPhoto(
      imageUrl: 'https://i.pinimg.com/736x/a.jpg',
      thumbnailUrl: 'https://i.pinimg.com/236x/a.jpg',
      width: 736,
      height: 981,
      pinUrl: 'https://www.pinterest.com/pin/1/',
      title: 'Styling trench',
      pinner: 'kim',
    );
    await tester.pumpWidget(
      await _scope(
        const MaterialApp(
          home: GalleryPhotoPage(title: '트렌치코트 코디', photo: photo),
        ),
      ),
    );
    await tester.scrollUntilVisible(
      find.text('Pinterest에서 보기'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('트렌치코트 코디'), findsOneWidget);
    expect(find.text('Styling trench'), findsOneWidget);
    expect(find.text('출처: Pinterest · @kim'), findsOneWidget);
  });

  testWidgets('사진의 하트로 찜하면 찜 목록에 바로 모이고, 다시 누르면 빠진다', (tester) async {
    await tester.pumpWidget(
      await _scope(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                PinterestPhotoGrid(photos: [_photo(1), _photo(2)], title: '코디'),
              ],
            ),
          ),
        ),
      ),
    );
    Finder heart(Finder scope, int n, String label) => find.descendant(
      of: find.descendant(of: scope, matching: _tile(n)),
      matching: find.bySemanticsLabel(label),
    );

    await tester.tap(heart(find.byType(Scaffold), 1, '찜하기'));
    await tester.tap(heart(find.byType(Scaffold), 2, '찜하기'));
    await tester.pumpAndSettle();
    expect(heart(find.byType(Scaffold), 1, '찜 해제'), findsOneWidget);

    Navigator.of(
      tester.element(find.byType(ListView)),
    ).push(MaterialPageRoute(builder: (_) => const FavoritesPage()));
    await tester.pumpAndSettle();
    expect(find.text('2개'), findsOneWidget);

    await tester.tap(heart(find.byType(FavoritesPage), 1, '찜 해제'));
    await tester.pumpAndSettle();
    expect(find.text('1개'), findsOneWidget);
    expect(
      find.descendant(of: find.byType(FavoritesPage), matching: _tile(1)),
      findsNothing,
    );
  });

  testWidgets('저장된 찜 개수가 헤더 배지에 보이고, 누르면 찜 목록을 연다', (tester) async {
    await tester.pumpWidget(
      await _app(
        saved: {
          FavoritesNotifier.storageKey: jsonEncode([
            _photo(1).toJson(),
            _photo(2).toJson(),
          ]),
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(Badge), matching: find.text('2')),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip('찜한 코디'));
    await tester.pumpAndSettle();
    expect(find.byType(FavoritesPage), findsOneWidget);
    expect(find.text('2개'), findsOneWidget);
  });
}
