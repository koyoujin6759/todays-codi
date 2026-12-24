import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/favorites_provider.dart';
import '../providers/style_profile_provider.dart';
import '../theme/app_theme.dart';
import 'favorites_page.dart';
import 'home_page.dart';
import 'price_compare_page.dart';
import 'style_profile_page.dart';
import 'stylist_chat_page.dart';
import 'trend_page.dart';

/// 앱의 기본 뼈대: 상단 헤더 + 본문 + 하단 네비게이션바.
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

/// 찜한 코디 화면을 연다 (헤더 하트, 메뉴).
void openFavorites(BuildContext context) => Navigator.of(
  context,
).push(MaterialPageRoute(builder: (_) => const FavoritesPage()));

class _MainShellState extends State<MainShell> {
  // 0: 가격비교, 1: 홈, 2: 스타일리스트, 3: 트렌드 — 앱 시작 시 홈 탭 선택.
  int _currentIndex = 1;

  // 한 번이라도 연 탭만 만든다 (트렌드 탭의 네이버 조회 등은 처음 열 때 시작).
  final _opened = <int>{1};

  static const _pages = <Widget>[
    PriceComparePage(),
    HomePage(),
    StylistChatPage(),
    TrendPage(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        // 워드마크: '디'의 세로획이 옷걸이 갈고리(물음표)로 이어진다
        title: Image.asset(
          'assets/brand/wordmark.png',
          height: 40,
          semanticLabel: '오늘의코디',
          filterQuality: FilterQuality.medium,
        ),
        actions: [
          const _FavoritesAction(),
          Builder(
            builder: (context) => IconButton(
              icon: const Icon(Icons.menu),
              tooltip: '메뉴',
              onPressed: () => Scaffold.of(context).openEndDrawer(),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      endDrawer: const _MenuDrawer(),
      body: IndexedStack(
        index: _currentIndex,
        children: [
          for (var i = 0; i < _pages.length; i++)
            _opened.contains(i) ? _pages[i] : const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.line)),
        ),
        child: NavigationBar(
          selectedIndex: _currentIndex,
          onDestinationSelected: (index) => setState(() {
            _currentIndex = index;
            _opened.add(index);
          }),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.sell_outlined),
              selectedIcon: Icon(Icons.sell),
              label: '가격비교',
            ),
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home),
              label: '홈',
            ),
            NavigationDestination(
              icon: Icon(Icons.chat_bubble_outline),
              selectedIcon: Icon(Icons.chat_bubble),
              label: '스타일리스트',
            ),
            NavigationDestination(
              icon: Icon(Icons.trending_up),
              selectedIcon: Icon(Icons.trending_up),
              label: '트렌드',
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuDrawer extends ConsumerWidget {
  const _MenuDrawer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(favoritesProvider.select((list) => list.length));
    final profile = ref.watch(styleProfileProvider);
    return Drawer(
      child: SafeArea(
        child: ListView(
          children: [
            const ListTile(title: Text('메뉴', style: TextStyle(fontSize: 20))),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.favorite_border),
              title: const Text('찜한 코디'),
              trailing: Text(
                '$count',
                style: const TextStyle(color: AppColors.muted),
              ),
              onTap: () {
                Navigator.pop(context);
                openFavorites(context);
              },
            ),
            ListTile(
              leading: const Icon(Icons.tune),
              title: const Text('내 취향'),
              subtitle: profile.isEmpty
                  ? null
                  : Text(
                      profile.summary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
              onTap: () {
                Navigator.pop(context);
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const StyleProfilePage()),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// 헤더의 하트: 찜한 개수를 배지로 보여준다 (어느 화면에서 찜해도 바로 바뀐다).
class _FavoritesAction extends ConsumerWidget {
  const _FavoritesAction();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(favoritesProvider.select((list) => list.length));
    return IconButton(
      tooltip: '찜한 코디',
      onPressed: () => openFavorites(context),
      icon: Badge(
        isLabelVisible: count > 0,
        label: Text('$count'),
        child: const Icon(Icons.favorite_border),
      ),
    );
  }
}
