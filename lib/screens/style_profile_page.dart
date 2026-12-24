import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/style_profile.dart';
import '../providers/style_profile_provider.dart';
import '../theme/app_theme.dart';

/// 내 취향 설정. 고르는 즉시 저장된다.
class StyleProfilePage extends ConsumerWidget {
  const StyleProfilePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(styleProfileProvider);
    final notifier = ref.read(styleProfileProvider.notifier);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('내 취향'),
        actions: [
          if (!profile.isEmpty)
            TextButton(onPressed: notifier.reset, child: const Text('초기화')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        children: [
          Text(
            '설정한 취향은 코디 추천, AI 스타일리스트, 가격비교에 함께 반영돼요.',
            style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.muted),
          ),
          const _Title('성별'),
          _Chips(
            children: [
              for (final g in Gender.values)
                ChoiceChip(
                  label: Text(g.label),
                  selected: profile.gender == g,
                  onSelected: (_) => notifier.setGender(g),
                ),
            ],
          ),
          const _Title('선호 스타일', hint: '여러 개 고를 수 있어요'),
          _Chips(
            children: [
              for (final s in StyleProfile.styleOptions)
                FilterChip(
                  label: Text(s),
                  selected: profile.styles.contains(s),
                  onSelected: (_) => notifier.toggleStyle(s),
                ),
            ],
          ),
          const _Title('선호 핏'),
          _Chips(
            children: [
              for (final f in StyleProfile.fitOptions)
                ChoiceChip(
                  label: Text(f),
                  selected: profile.fit == f,
                  onSelected: (_) => notifier.setFit(f),
                ),
            ],
          ),
          const _Title('아이템 하나당 예산', hint: '가격비교에서 예산 이하 상품만 볼 수 있어요'),
          _Chips(
            children: [
              ChoiceChip(
                label: const Text('제한 없음'),
                selected: profile.maxBudget == null,
                onSelected: (_) => notifier.setMaxBudget(null),
              ),
              for (final b in StyleProfile.budgetOptions)
                ChoiceChip(
                  label: Text('${formatBudget(b)} 이하'),
                  selected: profile.maxBudget == b,
                  onSelected: (_) => notifier.setMaxBudget(b),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Title extends StatelessWidget {
  const _Title(this.text, {this.hint});

  final String text;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 28, bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(text, style: theme.textTheme.titleMedium),
          if (hint != null) ...[
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                hint!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.muted,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Chips extends StatelessWidget {
  const _Chips({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) =>
      Wrap(spacing: 8, runSpacing: 8, children: children);
}
