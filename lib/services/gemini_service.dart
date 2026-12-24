import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/env.dart';
import '../models/chat.dart';
import '../models/outfit_analysis.dart';
import '../models/shopping.dart';

class GeminiException implements Exception {
  GeminiException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// 업로드한 옷/신발 사진을 Gemini로 분석해 코디 검색어를 만든다.
///
/// 무료 등급은 모델이 붐비면 503/429를 자주 돌려주므로,
/// 같은 모델로 한 번 더 시도하고 그래도 안 되면 예비 모델로 넘어간다.
class GeminiService {
  GeminiService({
    http.Client? client,
    String? apiKey,
    String? model,
    List<String>? fallbackModels,
    Duration retryDelay = const Duration(seconds: 2),
    Duration attemptTimeout = const Duration(seconds: 45),
  }) : _client = client ?? http.Client(),
       _apiKey = apiKey ?? Env.geminiApiKey,
       _models = {
         model ?? Env.geminiModel,
         ...(fallbackModels ?? Env.geminiFallbackModels),
       }.where((m) => m.isNotEmpty).toList(),
       _retryDelay = retryDelay,
       _attemptTimeout = attemptTimeout;

  final http.Client _client;
  final String _apiKey;
  final List<String> _models;
  final Duration _retryDelay;
  final Duration _attemptTimeout;

  /// 같은 모델에서 재시도할 횟수 (첫 시도 제외).
  static const _retriesPerModel = 1;

  /// 서버가 붐비거나 일시적인 오류라서 다시 시도해 볼 만한 상태 코드.
  static const _retryableStatus = {429, 500, 502, 503, 504};

  static const _prompt = '''
당신은 패션 스타일리스트입니다. 위에 "사진 1", "사진 2"…로 번호를 붙인 사진들은
한 사람이 함께 입으려는 패션 아이템(상의, 하의, 신발, 가방, 액세서리 등)입니다.

- items: 사진마다 하나씩, 사진 번호 순서 그대로 작성하세요 (사진 수와 개수가 같아야 함).
  - isFashionItem: 그 사진에 패션 아이템이 없으면 false.
  - itemName, category, colors, style, description: 한국어로, 간결하게.
  - pinterestQuery: 그 아이템 하나로 코디를 찾는 핀터레스트 한국어 검색어. 예: "화이트 청키 스니커즈 코디".
- 아래 항목은 isFashionItem이 true인 아이템 "전체"를 한 번에 입은 하나의 코디 기준으로 작성하세요.
  - outfitSummary: 아이템이 2개 이상이면 이 조합이 어떤 느낌의 코디인지, 잘 어울리는지 한국어 한두 문장. 1개면 빈 문자열.
  - stylingTips: 이 코디를 완성하는 팁 3개 (한국어, 한 문장씩. 부족한 아이템이 있으면 추천).
  - pinterestQueries: 모든 아이템이 함께 들어간 코디 사진을 핀터레스트에서 찾기 위한 한국어 검색어 3개.
    각 아이템의 색상과 종류를 모두 넣고, 반드시 "코디"로 끝내세요 ("스타일링", "룩"은 쓰지 마세요 —
    헤어·메이크업 사진이 섞여 나옵니다). 예: "화이트 셔츠 와이드 데님 블랙 로퍼 코디".
''';

  /// 프롬프트 끝에 내 취향과 그 취향을 어떻게 쓸지([howToUse])를 붙인다.
  static String withProfile(
    String prompt,
    String profileNote,
    String howToUse,
  ) => profileNote.isEmpty ? prompt : '$prompt\n$profileNote\n$howToUse\n';

  /// 사진 여러 장을 한 번에 분석한다. [onStatus]로 진행 상황(재시도, 모델 전환)을 알려준다.
  /// [profileNote]는 내 취향 설명 ([StyleProfile.promptNote]).
  Future<OutfitAnalysis> analyze(
    List<UploadImage> images, {
    String profileNote = '',
    void Function(String message)? onStatus,
  }) async {
    final json = await _generateJson(
      images,
      withProfile(
        _prompt,
        profileNote,
        '- 위 취향을 stylingTips와 pinterestQueries에 반영하세요. 성별을 알면 pinterestQueries의 '
        '"코디" 앞에 "여자" 또는 "남자"를 넣으세요 (예: "베이지 트렌치코트 여자 코디").',
      ),
      OutfitAnalysis.responseSchema,
      onStatus: onStatus,
    );
    return OutfitAnalysis.fromJson(json);
  }

