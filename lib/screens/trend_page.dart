import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/interest_trend.dart';
import '../models/trends.dart';
import '../services/naver_trend_service.dart';
import '../services/pinterest_service.dart';
import '../theme/app_theme.dart';
import '../widgets/text_tabs.dart';
import '../widgets/sparkline.dart';
import 'trend_detail_page.dart';

/// 트렌드 탭: 올해의 컬러 + 시즌별 트렌드 컬러·아이템 (리포트 기반).
class TrendPage extends StatefulWidget {
  const TrendPage({
    super.key,
    this.trends,
    this.pinterest,
    this.naver,
    this.interestCandidates,
  });

  /// 트렌드 데이터 (테스트용). 없으면 앱 에셋에서 읽는다.
  final Future<TrendData>? trends;

  /// 상세 화면의 코디 사진 검색 (테스트용).
  final PinterestService? pinterest;

  /// 관심 급상승 데이터 (테스트용). 없으면 env.json의 네이버 키로 만든다.
  final NaverTrendService? naver;

  /// 관심 급상승 후보 키워드 (테스트용). 없으면 앱 에셋에서 읽는다.
  final Future<InterestCandidates>? interestCandidates;

  @override
  State<TrendPage> createState() => _TrendPageState();
}

class _TrendPageState extends State<TrendPage> {
  Future<TrendData>? _trends;
  Future<InterestReport>? _rising;
  late final NaverTrendService _naver = widget.naver ?? NaverTrendService();
  int _season = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _trends ??= widget.trends ?? loadTrends(DefaultAssetBundle.of(context));
    if (_rising == null && _naver.isConfigured) {
      final candidates =
          widget.interestCandidates ??
          loadInterestCandidates(DefaultAssetBundle.of(context));
      _rising = candidates.then(_naver.fetchRising);
    }
  }

  void _openDetail({
    required String title,
    required String note,
    required String query,
    Color? color,
  }) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TrendDetailPage(
          title: title,
          note: note,
          query: query,
          color: color,
          pinterest: widget.pinterest,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FutureBuilder<TrendData>(
      future: _trends,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        final data = snapshot.data;
        if (data == null || data.seasons.isEmpty) {
          return const Center(child: Text('트렌드 정보를 불러오지 못했어요.'));
        }
        final season = data.seasons[_season.clamp(0, data.seasons.length - 1)];
        return ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
              child: Text('트렌드', style: theme.textTheme.headlineSmall),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                '패션위크·트렌드 리포트로 정리한 시즌 트렌드',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: AppColors.muted,
                ),
              ),
            ),
            const SizedBox(height: 20),
            if (data.colorsOfTheYear.isNotEmpty)
              _ColorOfTheYearCard(
                current: data.colorsOfTheYear.first,
                previous: data.colorsOfTheYear.skip(1).toList(),
              ),
            if (_rising != null)
              _RisingSection(
                report: _rising!,
                onOpen: (k, note) =>
                    _openDetail(title: k.keyword, note: note, query: k.query),
              ),
            const SizedBox(height: 28),
            TextTabs(
              labels: [for (final s in data.seasons) s.label],
              selected: data.seasons.indexOf(season),
              onSelect: (i) => setState(() => _season = i),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              child: Text(season.title, style: theme.textTheme.titleLarge),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
              child: Text(
                season.summary,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: AppColors.muted,
                  height: 1.5,
                ),
              ),
            ),
            if (season.colors.isNotEmpty) ...[
              const _SectionTitle('컬러'),
              SizedBox(
                height: 214,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  itemCount: season.colors.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 12),
                  itemBuilder: (context, i) {
                    final c = season.colors[i];
                    return _ColorCard(
                      color: c,
                      onTap: () => _openDetail(
                        title: c.name,
                        note: c.note,
                        query: c.query,
                        color: c.color,
                      ),
                    );
                  },
                ),
              ),
            ],
            if (season.items.isNotEmpty) ...[
              const _SectionTitle('아이템·스타일'),
              for (var i = 0; i < season.items.length; i++)
                _ItemRow(
                  index: i + 1,
                  item: season.items[i],
                  onTap: () => _openDetail(
                    title: season.items[i].name,
                    note: season.items[i].note,
                    query: season.items[i].query,
                  ),
                ),
            ],
            _Sources(season: season, updated: data.updated),
          ],
        );
      },
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 32, 20, 12),
      child: Text(text, style: Theme.of(context).textTheme.titleMedium),
    );
  }
}

/// 올해의 컬러: 그 색으로 꽉 채운 카드.
class _ColorOfTheYearCard extends StatelessWidget {
  const _ColorOfTheYearCard({required this.current, required this.previous});

  final ColorOfTheYear current;
  final List<ColorOfTheYear> previous;

