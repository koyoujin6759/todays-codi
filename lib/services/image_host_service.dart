import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';

import '../models/outfit_analysis.dart';

/// 인터넷에서 접근할 수 있게 잠깐 올려 둔 사진.
class HostedImage {
  const HostedImage({required this.url, required this.delete});

  final String url;

  /// 다 쓰고 나면 반드시 지운다.
  final Future<void> Function() delete;
}

/// 이미지 검색(구글 렌즈)은 공개 URL만 받으므로, 사진을 잠깐 올려 URL을 만든다.
abstract class ImageHost {
  Future<HostedImage> upload(UploadImage image);
}

/// 내 Firebase Storage(lens/{uid}/)에 올린다. storage.rules가 익명 로그인한 앱의
/// 자기 폴더에 2MB 이하 이미지만 허용한다.
class FirebaseImageHost implements ImageHost {
  @override
  Future<HostedImage> upload(UploadImage image) async {
    final auth = FirebaseAuth.instance;
    final user = auth.currentUser ?? (await auth.signInAnonymously()).user!;
    final ext = image.mimeType == 'image/png' ? 'png' : 'jpg';
    final ref = FirebaseStorage.instance.ref(
      'lens/${user.uid}/${DateTime.now().microsecondsSinceEpoch}.$ext',
    );
    await ref.putData(
      image.bytes,
      SettableMetadata(contentType: image.mimeType),
    );
    final url = await ref.getDownloadURL();
    return HostedImage(url: url, delete: ref.delete);
  }
}
