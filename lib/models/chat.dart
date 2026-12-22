import 'outfit_analysis.dart';

enum ChatRole { user, model }

/// 채팅 메시지 한 개.
class ChatMessage {
  const ChatMessage({
    required this.role,
    required this.text,
    this.image,
    this.isError = false,
    this.photoQuery,
    this.photos = const [],
    this.photosLoading = false,
    this.photoError,
  });

  final ChatRole role;
  final String text;

  /// 사용자가 첨부한 사진.
  final UploadImage? image;

  /// 답변 대신 오류를 보여주는 메시지 (AI에게 다시 보내지 않는다).
  final bool isError;

  /// AI가 코디 사진을 보여주려고 고른 이미지 검색어.
  final String? photoQuery;

  /// 이미지 검색으로 찾은 코디 사진.
  final List<ChatPhoto> photos;
  final bool photosLoading;
  final String? photoError;

  ChatMessage copyWith({
    String? text,
    bool? isError,
    String? photoQuery,
    List<ChatPhoto>? photos,
    bool? photosLoading,
    String? photoError,
  }) => ChatMessage(
    role: role,
    text: text ?? this.text,
    image: image,
    isError: isError ?? this.isError,
    photoQuery: photoQuery ?? this.photoQuery,
    photos: photos ?? this.photos,
    photosLoading: photosLoading ?? this.photosLoading,
    photoError: photoError ?? this.photoError,
  );
}

/// 이미지 검색으로 찾은 코디 사진 한 장.
class ChatPhoto {
  const ChatPhoto({
    required this.thumbnail,
    required this.pageUrl,
    required this.title,
    required this.source,
  });

  /// 화면에 보여줄 작은 사진 (구글 썸네일 — 원본 사이트가 막아도 잘 보인다).
  final String thumbnail;

  /// 사진이 실린 페이지 (인스타그램 게시물, 무신사 스냅 등).
  final String pageUrl;
  final String title;
  final String source;
}

/// 챗봇 답변 스트림의 조각.
sealed class ChatEvent {
  const ChatEvent();
}

/// 답변 텍스트 조각.
class ChatTextChunk extends ChatEvent {
  const ChatTextChunk(this.text);
  final String text;
}

/// AI가 [query]로 코디 사진을 찾아 보여달라고 요청함.
class ChatPhotoRequest extends ChatEvent {
  const ChatPhotoRequest(this.query);
  final String query;
}
