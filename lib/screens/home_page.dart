import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/app_theme.dart';
import '../utils/links.dart';
import 'outfit_recommend_page.dart';

/// 홈 배너 사진 (Unsplash, 출처는 assets/brand/README.md).
const heroImageAsset = 'assets/brand/hero.jpg';

/// 코디 둘러보기 카테고리. 누르면 Pinterest 검색 페이지를 연다.
const browseCategories = [
  '트렌치코트',
  '숏패딩',
  '롱코트',
  '니트',
  '가디건',
  '와이드 데님',
  '슬랙스',
  '로퍼',
];

/// 메인(홈) 화면: 코디 추천받기 + 코디 둘러보기.
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        const _CreamBand(text: '사진 한 장으로 찾는 오늘의 코디'),
        _HeroBanner(
          onRecommend: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const OutfitRecommendPage()),
          ),
        ),
        const _BrowseSection(),
      ],
    );
  }
}

/// 배너 위의 크림색 띠 제목.
class _CreamBand extends StatelessWidget {
  const _CreamBand({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.cream,
      padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 20),
      alignment: Alignment.center,
      child: Text(
        text,
        style: Theme.of(
          context,
        ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
      ),
    );
  }
}

/// 화면 폭을 꽉 채운 사진 배너 + 세리프 제목 + 흰 버튼.
class _HeroBanner extends StatelessWidget {
  const _HeroBanner({required this.onRecommend});

  final VoidCallback onRecommend;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 460,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: AppColors.espresso),
          Image.asset(
            heroImageAsset,
            fit: BoxFit.cover,
            alignment: const Alignment(0, -0.2),
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
          // 글자가 잘 보이도록 아래쪽을 어둡게
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0, 0.45, 1],
                colors: [
                  Color(0x0D000000),
                  Color(0x33000000),
                  Color(0xB3000000),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 0, 28, 36),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                const Text(
                  'Daily Outfit',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: serifFamily,
                    fontFamilyFallback: serifFallback,
                    fontSize: 44,
                    height: 1.05,
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '옷이나 신발 사진을 올리면\nAI가 어울리는 코디를 찾아드려요',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Colors.white.withValues(alpha: 0.9),
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: onRecommend,
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: AppColors.ink,
                    minimumSize: const Size(260, 52),
                  ),
                  child: const Text('코디 추천받기'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 카테고리별 코디를 Pinterest 검색 페이지로 연결한다.
class _BrowseSection extends StatelessWidget {
  const _BrowseSection();

  Future<void> _open(BuildContext context, String category) async {
    final ok = await launchUrl(
      Uri.parse(pinterestSearchUrl('$category 코디')),
      mode: LaunchMode.externalApplication,
    );
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('링크를 열 수 없습니다.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 36, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('코디 둘러보기', style: theme.textTheme.headlineSmall),
          const SizedBox(height: 4),
          Text(
            '카테고리를 누르면 Pinterest에서 코디 사진을 볼 수 있어요.',
            style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.muted),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final category in browseCategories)
                ActionChip(
                  label: Text(category),
                  avatar: const Icon(Icons.open_in_new, size: 16),
                  onPressed: () => _open(context, category),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
