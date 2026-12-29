import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../core/files/file_place.dart';
import '../state/folder_view.dart';
import '../state/nav.dart';
import '../theme/app_colors.dart';
import '../utils/context_menu.dart';
import '../utils/double_click.dart';
import '../utils/formats.dart';
import 'kit.dart';
import 'text_prompt_dialog.dart';
import 'transfers_card.dart';

/// Files on their way to the other pane.
class DraggedFiles {
  const DraggedFiles(this.from, this.items);

  final FolderView from;
  final List<FileItem> items;
}

/// How files go from this pane to the other one.
class SendAction {
  const SendAction({
    required this.icon,
    required this.verb,
    required this.label,
    required this.send,
  });

  final IconData icon;
  final String verb;
  final String label;
  final ValueChanged<List<FileItem>> send;
}

typedef PaneAction = ({IconData icon, String label, VoidCallback run});

/// The top of a pane: whose files these are, and buttons.
class PaneHead extends StatelessWidget {
  const PaneHead({
    super.key,
    required this.tile,
    required this.title,
    this.sub,
    this.actions = const [],
  });

  final Widget tile;
  final String title;
  final String? sub;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.fromLTRB(13, 10, 10, 10),
      decoration: BoxDecoration(
        color: AppColors.surfaceAlt,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          tile,
          const SizedBox(width: 12),
          Expanded(child: CardText(title, sub)),
          for (final action in actions) ...[const SizedBox(width: 2), action],
        ],
      ),
    );
  }
}

/// A message in the middle of a pane.
class PaneMessage extends StatelessWidget {
  const PaneMessage({
    super.key,
    required this.top,
    this.title,
    this.text,
    this.actions = const [],
  });

