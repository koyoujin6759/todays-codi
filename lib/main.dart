import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'firebase_options.dart';
import 'providers/favorites_provider.dart';
import 'screens/main_shell.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 가격 비교의 이미지 검색용 임시 업로드(Firebase Storage)에 쓴다.
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  // 찜 목록을 첫 화면부터 바로 읽을 수 있게 기기 저장소를 미리 연다.
  final prefs = await SharedPreferences.getInstance();
  runApp(
    ProviderScope(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      child: const ToyApp(),
    ),
  );
}

class ToyApp extends StatelessWidget {
  const ToyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Toy',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: const MainShell(),
    );
  }
}