  static const _shoppingPrompt = '''
당신은 온라인 쇼핑 도우미입니다. 첨부된 사진 속 패션 아이템(옷, 신발, 가방, 액세서리 등)과
비슷한 상품을 한국 쇼핑몰에서 찾아 가격을 비교하려고 합니다.

- isFashionItem: 사진에 패션 아이템이 없으면 false.
- itemName, category, description: 한국어로, 간결하게.
- shoppingQueries: 쇼핑 검색창에 그대로 넣을 한국어 검색어 3개. 가장 구체적인 것부터.
  색상·소재·핏·디테일·성별처럼 상품을 좁히는 단어를 넣고, 브랜드 로고가 확실히 보일 때만 브랜드명을 넣으세요.
  "코디", "스타일" 같은 단어는 넣지 마세요. 예: "블랙 레더 첼시부츠 남성", "아이보리 꽈배기 니트 가디건 여성".
- productKeywords: 상품 종류를 나타내는 핵심 단어 3~6개 (한국어와 영어, 표기 변형 포함).
  쇼핑 검색 결과의 상품명에 이 중 하나라도 들어 있어야 같은 종류의 상품으로 봅니다.
  색상·소재가 아니라 "무슨 물건인지"만 넣으세요. 예: 첼시부츠 → ["부츠", "첼시", "boots", "boot"],
  가디건 → ["가디건", "카디건", "cardigan"].
''';

  /// 쇼핑 가격 비교용 분석: 사진 한 장으로 상품 검색어를 만든다.
  Future<ShoppingAnalysis> analyzeForShopping(
    UploadImage image, {
    String profileNote = '',
    void Function(String message)? onStatus,
  }) async {
    final json = await _generateJson(
      [image],
      withProfile(
        _shoppingPrompt,
        profileNote,
        '- 사진 속 상품이 성별 구분이 있는 종류이고 성별을 알면 shoppingQueries에 "여성" 또는 "남성"을 넣으세요.',
      ),
      ShoppingAnalysis.responseSchema,
      onStatus: onStatus,
    );
    return ShoppingAnalysis.fromJson(json);
  }

  /// 사진들 + 프롬프트를 보내 [schema] 모양의 JSON을 받는다 (재시도·예비 모델 포함).
  Future<Map<String, dynamic>> _generateJson(
    List<UploadImage> images,
    String prompt,
    Map<String, Object> schema, {
    void Function(String message)? onStatus,
  }) async {
    if (_apiKey.isEmpty) {
      throw GeminiException('GEMINI_API_KEY가 설정되지 않았습니다.');
    }
    if (images.isEmpty) {
      throw GeminiException('분석할 사진이 없습니다.');
    }
    return _generateFromParts(
      [
        for (var i = 0; i < images.length; i++) ...[
          {'text': '사진 ${i + 1}:'},
          _imagePart(images[i]),
        ],
        {'text': prompt},
      ],
      schema,
      onStatus: onStatus,
    );
  }

  static Map<String, Object> _imagePart(UploadImage image) => {
    'inline_data': {
      'mime_type': image.mimeType,
      'data': base64Encode(image.bytes),
    },
  };

  static const _similarityPrompt = '''
"기준 상품" 사진과 쇼핑몰 "후보" 상품들(사진 + 상품명)을 비교하세요.
목적은 기준 상품과 최대한 비슷한 상품을 찾아 가격을 비교하는 것입니다.

scores에 후보마다 하나씩 작성하세요 (candidate는 후보 번호).
- sameType: 기준 상품과 같은 종류의 물건인지 (예: 플랫슈즈 vs 플랫슈즈 → true, 플랫슈즈 vs 티셔츠/부츠/가방 → false).
  상품 사진이 기준 상품 종류가 아니면 상품명과 상관없이 false.
- similarity: 0~100. 종류, 색상, 소재, 모양, 디테일이 얼마나 비슷한지.
  색상이 확실히 다르면(예: 브라운 vs 블랙) 50 이하로 주세요. 거의 같은 상품이면 90 이상.
''';

