/// 실행 시 `--dart-define-from-file=env.json`으로 주입되는 설정값.
///
/// 토이 프로젝트용 방식: 키가 앱 바이너리에 포함되므로 배포용 앱에는 쓰지 말 것.
class Env {
  static const geminiApiKey = String.fromEnvironment('GEMINI_API_KEY');

  /// 가격 비교용 쇼핑 검색 (serpapi.com, 무료 월 250회).
  static const serpApiKey = String.fromEnvironment('SERPAPI_API_KEY');

  /// 필요하면 env.json에 GEMINI_MODEL을 넣어 다른 모델로 바꿀 수 있음.
  /// 무료 등급에서 gemini-flash-latest는 응답이 2분 이상 걸려 lite를 기본으로 씀.
  static const geminiModel = String.fromEnvironment(
    'GEMINI_MODEL',
    defaultValue: 'gemini-flash-lite-latest',
  );

  /// 기본 모델이 붐빌 때(503/429) 차례로 시도할 예비 모델들 (쉼표로 구분).
  static const _geminiFallbackModels = String.fromEnvironment(
    'GEMINI_FALLBACK_MODELS',
    defaultValue: 'gemini-3.1-flash-lite,gemini-3.5-flash',
  );
  static List<String> get geminiFallbackModels => _geminiFallbackModels
      .split(',')
      .map((m) => m.trim())
      .where((m) => m.isNotEmpty)
      .toList();

  /// 트렌드 탭 '관심 급상승'용 네이버 쇼핑인사이트 (NAVER API HUB, 한시 무료·월 5만 회).
  static const naverClientId = String.fromEnvironment('NAVER_CLIENT_ID');
  static const naverClientSecret = String.fromEnvironment(
    'NAVER_CLIENT_SECRET',
  );

  static bool get hasGeminiKey => geminiApiKey.isNotEmpty;
  static bool get hasSerpApiKey => serpApiKey.isNotEmpty;
  static bool get hasNaverKey =>
      naverClientId.isNotEmpty && naverClientSecret.isNotEmpty;
}
