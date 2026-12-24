import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/env.dart';
import '../providers/style_profile_provider.dart';
import '../models/chat.dart';
import '../models/outfit_analysis.dart';
import '../services/gemini_service.dart';
import '../services/shopping_service.dart';
import '../utils/links.dart';
import '../widgets/image_source_sheet.dart';
import '../widgets/style_profile_banner.dart';

/// 패션 스타일리스트 챗봇 (임시버튼2 탭).
class StylistChatPage extends ConsumerStatefulWidget {
  const StylistChatPage({super.key, this.gemini, this.shopping});

  final GeminiService? gemini;

  /// 코디 사진 검색 (SerpApi 구글 이미지).
  final ShoppingService? shopping;

  static const suggestions = [
    '오늘 출근룩 추천해줘',
    '소개팅에 입을 코디 알려줘',
    '비 오는 날 신발은 뭐가 좋아?',
    '키 작은 사람한테 어울리는 바지 핏은?',
    '트렌치코트 코디 사진 보여줘',
  ];

  @override
  ConsumerState<StylistChatPage> createState() => _StylistChatPageState();
}

class _StylistChatPageState extends ConsumerState<StylistChatPage> {
  late final GeminiService _gemini = widget.gemini ?? GeminiService();
  late final ShoppingService _shopping = widget.shopping ?? ShoppingService();

  /// 같은 검색어로 다시 찾지 않는다 (SerpApi 횟수 절약).
  final Map<String, List<ChatPhoto>> _photoCache = {};

  /// 새 대화를 시작하면 늘어난다. 늦게 도착한 사진 검색 결과를 버리는 데 쓴다.
  int _chatId = 0;
  final _picker = ImagePicker();
  final _input = TextEditingController();
  final _scroll = ScrollController();

  final List<ChatMessage> _messages = [];
  UploadImage? _attachment;
  StreamSubscription<ChatEvent>? _reply;
  String? _status;

  bool get _responding => _reply != null;