  /// 기준 사진과 후보 상품 사진들을 비교해 같은 종류인지·얼마나 비슷한지 점수를 매긴다.
  Future<List<SimilarityScore>> scoreSimilarity(
    UploadImage reference,
    List<SimilarityCandidate> candidates, {
    void Function(String message)? onStatus,
  }) async {
    if (_apiKey.isEmpty) {
      throw GeminiException('GEMINI_API_KEY가 설정되지 않았습니다.');
    }
    if (candidates.isEmpty) return const [];
    final json = await _generateFromParts(
      [
        {'text': '기준 상품:'},
        _imagePart(reference),
        for (var i = 0; i < candidates.length; i++) ...[
          {'text': '후보 ${i + 1}: ${candidates[i].title}'},
          _imagePart(candidates[i].image),
        ],
        {'text': _similarityPrompt},
      ],
      SimilarityScore.responseSchema,
      onStatus: onStatus,
    );
    final scores = json['scores'];
    if (scores is! List) return const [];
    return scores
        .whereType<Map<String, dynamic>>()
        .map(SimilarityScore.fromJson)
        .where((s) => s.candidate >= 1 && s.candidate <= candidates.length)
        .toList();
  }

  /// 요청 parts(텍스트·이미지)를 보내 [schema] 모양의 JSON을 받는다 (재시도·예비 모델 포함).
  Future<Map<String, dynamic>> _generateFromParts(
    List<Map<String, Object>> parts,
    Map<String, Object> schema, {
    void Function(String message)? onStatus,
  }) async {
    final body = jsonEncode({
      'contents': [
        {'parts': parts},
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
        'responseSchema': schema,
      },
    });

    late String lastError;
    for (var m = 0; m < _models.length; m++) {
      final model = _models[m];
      if (m > 0) onStatus?.call('다른 AI 모델($model)로 다시 시도하는 중…');
      for (var attempt = 0; attempt <= _retriesPerModel; attempt++) {
        if (attempt > 0) {
          onStatus?.call('AI 서버가 붐벼서 다시 시도하는 중…');
          await Future<void>.delayed(_retryDelay);
        }
        final result = await _request(model, body);
        if (result.json != null) return result.json!;
        lastError = result.error!;
        if (!result.retryable) throw GeminiException(lastError);
        // 할당량 초과(429)는 같은 모델로 바로 재시도해도 소용없으니 다음 모델로.
        if (result.status == 429) break;
      }
    }
    throw GeminiException('AI 서버가 지금 많이 붐벼요. 잠시 후 다시 시도해 주세요.\n($lastError)');
  }

  static const _stylistInstruction = '''
당신은 친근한 패션 스타일리스트 챗봇입니다. 한국어로 대화합니다.
- 코디 상담, 상황·날씨·계절별 옷차림, 체형에 맞는 스타일, 아이템 조합을 도와줍니다.
- 사진이 오면 사진 속 옷·신발·소품을 보고 구체적으로 조언합니다.
- 아이템을 추천할 때는 색상·소재·핏까지 구체적으로 말해 주세요 (예: "아이보리 울 니트 + 차콜 와이드 슬랙스").
- 정보가 부족하면(상황, 날씨, 선호 스타일 등) 짧게 되물어도 됩니다.
- 답변은 휴대폰 화면에서 읽기 좋게 짧은 문단과 "• " 목록으로 쓰고, 마크다운 기호(**, #)는 쓰지 마세요.
- 패션과 관계없는 질문에는 짧게 답하고 자연스럽게 패션 이야기로 돌아옵니다.
- 사용자가 코디 사진·착용 사진·예시 이미지를 보고 싶어 하면 "사진은 보여줄 수 없다"고 하지 말고
  show_outfit_photos 함수를 한 번 호출하세요. 앱이 실제 코디 사진을 찾아 채팅에 보여줍니다.
  이때 텍스트는 "이런 코디는 어떠세요?" 같은 한 문장 소개만 쓰세요 (사진을 글로 묘사하지 않기).
- 사용자가 사진을 원하지 않았다면 함수를 호출하지 마세요 (사진 검색 횟수가 한정되어 있어요).
''';

  static const _photoTool = {
    'functionDeclarations': [
      {
        'name': 'show_outfit_photos',
        'description':
            '이미지 검색으로 실제 코디(착용) 사진을 찾아 채팅에 보여준다. '
            '사용자가 코디 사진이나 예시 이미지를 보고 싶어 할 때만 호출.',
        'parameters': {
          'type': 'OBJECT',
          'properties': {
            'query': {
              'type': 'STRING',
              'description':
                  '구글 이미지 검색어 (한국어). 대화에서 추천·언급한 아이템의 색과 종류를 '
                  '2~3개 담고 "코디"로 끝낸다. 성별을 알면 넣는다. '
                  '예: "블랙 숏패딩 와이드 데님 여자 코디"',
            },
          },
          'required': ['query'],
        },
      },
    ],
  };

