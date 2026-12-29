import 'package:flutter/material.dart';

import '../../core/files/file_place.dart';
import '../../core/files/transfer_queue.dart';
import '../theme/app_colors.dart';
import 'kit.dart';

/// The files that are being copied, and the ones that are finished.
class TransfersCard extends StatelessWidget {
  const TransfersCard({super.key, required this.queue});

  final TransferQueue queue;

  @override
  Widget build(BuildContext context) {
    final items = queue.items;
    final working = queue.working;
    final finished = items.length - working;
    final phone = isPhone(context);
    return FilesBox(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.fromLTRB(16, 6, 11, 6),
            decoration: BoxDecoration(
              color: AppColors.surfaceAlt,
              border: Border(bottom: BorderSide(color: AppColors.border)),
            ),
            child: Row(
              children: [
                Text(
                  'Transfers',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    working > 0
                        ? '$finished of ${items.length} finished'
                        : '${plural(items.length, 'file')}, all finished',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                if (working > 0)
                  OutlinedButton(
                    style: smallButtonStyle(),
                    onPressed: () => queue.cancelWhere((_) => true),
                    child: const Text('Cancel all'),
                  ),
                if (finished > 0 && !(phone && working > 0)) ...[
                  const SizedBox(width: 8),
                  OutlinedButton(
                    style: smallButtonStyle(),
                    onPressed: queue.clearFinished,
                    child: const Text('Clear finished'),
                  ),
                ],
              ],
            ),
          ),
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              itemCount: items.length,
              separatorBuilder: (_, _) =>
                  Divider(height: 1, color: AppColors.border),
              itemBuilder: (context, index) => phone
                  ? _phoneRow(items[index])
                  : _TransferRow(items[index], queue),
            ),
          ),
        ],
      ),
    );
  }

  Widget _phoneRow(Transfer item) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 6, 6, 9),
    child: Column(
      children: [
        Row(
          children: [
            _icon(item),
            const SizedBox(width: 9),
            Expanded(child: _names(item)),
            const SizedBox(width: 8),
            _status(item),
            ..._buttons(item, queue),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(left: 26, right: 10, top: 3),
          child: _bar(item),
        ),
      ],
    ),
  );
}

class _TransferRow extends StatelessWidget {
  const _TransferRow(this.item, this.queue);

  final Transfer item;
  final TransferQueue queue;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 52),
      padding: const EdgeInsets.fromLTRB(16, 6, 10, 6),
      child: Row(
        children: [
          _icon(item),
          const SizedBox(width: 9),
          Expanded(flex: 14, child: _names(item)),
          const SizedBox(width: 12),
          Expanded(flex: 10, child: _bar(item)),
          const SizedBox(width: 8),
          SizedBox(width: 140, child: _amount(item)),
          const SizedBox(width: 8),
          SizedBox(width: 84, child: _status(item)),
          const SizedBox(width: 8),
          SizedBox(
            width: 64,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: _buttons(item, queue),
            ),
          ),
        ],
      ),
    );
  }
}

Widget _icon(Transfer item) => Icon(
  item.toLeft ? Icons.arrow_downward : Icons.arrow_upward,
  size: 17,
  color: AppColors.textSecondary,
);

Widget _names(Transfer item) {
  final error = item.error;
  return Tooltip(
    message: error ?? item.to,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          item.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: mediumWeight,
            color: AppColors.textPrimary,
          ),
        ),
        Text(
          error ?? item.to,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12.5,
            color: error == null ? AppColors.textSecondary : AppColors.danger,
          ),
        ),
      ],
    ),
  );
}

Widget _bar(Transfer item) => ClipRRect(
  borderRadius: BorderRadius.circular(99),
  child: LinearProgressIndicator(
    value: item.share,
    minHeight: 7,
    backgroundColor: AppColors.track,
    color:
        item.state == TransferState.failed ||
            item.state == TransferState.canceled
        ? AppColors.textFaint
        : AppColors.chart,
  ),
);

Widget _amount(Transfer item) {
  final total = item.total > 0 ? formatSize(item.total) : '';
  return _small(switch (item.state) {
    TransferState.waiting || TransferState.done => total,
    TransferState.active =>
      total.isEmpty
          ? formatSize(item.sent)
          : '${formatSize(item.sent)} of $total',
    TransferState.failed || TransferState.canceled => '',
  });
}

Widget _status(Transfer item) => switch (item.state) {
  TransferState.waiting => _small('Waiting'),
  TransferState.active => _small(
    item.speed > 0 ? '${formatSize(item.speed)}/s' : 'Starting',
  ),
  TransferState.done => _small('Done', AppColors.accent),
  TransferState.failed => _small('Failed', AppColors.danger),
  TransferState.canceled => _small('Canceled'),
};

Widget _small(String text, [Color? color]) => Text(
  text,
  maxLines: 1,
  textAlign: TextAlign.right,
  style: TextStyle(
    fontSize: 12.5,
    color: color ?? AppColors.textSecondary,
    fontFeatures: const [FontFeature.tabularFigures()],
  ),
);

List<Widget> _buttons(Transfer item, TransferQueue queue) => [
  if (item.state == TransferState.failed ||
      item.state == TransferState.canceled)
    ToolButton(
      icon: Icons.refresh,
      tooltip: 'Try again',
      onTap: () => queue.retry(item),
    ),
  item.isWorking
      ? ToolButton(
          icon: Icons.close,
          tooltip: 'Cancel',
          onTap: () => queue.cancel(item),
        )
      : ToolButton(
          icon: Icons.close,
          tooltip: 'Remove from the list',
          onTap: () => queue.remove(item),
        ),
];

/// The box around a pane or the transfers. [drop] shows that files can be let
/// go here.
class FilesBox extends StatelessWidget {
  const FilesBox({super.key, required this.child, this.drop = false});

  final Widget child;
  final bool drop;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: drop ? AppColors.hi : AppColors.border,
          width: drop ? 2 : 1,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Material(
          color: AppColors.card,
          child: OnCard(child: child),
        ),
      ),
    );
  }
}