  @override
  void dispose() {
    _reply?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _attach() async {
    final source = await showImageSourceSheet(context);
    if (source == null) return;
    try {
      final file = await _picker.pickImage(
        source: source,
        maxWidth: pickMaxSize,
        maxHeight: pickMaxSize,
        imageQuality: pickQuality,
      );
      if (file == null) return;
      final image = await uploadImageFromFile(file);
      setState(() => _attachment = image);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('사진을 불러오지 못했습니다: $e')));
    }
  }

  void _send([String? preset]) {
    final text = (preset ?? _input.text).trim();
    final image = _attachment;
    if (_responding || (text.isEmpty && image == null)) return;

    setState(() {
      _messages.add(
        ChatMessage(
          role: ChatRole.user,
          // 사진만 보내면 무엇을 원하는지 AI가 알 수 있게 기본 질문을 붙인다.
          text: text.isEmpty ? '이 사진 속 아이템으로 코디 조언해줘' : text,
          image: image,
        ),
      );
      _messages.add(const ChatMessage(role: ChatRole.model, text: ''));
      _input.clear();
      _attachment = null;
      _status = null;
    });
    _scrollToEnd();

    final history = _messages.sublist(0, _messages.length - 1);
    final replyIndex = _messages.length - 1;
    _reply = _gemini
        .streamChat(
          history,
          profileNote: ref.read(styleProfileProvider).promptNote,
          onStatus: (s) {
            if (mounted) setState(() => _status = s);
          },
        )
        .listen(
          (event) {
            setState(() {
              _status = null;
              final reply = _messages[replyIndex];
              switch (event) {
                case ChatTextChunk(:final text):
                  _messages[replyIndex] = reply.copyWith(
                    text: reply.text + text,
                  );
                case ChatPhotoRequest(:final query):
                  _messages[replyIndex] = reply.copyWith(
                    photoQuery: query,
                    photosLoading: true,
                  );
                  _findPhotos(replyIndex, query);
              }
            });
            _scrollToEnd();
          },
          onError: (Object e) {
            setState(() {
              final partial = _messages[replyIndex].text;
              _messages[replyIndex] = _messages[replyIndex].copyWith(
                text: partial.isEmpty ? '$e' : '$partial\n\n(답변이 끊겼어요: $e)',
                isError: true,
              );
              _finishReply();
            });
          },
          onDone: () => setState(() {
            final reply = _messages[replyIndex];
            if (reply.text.isEmpty && reply.photoQuery != null) {
              _messages[replyIndex] = reply.copyWith(text: '이런 코디는 어떠세요?');
            }
            _finishReply();
          }),
        );
  }

  Future<void> _findPhotos(int index, String query) async {
    final chatId = _chatId;
    List<ChatPhoto>? photos = _photoCache[query];
    String? error;
    if (photos == null) {
      try {
        photos = await _shopping.searchImages(query);
        _photoCache[query] = photos;
      } catch (e) {
        error = _shopping.isConfigured
            ? '코디 사진을 찾지 못했어요: $e'
            : '사진 검색 키(SERPAPI_API_KEY)가 없어서 사진을 찾을 수 없어요.';
      }
    }
    if (!mounted || chatId != _chatId || index >= _messages.length) return;
    setState(() {
      _messages[index] = _messages[index].copyWith(
        photos: photos ?? const [],
        photosLoading: false,
        photoError: error,
      );
    });
    _scrollToEnd();
  }

  void _finishReply() {
    _reply = null;
    _status = null;
  }

  void _stop() {
    _reply?.cancel();
    setState(() {
      final last = _messages.last;
      if (last.role == ChatRole.model && last.text.isEmpty) {
        _messages[_messages.length - 1] = last.copyWith(
          text: '(답변을 멈췄어요)',
          isError: true,
        );
      }
      _finishReply();
    });
  }

  void _newChat() {
    _reply?.cancel();
    setState(() {
      _chatId++;
      _messages.clear();
      _attachment = null;
      _finishReply();
    });
  }

  Future<void> _open(String url) async {
    final ok = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
    if (!ok && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('링크를 열 수 없습니다.')));
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
          child: Row(
            children: [
              Icon(Icons.checkroom, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text('AI 스타일리스트', style: theme.textTheme.titleMedium),
              ),
              if (_messages.isNotEmpty)
                TextButton.icon(
                  onPressed: _newChat,
                  icon: const Icon(Icons.add_comment_outlined, size: 18),
                  label: const Text('새 대화'),
                ),
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(12, 4, 12, 4),
          child: StyleProfileBanner(),
        ),
        if (!Env.hasGeminiKey)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'GEMINI_API_KEY가 없습니다. env.json에 키를 넣고 '
              'flutter run --dart-define-from-file=env.json 으로 실행하세요.',
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        Expanded(
          child: _messages.isEmpty
              ? _EmptyState(onPick: _send)
              : ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  itemCount: _messages.length,
                  itemBuilder: (context, i) {
                    final m = _messages[i];
                    final isLast = i == _messages.length - 1;
                    return _Bubble(
                      message: m,
                      typing:
                          isLast &&
                          _responding &&
                          m.text.isEmpty &&
                          m.photoQuery == null,
                      status: isLast ? _status : null,
                      onOpen: _open,
                    );
                  },
                ),
        ),
        _InputBar(
          controller: _input,
          attachment: _attachment,
          responding: _responding,
          onAttach: _attach,
          onRemoveAttachment: () => setState(() => _attachment = null),
          onSend: _send,
          onStop: _stop,
        ),
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onPick});

  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const SizedBox(height: 24),
        Icon(Icons.forum_outlined, size: 56, color: theme.colorScheme.primary),
        const SizedBox(height: 12),
        Text(
          '무엇이든 물어보세요',
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 4),
        Text(
          '코디 고민, 상황별 옷차림, 사진 속 옷과 어울리는 아이템까지\nAI 스타일리스트가 도와드려요.',
          textAlign: TextAlign.center,
          style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 24),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final s in StylistChatPage.suggestions)
              ActionChip(label: Text(s), onPressed: () => onPick(s)),
          ],
        ),
      ],
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.message,
    required this.typing,
    required this.onOpen,
    this.status,
  });

  final ChatMessage message;
  final bool typing;
  final String? status;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isUser = message.role == ChatRole.user;
    final background = message.isError
        ? scheme.errorContainer
        : isUser
        ? scheme.primary
        : scheme.surfaceContainerHighest;
    final foreground = message.isError
        ? scheme.onErrorContainer
        : isUser
        ? scheme.onPrimary
        : scheme.onSurface;

    final bubble = Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.8,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16),
            topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(isUser ? 16 : 4),
            bottomRight: Radius.circular(isUser ? 4 : 16),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (message.image != null) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.memory(
                  message.image!.bytes,
                  height: 180,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(height: 8),
            ],
            if (typing)
              Text(
                status ?? '답변을 쓰는 중…',
                style: TextStyle(color: foreground.withValues(alpha: 0.7)),
              )
            else
              SelectableText(
                cleanMarkdown(message.text),
                style: TextStyle(color: foreground, height: 1.4),
              ),
          ],
        ),
      ),
    );
    if (message.photoQuery == null) return bubble;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        bubble,
        _PhotoStrip(message: message, onOpen: onOpen),
      ],
    );
  }
}

