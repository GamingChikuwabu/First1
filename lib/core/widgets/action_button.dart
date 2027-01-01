import 'package:material_ui/material_ui.dart';

/// 文字で操作を示す枠付きボタン。
class ActionButton extends StatelessWidget {
  /// [text] の押下を [action] に通知する。
  const ActionButton(this.text, this.action, {super.key});

  /// 表示する文字列。
  final String text;

  /// 押下時に通知する操作。
  final VoidCallback action;

  /// ラベルを枠内に表示する。
  @override
  Widget build(BuildContext context) =>
      OutlinedButton(onPressed: action, child: Text(text));
}