  final Widget top;
  final String? title;
  final String? text;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            top,
            if (title != null) ...[
              const SizedBox(height: 14),
              Text(
                title!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.2,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
            if (text != null) ...[
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: SelectableText(
                  text!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: actions,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One side of the files page: a folder with everything that can be done in
/// it.
class FilePane extends StatefulWidget {
  const FilePane({
    super.key,
    required this.folder,
    required this.tile,
    required this.title,
    required this.placeName,
    required this.send,
    required this.moreActions,
    required this.onDropped,
    required this.onDroppedFromOutside,
    required this.onError,
    this.sub,
  });

  final FolderView folder;
  final Widget tile;
  final String title;
  final String? sub;

  /// As part of a sentence: "this device".
  final String placeName;
  final SendAction send;
  final List<PaneAction> moreActions;
  final ValueChanged<DraggedFiles> onDropped;

  /// Gets the paths of files dragged in from another program.
  final ValueChanged<List<String>> onDroppedFromOutside;
  final ValueChanged<String> onError;

  @override
  State<FilePane> createState() => _FilePaneState();
}

class _FilePaneState extends State<FilePane> {
  final _doubleClick = DoubleClick();
  bool _dragOver = false;

  FolderView get _folder => widget.folder;

  Future<String?> _ask(
    String title,
    String label,
    String action, [
    String initial = '',
  ]) async {
    final text = await showTextPrompt(
      context,
      title: title,
      label: label,
      initial: initial,
      confirmLabel: action,
    );
    final trimmed = text?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  Future<void> _change(String what, Future<void> Function() change) async {
    try {
      await change();
    } catch (e) {
      widget.onError('Could not $what: ${fileErrorText(e)}');
    }
    _folder.reload();
  }

  Future<void> _newFolder() async {
    final folder = _folder.path;
    final name = await _ask('New folder', 'Name', 'Create');
    if (name == null) return;
    await _change(
      'create the folder',
      () => _folder.place.makeFolder(_folder.place.join(folder, name)),
    );
  }

  Future<void> _goTo() async {
    final input = await _ask('Go to a folder', 'Path', 'Open', _folder.path);
    if (input == null) return;
    try {
      _folder.go(await _folder.place.resolve(_folder.path, input));
    } catch (e) {
      widget.onError('Could not open $input: ${fileErrorText(e)}');
    }
  }

  Future<void> _rename(FileItem item) async {
    final from = _folder.pathOf(item);
    final folder = _folder.path;
    final name = await _ask('Rename', 'New name', 'Rename', item.name);
    if (name == null || name == item.name) return;
    await _change(
      'rename ${item.name}',
      () => _folder.place.rename(from, _folder.place.join(folder, name)),
    );
  }

  Future<void> _delete(FileItem item) async {
    final path = _folder.pathOf(item);
    final confirmed = await confirmDanger(
      context,
      title: item.isDir ? 'Delete folder?' : 'Delete file?',
      message:
          'Delete "${item.name}" from ${widget.placeName}? '
          'This cannot be undone.',
    );
    if (!confirmed) return;
    await _change(
      'delete ${item.name}',
      () => _folder.place.delete(path, isDir: item.isDir),
    );
  }

  Future<void> _permissions(RemotePlace place, FileItem item) async {
    final path = _folder.pathOf(item);
    final text = await showTextPrompt(
      context,
      title: 'Permissions of ${item.name}',
      label: 'Permissions',
      helper:
          '644: everyone can read, only the owner can change. '
          '755: everyone can also run it.',
      initial: (item.mode ?? 420).toRadixString(8),
      confirmLabel: 'Save',
      keyboardType: TextInputType.number,
    );
    if (text == null) return;
    if (!RegExp(r'^[0-7]{3,4}$').hasMatch(text.trim())) {
      widget.onError('Permissions are 3 or 4 digits from 0 to 7, like 644.');
      return;
    }
    await _change(
      'change the permissions',
      () => place.setMode(path, int.parse(text.trim(), radix: 8)),
    );
  }

  void _sendPicked() {
    final files = _folder.pickedFiles;
    _folder.clearPicked();
    widget.send.send(files);
  }

  Future<void> _showMenu(
    Offset position,
    List<List<PaneAction>> groups, [
    PaneAction? danger,
  ]) async {
    final run = await showContextMenuAt<VoidCallback>(
      context: context,
      globalPosition: position,
      items: [
        for (final (index, group)
            in groups.where((g) => g.isNotEmpty).indexed) ...[
          if (index > 0) const PopupMenuDivider(),
          for (final action in group)
            AppMenuItem(
              value: action.run,
              icon: action.icon,
              label: action.label,
            ),
        ],
        if (danger != null) ...[
          const PopupMenuDivider(),
          AppMenuItem(
            value: danger.run,
            icon: danger.icon,
            label: danger.label,
            danger: true,
          ),
        ],
      ],
    );
    if (run != null && mounted) run();
  }

  void _paneMenu(Offset position) => _showMenu(position, [
    [
      (
        icon: Icons.create_new_folder_outlined,
        label: 'New folder',
        run: _newFolder,
      ),
      (icon: Icons.folder_open_outlined, label: 'Go to a folder', run: _goTo),
      (icon: Icons.refresh, label: 'Refresh', run: _folder.list),
    ],
    widget.moreActions,
  ]);

  void _itemMenu(FileItem item, Offset position) {
    final place = _folder.place;
    _showMenu(
      position,
      [
        [
          if (item.isDir)
            (
              icon: Icons.folder_open_outlined,
              label: 'Open',
              run: () => _folder.open(item),
            )
          else
            (
              icon: widget.send.icon,
              label: widget.send.label,
              run: () => widget.send.send([item]),
            ),
          (
            icon: Icons.drive_file_rename_outline,
            label: 'Rename',
            run: () => _rename(item),
          ),
          if (place is RemotePlace)
            (
              icon: Icons.lock_outline,
              label: 'Permissions',
              run: () => _permissions(place, item),
            ),
          (
            icon: Icons.copy_outlined,
            label: 'Copy path',
            run: () => copyText(context, _folder.pathOf(item), 'Path copied'),
          ),
        ],
      ],
      (icon: Icons.delete_outline, label: 'Delete', run: () => _delete(item)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DropTarget(
      onDragEntered: (_) => setState(() => _dragOver = true),
      onDragExited: (_) => setState(() => _dragOver = false),
      onDragDone: (details) {
        setState(() => _dragOver = false);
        widget.onDroppedFromOutside([
          for (final file in details.files) file.path,
        ]);
      },
      child: DragTarget<DraggedFiles>(
        onWillAcceptWithDetails: (details) => details.data.from != _folder,
        onAcceptWithDetails: (details) => widget.onDropped(details.data),
        builder: (context, dragged, _) => FilesBox(
          drop: _dragOver || dragged.isNotEmpty,
          child: ListenableBuilder(
            listenable: _folder,
            builder: (context, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PaneHead(
                  tile: widget.tile,
                  title: widget.title,
                  sub: widget.sub,
                  actions: [
                    ToolButton(
                      icon: Icons.arrow_upward,
                      tooltip: 'Up one folder',
                      onTap: _folder.atRoot ? null : _folder.up,
                    ),
                    ToolButton(
                      icon: Icons.create_new_folder_outlined,
                      iconSize: 18,
                      tooltip: 'New folder',
                      onTap: _newFolder,
                    ),
                    ToolButton(
                      icon: Icons.refresh,
                      iconSize: 18,
                      tooltip: 'Refresh',
                      onTap: _folder.list,
                    ),
                    MoreButton(
                      tooltip: 'More for ${widget.title}',
                      onOpen: _paneMenu,
                    ),
                  ],
                ),
                _Crumbs(folder: _folder, onEdit: _goTo),
                Expanded(child: _content()),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _content() {
    final error = _folder.error;
    if (error != null) {
      return PaneMessage(
        top: Icon(Icons.error_outline, size: 30, color: AppColors.danger),
        text: error,
        actions: [
          OutlinedButton(
            onPressed: _folder.list,
            child: const Text('Try again'),
          ),
        ],
      );
    }
    final items = _folder.items;
    if (_folder.loading && items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final showTime = constraints.maxWidth > 470;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _head(showTime),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onSecondaryTapDown: (details) =>
                    _paneMenu(details.globalPosition),
                child: items.isEmpty
                    ? Center(
                        child: Text(
                          'This folder is empty',
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                      )
                    : ListView.builder(
                        controller: _folder.scroll,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        itemCount: items.length,
                        itemExtent: isPhone(context) ? 44 : 36,
                        itemBuilder: (context, index) =>
                            _row(items[index], showTime),
                      ),
              ),
            ),
            _foot(),
          ],
        );
      },
    );
  }

  Widget _head(bool showTime) {
    final files = _folder.files.length;
    final picked = _folder.picked.length;
    final style = TextStyle(fontSize: 12.5, color: AppColors.textSecondary);
    return Container(
      height: 34,
      margin: const EdgeInsets.symmetric(horizontal: 8),
      padding: const EdgeInsets.only(left: 6),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 30,
            child: _Tick(
              label: 'Select all files',
              tristate: true,
              value: picked == 0
                  ? false
                  : picked == files
                  ? true
                  : null,
              onChanged: files == 0
                  ? null
                  : () => _folder.pickAll(picked < files),
            ),
          ),
          Expanded(child: Text('Name', style: style)),
          SizedBox(
            width: 76,
            child: Text('Size', textAlign: TextAlign.right, style: style),
          ),
          if (showTime)
            SizedBox(
              width: 96,
              child: Text('Changed', textAlign: TextAlign.right, style: style),
            ),
          const SizedBox(width: 66),
        ],
      ),
    );
  }

  /// On a computer a click picks and a double click opens the folder or sends
  /// the file. On a phone a tap opens the folder or ticks the file.
  void _tap(FileItem item) {
    if (!isDesktop) {
      return item.isDir ? _folder.open(item) : _folder.toggle(item);
    }
    if (ctrlHeld && !item.isDir) return _folder.toggle(item);
    if (enterHeld || _doubleClick.isSecond(item.name)) {
      return item.isDir ? _folder.open(item) : widget.send.send([item]);
    }
    _folder.pickOnly(item);
  }

  Widget _row(FileItem item, bool showTime) {
    final row = _FileRow(
      key: ValueKey(item.name),
      item: item,
      picked: item.isDir
          ? _folder.pickedFolder == item.name
          : _folder.picked.contains(item.name),
      showTime: showTime,
      send: widget.send,
      onTap: () => _tap(item),
      onToggle: () => _folder.toggle(item),
      onMenu: (position) => _itemMenu(item, position),
    );
    if (item.isDir || isPhone(context)) return row;
    // Dragging a ticked file takes all ticked files along.
    final dragged = _folder.picked.contains(item.name)
        ? _folder.pickedFiles
        : [item];
    final data = DraggedFiles(_folder, dragged);
    final feedback = _DragLabel(dragged);
    final faded = Opacity(opacity: 0.5, child: row);
    if (_isTouch) {
      return LongPressDraggable<DraggedFiles>(
        data: data,
        dragAnchorStrategy: pointerDragAnchorStrategy,
        feedback: feedback,
        childWhenDragging: faded,
        child: row,
      );
    }
    return Draggable<DraggedFiles>(
      data: data,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: feedback,
      childWhenDragging: faded,
      child: row,
    );
  }

  Widget _foot() {
    final picked = _folder.pickedFiles;
    final size = picked.fold(0, (sum, item) => sum + (item.size ?? 0));
    return Container(
      height: 50,
      padding: const EdgeInsets.fromLTRB(16, 0, 11, 0),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              picked.isEmpty
                  ? _folder.pickedFolder ?? plural(_folder.items.length, 'item')
                  : '${picked.length} selected, ${formatSize(size)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13.5, color: AppColors.textSecondary),
            ),
          ),
          FilledButton.icon(
            style: smallButtonStyle(),
            onPressed: picked.isEmpty ? null : _sendPicked,
            icon: Icon(widget.send.icon, size: 16),
            label: Text(widget.send.verb),
          ),
        ],
      ),
    );
  }
}

bool get _isTouch =>
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS;

class _Crumbs extends StatelessWidget {
  const _Crumbs({required this.folder, required this.onEdit});

  final FolderView folder;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final crumbs = folder.place.crumbs(folder.path);
    return SizedBox(
      height: 42,
      // Reversed, so a long path shows its end.
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          reverse: true,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth - 24),
            child: Row(
              children: [
                for (final (index, crumb) in crumbs.indexed) ...[
                  if (index > 0)
                    Icon(
                      Icons.chevron_right,
                      size: 14,
                      color: AppColors.textFaint,
                    ),
                  _crumb(crumb, index, index == crumbs.length - 1),
                ],
                ToolButton(
                  icon: Icons.edit_outlined,
                  iconSize: 15,
                  size: 28,
                  tooltip: 'Type a path',
                  onTap: onEdit,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _crumb(String name, int index, bool last) {
    return InkWell(
      onTap: () => folder.go(folder.place.crumbPath(folder.path, index)),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        child: Text(
          name,
          style: TextStyle(
            fontSize: 13.5,
            height: 1.35,
            fontWeight: last ? FontWeight.w600 : FontWeight.w400,
            color: last ? AppColors.textPrimary : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _Tick extends StatelessWidget {
  const _Tick({
    required this.label,
    required this.value,
    required this.onChanged,
    this.tristate = false,
  });

  final String label;
  final bool? value;
  final bool tristate;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: SizedBox.square(
        dimension: 22,
        child: Checkbox(
          semanticLabel: label,
          tristate: tristate,
          value: value,
          onChanged: onChanged == null ? null : (_) => onChanged!(),
        ),
      ),
    );
  }
}

class _FileRow extends StatefulWidget {
  const _FileRow({
    super.key,
    required this.item,
    required this.picked,
    required this.showTime,
    required this.send,
    required this.onTap,
    required this.onToggle,
    required this.onMenu,
  });

  final FileItem item;
  final bool picked;
  final bool showTime;
  final SendAction send;
  final VoidCallback onTap;
  final VoidCallback onToggle;
  final ValueChanged<Offset> onMenu;

  @override
  State<_FileRow> createState() => _FileRowState();
}

class _FileRowState extends State<_FileRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final changed = item.changed;
    final small = TextStyle(
      fontSize: 12.5,
      color: AppColors.textSecondary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: InkWell(
        onTap: widget.onTap,
        onSecondaryTapDown: (details) => widget.onMenu(details.globalPosition),
        borderRadius: BorderRadius.circular(10),
        hoverColor: Colors.transparent,
        child: Ink(
          padding: const EdgeInsets.only(left: 6),
          decoration: BoxDecoration(
            color: widget.picked
                ? AppColors.picked
                : _hovered
                ? AppColors.surfaceAlt
                : null,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 30,
                child: item.isDir
                    ? null
                    : _Tick(
                        label: 'Select ${item.name}',
                        value: widget.picked,
                        onChanged: widget.onToggle,
                      ),
              ),
              SizedBox(
                width: 26,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Icon(
                    item.isDir ? Icons.folder : fileIcon(item.name),
                    size: 18,
                    color: item.isDir
                        ? AppColors.folder
                        : AppColors.textSecondary,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              SizedBox(
                width: 76,
                child: Text(
                  item.isDir ? '' : formatSize(item.size),
                  maxLines: 1,
                  textAlign: TextAlign.right,
                  style: small,
                ),
              ),
              if (widget.showTime)
                SizedBox(
                  width: 96,
                  child: changed == null
                      ? null
                      : Tooltip(
                          message: formatMinute(changed),
                          child: Text(
                            timeAgo(changed),
                            maxLines: 1,
                            textAlign: TextAlign.right,
                            style: small,
                          ),
                        ),
                ),
              SizedBox(
                width: 66,
                child: _hovered || _isTouch || isPhone(context)
                    ? Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          if (!item.isDir)
                            ToolButton(
                              icon: widget.send.icon,
                              iconSize: 16,
                              tooltip: widget.send.label,
                              onTap: () => widget.send.send([item]),
                            ),
                          MoreButton(
                            tooltip: 'More for ${item.name}',
                            onOpen: widget.onMenu,
                          ),
                        ],
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DragLabel extends StatelessWidget {
  const _DragLabel(this.items);

  final List<FileItem> items;

  @override
  Widget build(BuildContext context) {
    final one = items.length == 1;
    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.borderStrong),
          boxShadow: AppColors.popShadow,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              one ? fileIcon(items.first.name) : Icons.file_copy_outlined,
              size: 17,
              color: AppColors.textSecondary,
            ),
            const SizedBox(width: 9),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 240),
              child: Text(
                one ? items.first.name : plural(items.length, 'file'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

IconData fileIcon(String name) => switch (p.extension(name).toLowerCase()) {
  '.sh' || '.bash' || '.ps1' || '.bat' => Icons.terminal,
  '.zip' ||
  '.tar' ||
  '.gz' ||
  '.bz2' ||
  '.xz' ||
  '.7z' => Icons.archive_outlined,
  '.png' ||
  '.jpg' ||
  '.jpeg' ||
  '.gif' ||
  '.svg' ||
  '.webp' => Icons.image_outlined,
  '.md' || '.txt' || '.log' => Icons.description_outlined,
  _ => Icons.insert_drive_file_outlined,
};
