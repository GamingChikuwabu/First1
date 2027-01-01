import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/widgets/action_button.dart';
import '../../../../core/widgets/heading.dart';
import '../../data/device_repository.dart' show LocateFailureReason;
import '../store_view_model.dart';

/// 検索の進行状況と再試行方法を案内する。
class StoreStatusView extends ConsumerWidget {
  /// [phase] に対応する案内欄を作成する。
  const StoreStatusView(this.phase, {super.key});

  /// 案内の対象となる検索段階。
  final Phase phase;

  /// 検索段階ごとの案内を縦に並べる。
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: _messages(ref),
    );
  }

  List<Widget> _messages(WidgetRef ref) {
    StoreViewModel vm() => ref.read(storeProvider.notifier);

    const update = Text('アプリの更新を確認してください');
    const clock = Text('端末の設定で日時を確認してください');
    final recheck = ActionButton('日時を再確認', () => vm().recheckClock());
    final retry = ActionButton('再試行', () => vm().refresh());

    return switch (phase) {
      Phase.loading => const [Heading('店舗を確認中')],
      Phase.denied => [
        const Heading('着席中の店舗を調べるため、正確な現在地を使用します'),
        ActionButton('位置情報を許可', () => vm().refresh(request: true)),
      ],
      Phase.appSettings => [
        const Heading('アプリの設定で正確な位置情報を許可してください'),
        ActionButton('アプリ設定を開く', () => vm().settings('app')),
      ],
      Phase.off => [
        const Heading('端末の位置情報がオフです'),
        ActionButton('位置設定を開く', () => vm().settings('location')),
      ],
      Phase.unavailable => [
        const Heading('現在地を取得できません'),
        const _LocationAdvice(),
        retry,
      ],
      Phase.saveFailed => [
        const Heading('店舗情報を保存できませんでした'),
        const Text('端末の空き容量を確認して再試行してください'),
        retry,
      ],
      Phase.empty => [const Heading('該当する店舗がありません'), retry],
      Phase.corrupt => const [Heading('台帳を読み込めません'), update],
      Phase.expired => [
        const Heading('掲載情報の有効期限が切れました'),
        update,
        clock,
        recheck,
      ],
      Phase.clock => [const Heading('端末の日時を確認してください'), clock, recheck],
      Phase.candidates || Phase.detail => const [],
    };
  }
}

class _LocationAdvice extends ConsumerWidget {
  const _LocationAdvice();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reason = ref.watch(
      storeProvider.select((s) => s.locationFailureReason),
    );
    return switch (reason) {
      null => const SizedBox.shrink(),
      LocateFailureReason.noProvider => const Text(
        '利用可能な位置情報プロバイダ（GPS・ネットワーク）が見つかりません。端末の位置情報設定を確認して再試行してください',
      ),
      LocateFailureReason.providerDisabled => const Text(
        '測位中に位置情報プロバイダが無効化されました。設定を確認して再試行してください',
      ),
      LocateFailureReason.providerError => const Text(
        '位置情報の読み取り中にエラーが発生しました。時間をおいて再試行してください',
      ),
      LocateFailureReason.timeoutNoFix => const Text(
        '3秒以内に現在地を受信できませんでした。窓際や屋外など電波の届きやすい場所で再試行してください',
      ),
      LocateFailureReason.timeoutInaccurate => const Text(
        '取得した現在地の精度が不十分なため特定できませんでした。見通しの良い場所で再試行してください',
      ),
      LocateFailureReason.timeoutStale => const Text(
        '新しい現在地を取得できませんでした（有効な時刻範囲外の位置情報のみ受信）。時間をおいて再試行してください',
      ),
      LocateFailureReason.invalidResponse => const Text(
        '端末から正しい位置情報を受け取れませんでした。再試行してください',
      ),
    };
  }
}
