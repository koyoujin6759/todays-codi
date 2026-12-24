/// 핀터레스트 검색 결과 사진 한 장 (코디 추천 결과, 트렌드 상세).
class GalleryPhoto {
  const GalleryPhoto({
    required this.imageUrl,
    required this.thumbnailUrl,
    required this.width,
    required this.height,
    required this.pinUrl,
    this.title = '',
    this.pinner = '',
  });

  /// 736px 폭 이미지.
  final String imageUrl;

  /// 236px 폭 이미지.
  final String thumbnailUrl;
  final int width;
  final int height;

  /// 원본 핀 (출처).
  final String pinUrl;
  final String title;
  final String pinner;

  /// 가로/세로. 크기를 모르면 3:4로 본다.
  double get aspectRatio => width > 0 && height > 0 ? width / height : 3 / 4;

  /// [fromJson]과 같은 모양 (찜 목록 저장용).
  Map<String, Object> toJson() => {
    'image_url': imageUrl,
    'thumbnail_url': thumbnailUrl,
    'width': width,
    'height': height,
    'pin_url': pinUrl,
    'title': title,
    'pinner': pinner,
  };

  /// 저장해 둔 찜 사진을 되살린다. 필수 값이 없으면 null.
  static GalleryPhoto? fromJson(Map<String, dynamic> json) {
    final image = json['image_url'] as String? ?? '';
    final pin = json['pin_url'] as String? ?? '';
    if (image.isEmpty || pin.isEmpty) return null;
    return GalleryPhoto(
      imageUrl: image,
      thumbnailUrl: json['thumbnail_url'] as String? ?? image,
      width: (json['width'] as num?)?.toInt() ?? 0,
      height: (json['height'] as num?)?.toInt() ?? 0,
      pinUrl: pin,
      title: (json['title'] as String? ?? '').trim(),
      pinner: (json['pinner'] as String? ?? '').trim(),
    );
  }
}
