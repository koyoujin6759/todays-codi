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
}
