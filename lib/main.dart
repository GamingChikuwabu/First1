import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/theme/app_theme.dart';
import 'features/store/presentation/store_screen.dart';

/// 店舗検索に必要な Provider のスコープを作成して起動する。
void main() => runApp(const ProviderScope(child: MainApp()));

/// アプリのテーマと初期画面を設定する。
class MainApp extends StatelessWidget {
  /// ルート Widget を作成する。
  const MainApp({super.key});

  /// [StoreScreen] をホームに設定する。
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: appTheme,
    home: const StoreScreen(),
  );
}
