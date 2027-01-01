import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/device_repository.dart' show LocateFailureReason;
import '../domain/store_link.dart';
import 'store_view_model.dart';
import '../../../core/utils/acceptance_timing.dart';

/// アプリのライフサイクルに合わせて店舗検索を開始・停止する画面。
class StoreScreen extends ConsumerStatefulWidget {
  /// 店舗検索の画面を作成する。
  const StoreScreen({super.key});

  /// 端末のライフサイクルを監視する状態を作成する。
  @override
  ConsumerState<StoreScreen> createState() => _StoreScreenState();
}

class _StoreScreenState extends ConsumerState<StoreScreen>
    with WidgetsBindingObserver {
  StoreViewModel get vm => ref.read(storeProvider.notifier);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    scheduleMicrotask(() {
      if (mounted) unawaited(vm.refresh());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        vm.resume();
      case AppLifecycleState.hidden ||
          AppLifecycleState.paused ||
          AppLifecycleState.detached:
        vm.background(detached: state == AppLifecycleState.detached);
      case AppLifecycleState.inactive:
        break;
    }
  }

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: SafeArea(child: _MeasuredStoreBody()));
}

const _padding = EdgeInsets.all(20);

class _MeasuredStoreBody extends ConsumerWidget {
  const _MeasuredStoreBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rendering = startMeasurement();
    if (rendering != null) {
      ref.watch(storeProvider);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => finishMeasurement('frame', rendering),
      );
    }
    return const _StoreBody();
  }
}

class _StoreBody extends ConsumerWidget {
  const _StoreBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phase = ref.watch(storeProvider.select((s) => s.phase));
    if (phase == Phase.candidates) return const _StoreCandidatesView();
    return ListView(
      padding: _padding,
      children: [
        if (phase == Phase.detail)
          const _StoreDetailView()
        else
          _StoreStatusView(phase),
        const _Notice(),
      ],
    );
  }
}

class _StoreDetailView extends ConsumerWidget {
  const _StoreDetailView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (store, restored) = ref.watch(
      storeProvider.select((s) => (s.store, s.restored)),
    );
    if (store == null) return const SizedBox.shrink();
    final vm = ref.read(storeProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Heading(store.name),
        _Heading(store.dish ?? '看板メニューは未登録'),
        if (restored) const Text('直前に確認した店舗'),
        if (store.postUrl != null)
          _ActionButton('Instagram投稿', () => vm.open(StoreLink.post))
        else
          const Text('投稿は未登録'),
        if (store.mapUrl != null)
          _ActionButton('地図', () => vm.open(StoreLink.map))
        else
          const Text('地図は未登録'),
        ...store.attribution.map(_Credit.new),
        _ActionButton('現在地で再確認', vm.refresh),
      ],
    );
  }
}

class _StoreCandidatesView extends ConsumerWidget {
  const _StoreCandidatesView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final candidates = ref.watch(storeProvider.select((s) => s.candidates));
    return ListView.builder(
      padding: _padding,
      itemCount: candidates.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) return const _Heading('着席中の店舗を選択');
        final row = candidates[i - 1];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ActionButton(
              '${row.name}　${row.floor}\n${row.buildingId}',
              () => ref.read(storeProvider.notifier).select(row.id),
            ),
            ...row.attribution.map(_Credit.new),
          ],
        );
      },
    );
  }
}

class _StoreStatusView extends ConsumerWidget {
  const _StoreStatusView(this.phase);
  final Phase phase;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vm = ref.read(storeProvider.notifier);
    const update = Text('アプリの更新を確認してください');
    const clock = Text('端末の設定で日時を確認してください');
    final recheck = _ActionButton('日時を再確認', vm.recheckClock);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: switch (phase) {
        Phase.loading => const [_Heading('店舗を確認中')],
        Phase.denied => [
          const _Heading('着席中の店舗を調べるため、正確な現在地を使用します'),
          _ActionButton('位置情報を許可', () => vm.refresh(request: true)),
        ],
        Phase.appSettings => [
          const _Heading('アプリの設定で正確な位置情報を許可してください'),
          _ActionButton('アプリ設定を開く', () => vm.settings('app')),
        ],
        Phase.off => [
          const _Heading('端末の位置情報がオフです'),
          _ActionButton('位置設定を開く', () => vm.settings('location')),
        ],
        Phase.unavailable => [
          const _Heading('現在地を取得できません'),
          const _LocationAdvice(),
          _ActionButton('再試行', vm.refresh),
        ],
        Phase.saveFailed => [
          const _Heading('店舗情報を保存できませんでした'),
          const Text('端末の空き容量を確認して再試行してください'),
          _ActionButton('再試行', vm.refresh),
        ],
        Phase.empty => [
          const _Heading('該当する店舗がありません'),
          _ActionButton('再試行', vm.refresh),
        ],
        Phase.corrupt => const [_Heading('台帳を読み込めません'), update],
        Phase.expired => [
          const _Heading('掲載情報の有効期限が切れました'),
          update,
          clock,
          recheck,
        ],
        Phase.clock => [const _Heading('端末の日時を確認してください'), clock, recheck],
        Phase.candidates || Phase.detail => const [],
      },
    );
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

class _Notice extends ConsumerWidget {
  const _Notice();

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      switch (ref.watch(storeProvider.select((s) => s.notice))) {
        StoreNotice.noHandler => const Text('開けるアプリがありません'),
        StoreNotice.blocked => const Text('端末の設定で開けません'),
        StoreNotice.invalidLink => const Text('リンク情報が無効です'),
        StoreNotice.openSettingsManually => const Text('端末の設定から変更してください'),
        null => const SizedBox.shrink(),
      };
}

class _ActionButton extends StatelessWidget {
  const _ActionButton(this.text, this.action);
  final String text;
  final VoidCallback action;
  @override
  Widget build(BuildContext context) =>
      OutlinedButton(onPressed: action, child: Text(text));
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;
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

class _Credit extends StatelessWidget {
  const _Credit(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text(text, style: const TextStyle(color: Colors.white)),
  );
}
