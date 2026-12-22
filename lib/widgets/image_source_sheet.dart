import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/outfit_analysis.dart';

/// 앨범/카메라 중 어디서 사진을 가져올지 고르는 바텀시트.
Future<ImageSource?> showImageSourceSheet(
  BuildContext context, {
  String? gallerySubtitle,
}) {
  return showModalBottomSheet<ImageSource>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('앨범에서 선택'),
            subtitle: gallerySubtitle != null ? Text(gallerySubtitle) : null,
            onTap: () => Navigator.pop(context, ImageSource.gallery),
          ),
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('카메라로 촬영'),
            onTap: () => Navigator.pop(context, ImageSource.camera),
          ),
        ],
      ),
    ),
  );
}

/// AI에 보내기 좋은 크기로 줄여서 사진을 가져올 때 쓰는 공통 옵션.
const pickMaxSize = 1280.0;
const pickQuality = 85;

Future<UploadImage> uploadImageFromFile(XFile file) async => UploadImage(
  bytes: await file.readAsBytes(),
  mimeType: file.name.toLowerCase().endsWith('.png')
      ? 'image/png'
      : 'image/jpeg',
);