  /// 최근 대화만 보낸다 (오래된 대화와 사진이 쌓이면 느려지고 무료 한도를 빨리 쓴다).
  static const _maxChatHistory = 20;

  /// 스타일리스트 챗봇 답변을 조각조각 실시간으로 받는다 (텍스트 또는 사진 요청).
  ///
  /// 첫 조각을 받기 전에 서버가 붐비면(503/429) 다른 모델로 다시 시도한다.
  /// 답변 도중에 끊기면 그대로 오류를 던진다.
  Stream<ChatEvent> streamChat(
    List<ChatMessage> history, {
    String profileNote = '',
    void Function(String message)? onStatus,
  }) async* {
    if (_apiKey.isEmpty) {
      throw GeminiException('GEMINI_API_KEY가 설정되지 않았습니다.');
    }
    final turns = history.where((m) => !m.isError).toList();
    final recent = turns.length > _maxChatHistory
        ? turns.sublist(turns.length - _maxChatHistory)
        : turns;
    // 대화는 사용자 메시지로 시작해야 한다.
    final start = recent.indexWhere((m) => m.role == ChatRole.user);
    final body = jsonEncode({
      'systemInstruction': {
        'parts': [
          {
            'text': withProfile(
              _stylistInstruction,
              profileNote,
              '- 추천할 때 위 취향을 고려하세요. show_outfit_photos 검색어에도 성별과 선호 스타일을 반영하세요.',
            ),
          },
        ],
      },
      'contents': [
        for (final m
            in start < 0 ? const <ChatMessage>[] : recent.sublist(start))
          {
            'role': m.role == ChatRole.user ? 'user' : 'model',
            'parts': [
              if (m.image != null) _imagePart(m.image!),
              if (_historyText(m).isNotEmpty) {'text': _historyText(m)},
            ],
          },
      ],
      'tools': [_photoTool],
    });

    late String lastError;
    for (var m = 0; m < _models.length; m++) {
      final model = _models[m];
      if (m > 0) onStatus?.call('다른 AI 모델($model)로 다시 시도하는 중…');
      for (var attempt = 0; attempt <= _retriesPerModel; attempt++) {
        if (attempt > 0) {
          onStatus?.call('AI 서버가 붐벼서 다시 시도하는 중…');
          await Future<void>.delayed(_retryDelay);
        }
        final http.StreamedResponse res;
        try {
          final req =
              http.Request(
                  'POST',
                  Uri.parse(
                    'https://generativelanguage.googleapis.com/v1beta/models/$model:streamGenerateContent?alt=sse',
                  ),
                )
                ..headers['Content-Type'] = 'application/json'
                ..headers['x-goog-api-key'] = _apiKey
                ..body = body;
          res = await _client.send(req).timeout(_attemptTimeout);
        } on TimeoutException {
          lastError = '$model 응답 시간 초과';
          continue;
        } catch (e) {
          lastError = 'Gemini 요청에 실패했습니다: $e';
          continue;
        }
        if (res.statusCode != 200) {
          final text = await res.stream.bytesToString().catchError((_) => '');
          lastError = 'Gemini 오류 (${res.statusCode}): ${_errorMessage(text)}';
          if (!_retryableStatus.contains(res.statusCode)) {
            throw GeminiException(lastError);
          }
          if (res.statusCode == 429) break;
          continue;
        }
        yield* parseSse(res.stream);
        return;
      }
    }
    throw GeminiException('AI 서버가 지금 많이 붐벼요. 잠시 후 다시 시도해 주세요.\n($lastError)');
  }

  /// 지난 답변에서 사진을 보여줬다면 AI가 알 수 있게 한 줄 덧붙인다.
  /// (함수 호출 기록 자체를 다시 보내면 모델별 서명 규칙을 맞춰야 해서 글로 대신한다.)
  static String _historyText(ChatMessage m) {
    if (m.photoQuery == null) return m.text;
    final note = m.photos.isEmpty
        ? '("${m.photoQuery}" 코디 사진을 찾았지만 결과가 없었어요)'
        : '("${m.photoQuery}" 코디 사진 ${m.photos.length}장을 보여드렸어요)';
    return m.text.isEmpty ? note : '${m.text}\n$note';
  }

