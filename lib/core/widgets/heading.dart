import 'package:material_ui/material_ui.dart';

/// ダークテーマ用の見出し。
class Heading extends StatelessWidget {
  /// [text] を見出しにする。
  const Heading(this.text, {super.key});

  /// 表示する文字列。
  final String text;

  /// 見出しを白の太字で表示する。
  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      color: Colors.white,
      fontSize: 26,
      fontWeight: FontWeight.bold,
    ),
  );
}
