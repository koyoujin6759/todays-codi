import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:toy/main.dart';
import 'package:toy/models/outfit_gallery.dart';
import 'package:toy/screens/home_page.dart';
import 'package:toy/screens/gallery_photo_page.dart';
import 'package:toy/screens/outfit_recommend_page.dart';
import 'package:toy/screens/price_compare_page.dart';
import 'package:toy/screens/stylist_chat_page.dart';

Widget _app() => const ToyApp();

void main() {
  testWidgets('헤더, 하단 네비게이션, 탭 전환이 동작한다', (tester) async {
    await tester.pumpWidget(_app());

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
    expect(find.text('임시 메뉴 1'), findsOneWidget);
  });

  testWidgets('홈의 코디 추천받기 버튼이 업로드 화면을 연다', (tester) async {
    await tester.pumpWidget(_app());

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
    await tester.pumpWidget(_app());

    await tester.tap(find.text('가격비교'));
    await tester.pumpAndSettle();

    expect(find.byType(PriceComparePage), findsOneWidget);
    expect(find.text('가격을 비교할 아이템 사진을 올려주세요'), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '비슷한 상품 가격 비교'),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('홈의 코디 둘러보기는 카테고리 칩을 보여준다', (tester) async {
    await tester.pumpWidget(_app());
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
      const MaterialApp(
        home: GalleryPhotoPage(title: '트렌치코트 코디', photo: photo),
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
}