  /// streamGenerateContent(alt=sse) 응답에서 텍스트 조각과 사진 요청을 꺼낸다.
  /// 사진 요청은 답변 하나에 한 번만 (검색 횟수 절약).
  static Stream<ChatEvent> parseSse(Stream<List<int>> bytes) async* {
    var gotText = false;
    var askedPhotos = false;
    String? finishReason;
    await for (final line
        in bytes.transform(utf8.decoder).transform(const LineSplitter())) {
      if (!line.startsWith('data:')) continue;
      final data = line.substring(5).trim();
      if (data.isEmpty) continue;
      final Map<String, dynamic> chunk;
      try {
        chunk = jsonDecode(data) as Map<String, dynamic>;
      } on FormatException {
        continue;
      }
      if (chunk['error'] is Map) {
        throw GeminiException(
          'Gemini 오류: ${(chunk['error'] as Map)['message']}',
        );
      }
      final candidates = chunk['candidates'] as List?;
      if (candidates == null || candidates.isEmpty) continue;
      final candidate = candidates.first as Map<String, dynamic>;
      finishReason = candidate['finishReason'] as String? ?? finishReason;
      final parts = candidate['content']?['parts'] as List? ?? const [];
      for (final p in parts.whereType<Map<String, dynamic>>()) {
        final call = p['functionCall'];
        if (call is Map && call['name'] == 'show_outfit_photos') {
          final query = (call['args'] as Map?)?['query'];
          if (!askedPhotos && query is String && query.trim().isNotEmpty) {
            askedPhotos = true;
            gotText = true;
            yield ChatPhotoRequest(query.trim());
          }
          continue;
        }
        final text = p['text'];
        if (p['thought'] == true || text is! String || text.isEmpty) continue;
        gotText = true;
        yield ChatTextChunk(text);
      }
    }
    if (!gotText) {
      throw GeminiException(
        finishReason == 'SAFETY'
            ? '이 내용에는 답변할 수 없어요. 다르게 물어봐 주세요.'
            : '답변을 받지 못했어요. 다시 시도해 주세요.',
      );
    }
  }

  Future<_Attempt> _request(String model, String body) async {
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent',
    );
    final http.Response res;
    try {
      res = await _client
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'x-goog-api-key': _apiKey,
            },
            body: body,
          )
          .timeout(_attemptTimeout);
    } on TimeoutException {
      return _Attempt.failed('$model 응답 시간 초과', retryable: true);
    } catch (e) {
      return _Attempt.failed('Gemini 요청에 실패했습니다: $e', retryable: true);
    }

    if (res.statusCode != 200) {
      final message = _errorMessage(
        utf8.decode(res.bodyBytes, allowMalformed: true),
      );
      return _Attempt.failed(
        'Gemini 오류 (${res.statusCode}): $message',
        retryable: _retryableStatus.contains(res.statusCode),
        status: res.statusCode,
      );
    }
    return _Attempt.ok(parseJson(utf8.decode(res.bodyBytes)));
  }

  /// generateContent 응답 본문에서 코디 분석 결과를 꺼낸다.
  static OutfitAnalysis parseResponse(String responseBody) =>
      OutfitAnalysis.fromJson(parseJson(responseBody));

  /// generateContent 응답 본문에서 모델이 만든 JSON 객체를 꺼낸다.
  static Map<String, dynamic> parseJson(String responseBody) {
    final decoded = jsonDecode(responseBody) as Map<String, dynamic>;
    final candidates = decoded['candidates'] as List?;
    if (candidates == null || candidates.isEmpty) {
      final reason = decoded['promptFeedback']?['blockReason'];
      throw GeminiException(
        '분석 결과가 없습니다${reason != null ? ' ($reason)' : ''}.',
      );
    }
    final parts = candidates.first['content']?['parts'] as List? ?? const [];
    final text = parts
        .map((p) => p is Map ? p['text'] : null)
        .whereType<String>()
        .join();
    if (text.isEmpty) {
      throw GeminiException(
        '분석 결과가 비어 있습니다 (${candidates.first['finishReason']}).',
      );
    }
    try {
      return jsonDecode(text) as Map<String, dynamic>;
    } on FormatException {
      throw GeminiException('분석 결과를 해석하지 못했습니다.');
    }
  }

  static String _errorMessage(String body) {
    try {
      return (jsonDecode(body) as Map)['error']['message'] as String;
    } catch (_) {
      return body.length > 200 ? '${body.substring(0, 200)}…' : body;
    }
  }
}

class _Attempt {
  _Attempt.ok(Map<String, dynamic> this.json)
    : error = null,
      retryable = false,
      status = 200;
  _Attempt.failed(String this.error, {required this.retryable, this.status})
    : json = null;

  final Map<String, dynamic>? json;
  final String? error;
  final bool retryable;
  final int? status;
}
