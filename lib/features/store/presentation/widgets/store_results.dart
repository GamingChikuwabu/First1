import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/widgets/action_button.dart';
import '../../../../core/widgets/heading.dart';
import '../../domain/store_link.dart';
import '../store_view_model.dart';

/// 確定店舗のメニューと外部リンクを表示する。
class StoreDetailView extends ConsumerWidget {
  /// 確定店舗の詳細欄を作成する。
  const StoreDetailView({super.key});

  /// 店舗と復元状態の変更だけを購読する。
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (store, restored) = ref.watch(
      storeProvider.select((s) => (s.store, s.restored)),
    );
    if (store == null) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Heading(store.name),
        Heading(store.dish ?? '看板メニューは未登録'),
        if (restored) const Text('直前に確認した店舗'),
        if (store.postUrl != null)
          ActionButton(
            'Instagram投稿',
            () => ref.read(storeProvider.notifier).open(StoreLink.post),
          )
        else
          const Text('投稿は未登録'),
        if (store.mapUrl != null)
          ActionButton(
            '地図',
            () => ref.read(storeProvider.notifier).open(StoreLink.map),
          )
        else
          const Text('地図は未登録'),
        ...store.attribution.map(_Credit.new),
        ActionButton(
          '現在地で再確認',
          () => ref.read(storeProvider.notifier).refresh(),
        ),
      ],
    );
  }
}

/// 店舗の選択を受け付ける候補一覧。
class StoreCandidatesView extends ConsumerWidget {
  /// 候補一覧を作成する。
  const StoreCandidatesView({required this.padding, super.key});

  /// 詳細画面と共有する余白。
  final EdgeInsets padding;

  /// 画面に入る候補を順に描画する。
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final candidates = ref.watch(storeProvider.select((s) => s.candidates));
    return ListView.builder(
      padding: padding,
      itemCount: candidates.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) return const Heading('着席中の店舗を選択');
        final row = candidates[i - 1];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ActionButton(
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

class _Credit extends StatelessWidget {
  const _Credit(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text(text, style: const TextStyle(color: Colors.white)),
  );
}
