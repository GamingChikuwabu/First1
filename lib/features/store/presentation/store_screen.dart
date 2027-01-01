import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/acceptance_timing.dart';
import 'store_view_model.dart';
import 'widgets/store_results.dart';
import 'widgets/store_status_view.dart';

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
      // 受入試験では案内だけが変わるフレームも計測対象に含める。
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
    if (phase == Phase.candidates) {
      return const StoreCandidatesView(padding: _padding);
    }

    return ListView(
      padding: _padding,
      children: [
        if (phase == Phase.detail)
          const StoreDetailView()
        else
          StoreStatusView(phase),
        const _Notice(),
      ],
    );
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
