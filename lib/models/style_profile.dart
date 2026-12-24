/// 성별 (검색어·추천에 반영).
enum Gender {
  unspecified('선택 안 함', ''),
  female('여성', '여자'),
  male('남성', '남자');

  const Gender(this.label, this.searchWord);

  final String label;

  /// 코디 검색어에 넣는 말 (예: "블랙 숏패딩 여자 코디").
  final String searchWord;
}

/// 내 취향: 코디 추천, 스타일리스트, 가격비교가 함께 참고하는 설정.
class StyleProfile {
  const StyleProfile({
    this.gender = Gender.unspecified,
    this.styles = const [],
    this.fit,
    this.maxBudget,
  });

  static const styleOptions = [
    '미니멀',
    '캐주얼',
    '클래식',
    '스트릿',
    '오피스',
    '러블리',
    '스포티',
    '빈티지',
  ];
  static const fitOptions = ['슬림핏', '레귤러핏', '오버핏'];

  /// 예산 상한 선택지 (원).
  static const budgetOptions = [30000, 50000, 100000, 200000];

  final Gender gender;

  /// 선호 스타일 (고른 순서).
  final List<String> styles;
  final String? fit;

  /// 아이템 하나의 예산 상한 (원). null이면 제한 없음.
  final int? maxBudget;

  bool get isEmpty =>
      gender == Gender.unspecified &&
      styles.isEmpty &&
      fit == null &&
      maxBudget == null;

  StyleProfile copyWith({
    Gender? gender,
    List<String>? styles,
    String? Function()? fit,
    int? Function()? maxBudget,
  }) => StyleProfile(
    gender: gender ?? this.gender,
    styles: styles ?? this.styles,
    fit: fit != null ? fit() : this.fit,
    maxBudget: maxBudget != null ? maxBudget() : this.maxBudget,
  );

  /// 스타일 하나를 켜고 끈다.
  StyleProfile toggleStyle(String style) => copyWith(
    styles: styles.contains(style)
        ? [
            for (final s in styles)
              if (s != style) s,
          ]
        : [...styles, style],
  );

  /// 화면에 보여줄 한 줄 요약 (예: "여성 · 미니멀, 클래식 · 오버핏 · 5만 원 이하").
  String get summary => [
    if (gender != Gender.unspecified) gender.label,
    if (styles.isNotEmpty) styles.join(', '),
    ?fit,
    if (maxBudget != null) '${formatBudget(maxBudget!)} 이하',
  ].join(' · ');

  /// AI에게 함께 보내는 설명. 비어 있으면 빈 문자열.
  String get promptNote {
    if (isEmpty) return '';
    final lines = [
      if (gender != Gender.unspecified) '- 성별: ${gender.label}',
      if (styles.isNotEmpty) '- 선호 스타일: ${styles.join(', ')}',
      if (fit != null) '- 선호 핏: $fit',
      if (maxBudget != null) '- 아이템 하나당 예산: ${formatBudget(maxBudget!)} 이하',
    ];
    return '사용자 취향 (참고용. 사진이나 질문 내용과 다르면 그쪽을 따르세요):\n'
        '${lines.join('\n')}';
  }

  Map<String, Object?> toJson() => {
    'gender': gender.name,
    'styles': styles,
    'fit': fit,
    'maxBudget': maxBudget,
  };

  static StyleProfile fromJson(Map<String, dynamic> json) {
    final styles = json['styles'];
    final fit = json['fit'];
    final budget = json['maxBudget'];
    return StyleProfile(
      gender: Gender.values.firstWhere(
        (g) => g.name == json['gender'],
        orElse: () => Gender.unspecified,
      ),
      styles: styles is List
          ? styles.whereType<String>().where(styleOptions.contains).toList()
          : const [],
      fit: fit is String && fitOptions.contains(fit) ? fit : null,
      maxBudget: budget is num && budget > 0 ? budget.toInt() : null,
    );
  }
}

/// 30000 → "3만 원", 15000 → "1.5만 원", 9000 → "9,000원".
String formatBudget(int won) {
  if (won < 10000) {
    final s = won.toString().replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => ',',
    );
    return '$s원';
  }
  final man = won / 10000;
  final text = man == man.roundToDouble()
      ? man.toInt().toString()
      : man.toStringAsFixed(1);
  return '$text만 원';
}