  @override
  Widget build(BuildContext context) {
    final onColor = current.color.computeLuminance() > 0.5
        ? AppColors.ink
        : Colors.white;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Material(
        color: current.color,
        borderRadius: BorderRadius.circular(4),
        child: InkWell(
          borderRadius: BorderRadius.circular(4),
          onTap: () => _launch(current.url),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'COLOR OF THE YEAR ${current.year}',
                  style: TextStyle(
                    color: onColor.withValues(alpha: 0.85),
                    fontSize: 12,
                    letterSpacing: 2,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 56),
                Text(
                  current.name,
                  style: TextStyle(
                    fontFamily: serifFamily,
                    fontFamilyFallback: serifFallback,
                    fontSize: 40,
                    height: 1,
                    fontWeight: FontWeight.w700,
                    color: onColor,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  current.code,
                  style: TextStyle(color: onColor, letterSpacing: 1),
                ),
                const SizedBox(height: 12),
                Text(
                  current.note,
                  style: TextStyle(color: onColor, height: 1.5),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '출처: ${current.source}',
                        style: TextStyle(
                          color: onColor.withValues(alpha: 0.8),
                          fontSize: 12,
                        ),
                      ),
                    ),
                    for (final p in previous)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: _PreviousColor(color: p, textColor: onColor),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PreviousColor extends StatelessWidget {
  const _PreviousColor({required this.color, required this.textColor});

  final ColorOfTheYear color;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            color: color.color,
            border: Border.all(color: textColor.withValues(alpha: 0.6)),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          '${color.year} ${color.name}',
          style: TextStyle(color: textColor, fontSize: 12),
        ),
      ],
    );
  }
}

class _ColorCard extends StatelessWidget {
  const _ColorCard({required this.color, required this.onTap});

  final TrendColor color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: 128,
      child: Semantics(
        button: true,
        label: '${color.name} 코디 보기',
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: 128,
                decoration: BoxDecoration(
                  color: color.color,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: AppColors.line),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                color.name,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                color.note,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.muted,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({
    required this.index,
    required this.item,
    required this.onTap,
  });

  final int index;
  final TrendItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: AppColors.line)),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 36,
              child: Text(
                index.toString().padLeft(2, '0'),
                style: const TextStyle(
                  fontFamily: serifFamily,
                  fontFamilyFallback: serifFallback,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.note,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: AppColors.muted),
          ],
        ),
      ),
    );
  }
}

/// 관심 급상승: 네이버 쇼핑에서 작년 같은 기간보다 관심이 꾸준히 오른 키워드.
class _RisingSection extends StatelessWidget {
  const _RisingSection({required this.report, required this.onOpen});

  final Future<InterestReport> report;
  final void Function(RisingKeyword keyword, String note) onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: AppColors.muted);
    return FutureBuilder<InterestReport>(
      future: report,
      builder: (context, snapshot) {
        final data = snapshot.data;
        final header = Padding(
          padding: const EdgeInsets.fromLTRB(20, 36, 20, 4),
          child: Text('지금 관심 급상승', style: theme.textTheme.titleLarge),
        );
        if (snapshot.connectionState != ConnectionState.done) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              header,
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              ),
            ],
          );
        }
        if (data == null) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              header,
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  '네이버 쇼핑 데이터를 불러오지 못했어요. ${snapshot.error ?? ''}',
                  style: muted,
                ),
              ),
            ],
          );
        }
        final w = data.window;
        String note(RisingKeyword k) =>
            '네이버 쇼핑 ${w.label}(${w.rangeText}) 관심이 작년 같은 기간보다 '
            '${k.growthText} 늘었어요. 패션 카테고리 전체 흐름을 뺀 값이에요.';
        Widget group(String title, List<RisingKeyword> list) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
              child: Text(title, style: theme.textTheme.titleMedium),
            ),
            if (list.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                child: Text('이번 시즌에 뚜렷하게 오른 키워드가 아직 없어요.', style: muted),
              )
            else
              for (var i = 0; i < list.length; i++)
                _RisingRow(
                  rank: i + 1,
                  keyword: list[i],
                  onTap: () => onOpen(list[i], note(list[i])),
                ),
          ],
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            header,
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                '네이버 쇼핑 · ${w.label} ${w.rangeText} · 작년 같은 기간 대비',
                style: muted,
              ),
            ),
            group('컬러', data.colors),
            group('아이템', data.items),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Row(
                children: [
                  const SparklineLegend(color: AppColors.ink, label: '올해'),
                  const SizedBox(width: 12),
                  const SparklineLegend(color: AppColors.muted, label: '작년'),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text('4주 단위로 꾸준히 오른 키워드만 보여줘요.', style: muted),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _RisingRow extends StatelessWidget {
  const _RisingRow({
    required this.rank,
    required this.keyword,
    required this.onTap,
  });

  final int rank;
  final RisingKeyword keyword;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      label: '${keyword.keyword} 관심 ${keyword.growthText}, 코디 보기',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: AppColors.line)),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 28,
                child: Text(
                  '$rank',
                  style: const TextStyle(
                    fontFamily: serifFamily,
                    fontFamilyFallback: serifFallback,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      keyword.keyword,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${keyword.blocks}구간 중 ${keyword.upBlocks}구간 상승',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              Sparkline(
                current: keyword.thisSeason,
                previous: keyword.lastSeason,
                width: 72,
                height: 28,
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 64,
                child: Text(
                  keyword.growthText,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.visible,
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: Color(0xFFC8322A),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Sources extends StatelessWidget {
  const _Sources({required this.season, required this.updated});

  final TrendSeason season;
  final String updated;

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: AppColors.muted);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 32, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('출처 · $updated 정리', style: small),
          const SizedBox(height: 4),
          for (final s in season.sources)
            InkWell(
              onTap: () => _launch(s.url),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  s.name,
                  style: small?.copyWith(decoration: TextDecoration.underline),
                ),
              ),
            ),
          const SizedBox(height: 8),
          Text(
            '런웨이·리포트 기준이라 실제 매장 유행과 다를 수 있어요. 컬러는 화면용 근사 색상이에요.',
            style: small,
          ),
        ],
      ),
    );
  }
}

Future<void> _launch(String url) async {
  if (url.isEmpty) return;
  await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
}