/// 챗봇이 보여주는 코디 사진 (가로로 넘겨 보기) + Pinterest 더 보기.
class _PhotoStrip extends StatelessWidget {
  const _PhotoStrip({required this.message, required this.onOpen});

  final ChatMessage message;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final query = message.photoQuery!;
    final muted = TextStyle(
      fontSize: 12,
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('"$query" 코디 사진', style: theme.textTheme.labelLarge),
          const SizedBox(height: 6),
          if (message.photosLoading)
            const SizedBox(
              height: 200,
              child: Center(child: CircularProgressIndicator()),
            )
          else if (message.photoError != null)
            Text(
              message.photoError!,
              style: TextStyle(color: theme.colorScheme.error),
            )
          else if (message.photos.isEmpty)
            Text('찾은 사진이 없어요.', style: muted)
          else
            SizedBox(
              height: 200,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: message.photos.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, i) {
                  final photo = message.photos[i];
                  return Semantics(
                    button: true,
                    label: '${photo.source} 코디 사진 열기',
                    child: InkWell(
                      onTap: () => onOpen(photo.pageUrl),
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox(
                        width: 140,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: Image.network(
                                  photo.thumbnail,
                                  width: 140,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => Container(
                                    color: theme
                                        .colorScheme
                                        .surfaceContainerHighest,
                                    child: const Icon(
                                      Icons.broken_image_outlined,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              photo.source,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: muted,
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          const SizedBox(height: 4),
          Row(
            children: [
              TextButton.icon(
                onPressed: () => onOpen(pinterestSearchUrl(query)),
                icon: const Icon(Icons.open_in_new, size: 16),
                label: const Text('Pinterest에서 더 보기'),
              ),
              if (!message.photosLoading && message.photos.isNotEmpty)
                Expanded(
                  child: Text(
                    '사진을 누르면 원본 게시물로 이동해요',
                    style: muted,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _InputBar extends StatelessWidget {
  const _InputBar({
    required this.controller,
    required this.attachment,
    required this.responding,
    required this.onAttach,
    required this.onRemoveAttachment,
    required this.onSend,
    required this.onStop,
  });

  final TextEditingController controller;
  final UploadImage? attachment;
  final bool responding;
  final VoidCallback onAttach;
  final VoidCallback onRemoveAttachment;
  final VoidCallback onSend;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (attachment != null)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(left: 8, bottom: 8),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.memory(
                          attachment!.bytes,
                          width: 64,
                          height: 64,
                          fit: BoxFit.cover,
                        ),
                      ),
                      Positioned(
                        right: -10,
                        top: -10,
                        child: IconButton.filledTonal(
                          tooltip: '사진 빼기',
                          iconSize: 16,
                          visualDensity: VisualDensity.compact,
                          onPressed: onRemoveAttachment,
                          icon: const Icon(Icons.close),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Row(
              children: [
                IconButton(
                  tooltip: '사진 첨부',
                  onPressed: responding ? null : onAttach,
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                ),
                Expanded(
                  child: TextField(
                    controller: controller,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => onSend(),
                    decoration: InputDecoration(
                      hintText: '스타일리스트에게 물어보기',
                      isDense: true,
                      filled: true,
                      fillColor: scheme.surfaceContainerHighest,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                responding
                    ? IconButton.filledTonal(
                        tooltip: '답변 멈추기',
                        onPressed: onStop,
                        icon: const Icon(Icons.stop),
                      )
                    : IconButton.filled(
                        tooltip: '보내기',
                        onPressed: onSend,
                        icon: const Icon(Icons.arrow_upward),
                      ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 모델이 지시를 어기고 마크다운을 쓴 경우 화면에 기호가 보이지 않게 정리한다.
String cleanMarkdown(String text) => text
    .replaceAll('**', '')
    .replaceAll(RegExp(r'^#{1,6}\s*', multiLine: true), '')
    .replaceAll(RegExp(r'^\s*[\*\-]\s+', multiLine: true), '• ');
