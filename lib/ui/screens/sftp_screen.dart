import 'dart:async';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/db/database.dart';
import '../../core/files/file_place.dart';
import '../../core/files/transfer_queue.dart';
import '../../core/host_protocol.dart';
import '../../core/ssh/host_key_store.dart';
import '../../core/ssh/ssh_service.dart';
import '../../core/sync/team_providers.dart';
import '../state/connection_helpers.dart';
import '../state/folder_view.dart';
import '../state/nav.dart';
import '../state/providers.dart';
import '../theme/app_colors.dart';
import '../utils/host_icons.dart';
import '../widgets/file_pane.dart';
import '../widgets/kit.dart';
import '../widgets/transfers_card.dart';
import '../widgets/trust_dialog.dart';

class SftpScreen extends ConsumerStatefulWidget {
  const SftpScreen({super.key});

  @override
  ConsumerState<SftpScreen> createState() => _SftpScreenState();
}

/// The connection of one pane.
class _Side {
  Host? host;
  SSHClient? client;
  FolderView? folder;
  String? error;

  /// Why the last attempt did not trust the server.
  String? refused;

  /// Set while connecting; completing it stops the attempt.
  Completer<void>? attempt;

  bool get connecting => attempt != null;

  void reset() {
    final running = attempt;
    if (running != null && !running.isCompleted) running.complete();
    attempt = null;
    final open = client;
    client = null;
    open?.close();
    folder?.dispose();
    folder = null;
    host = null;
    error = null;
    refused = null;
  }
}

class _SftpScreenState extends ConsumerState<SftpScreen> {
  late final FolderView _local;
  final _right = _Side();
  final _left = _Side();
  final _queue = TransferQueue();
  bool _choosingLeft = false;

  /// Which pane a phone shows.
  bool _showLeft = false;

  final List<String> _errors = [];
  final Map<String, Timer> _errorTimers = {};

  /// What is open on the left: another host, or this device.
  FolderView get _leftFolder => _left.folder ?? _local;

  @override
  void initState() {
    super.initState();
    _local = FolderView(LocalPlace(), LocalPlace.startFolder())..list();
    _queue.addListener(_onQueue);
  }

  @override
  void dispose() {
    for (final timer in _errorTimers.values) {
      timer.cancel();
    }
    _queue
      ..removeListener(_onQueue)
      ..dispose();
    _right.reset();
    _left.reset();
    _local.dispose();
    super.dispose();
  }

  void _onQueue() {
    if (!mounted) return;
    ref.read(activeTransfersProvider.notifier).state = _queue.working;
    setState(() {});
  }

  void _showError(String message) {
    if (!mounted) return;
    _errorTimers[message]?.cancel();
    _errorTimers[message] = Timer(
      const Duration(seconds: 6),
      () => _dismissError(message),
    );
    if (!_errors.contains(message)) setState(() => _errors.add(message));
  }

  void _dismissError(String message) {
    _errorTimers.remove(message)?.cancel();
    if (mounted) setState(() => _errors.remove(message));
  }

  Future<void> _connect(_Side side, Host host) async {
    final attempt = Completer<void>();
    setState(() {
      _drop(side);
      side
        ..host = host
        ..attempt = attempt;
      if (side == _left) _choosingLeft = false;
    });

    // Whether this attempt still owns the pane, i.e. the screen is open and
    // nobody cancelled it or chose another host.
    bool isCurrent() => mounted && identical(side.attempt, attempt);

    SSHClient? client;
    try {
      await ref
          .read(appDatabaseProvider)
          .updateHostLastConnected(host.id, DateTime.now());
      final saved = await resolveCredentials(ref, host);
      if (!isCurrent() || !mounted) return;
      var username = saved?.username ?? '';
      var password = saved?.password;
      if (username.isEmpty) {
        final entered = await promptCredentials(context, ref, host);
        if (!isCurrent()) return;
        if (entered == null) {
          _cancel(side);
          return;
        }
        username = entered.username;
        password = entered.password;
      }
      final key = await resolveKeyMaterial(ref, saved?.keyId);
      if (!isCurrent()) return;
      final store = ref.read(hostKeyStoreProvider);
      client = await ref
          .read(sshServiceProvider)
          .connectClient(
            host: host.address,
            port: host.port,
            username: username,
            password: password,
            privateKeys: key.$1,
            passphrase: key.$2,
            onVerifyHostKey: (type, fingerprint) =>
                _verifyHostKey(side, store, host, type, fingerprint),
            cancel: attempt,
          );
      if (!isCurrent()) return client.close();

      unawaited(
        ref
            .read(sessionManagerProvider)
            .detectOs(client, host.address, host.port),
      );
      final sftp = await client.sftp();
      unawaited(_watch(side, client, sftp));
      if (!isCurrent()) return client.close();
      setState(() {
        side
          ..attempt = null
          ..client = client
          ..folder = (FolderView(RemotePlace(sftp), '/')..list());
      });
    } on SshConnectCancelled {
      if (isCurrent()) _cancel(side);
    } catch (e) {
      client?.close();
      if (!isCurrent()) return;
      setState(() {
        side
          ..attempt = null
          ..error = side.refused ?? _connectErrorText(e);
      });
    }
  }

  /// Runs when the connection ends, and tells so when nobody asked for it.
  Future<void> _watch(_Side side, SSHClient client, SftpClient sftp) async {
    try {
      await client.done;
    } catch (_) {
      // Reported below.
    }
    try {
      // dartssh2 leaves pending requests waiting forever when the connection
      // drops; closing the SFTP client fails them instead.
      await sftp.close();
    } catch (_) {
      // Already closed.
    }
    if (!mounted || !identical(side.client, client)) return;
    _showError('Disconnected from ${side.host?.name ?? 'the host'}');
    setState(() => _drop(side));
  }

  /// Ends the connection of [side], and the transfers that use it.
  void _drop(_Side side) {
    final place = side.folder?.place;
    if (place != null) {
      _queue.cancelWhere((item) => item.from == place || item.target == place);
    }
    side.reset();
  }

  void _cancel(_Side side) {
    setState(() {
      _drop(side);
      if (side == _left) _choosingLeft = true;
    });
  }

  Future<bool> _verifyHostKey(
    _Side side,
    HostKeyStore store,
    Host host,
    String type,
    String fingerprint,
  ) async {
    final address = host.address;
    try {
      final trusted = await store.isTrusted(
        address: address,
        port: host.port,
        keyType: type,
        fingerprint: fingerprint,
      );
      if (trusted) return true;
    } on HostKeyMismatchError catch (e) {
      side.refused =
          'This server looks different from the last time. It may have been '
          'installed again, or another computer pretends to be it. If you '
          'expected this, remove it under Known hosts and try again.\n\n'
          'Now: ${e.actualFingerprint}\nBefore: ${e.expectedFingerprint}';
      return false;
    }
    if (!mounted) return false;
    final settings = ref.read(settingsControllerProvider).settings;
    final accepted =
        settings.autoAcceptHostKeys ||
        await askToTrust(
          context,
          address: address,
          keyType: type,
          fingerprint: fingerprint,
        );
    if (accepted) {
      await store.trust(
        address: address,
        port: host.port,
        keyType: type,
        fingerprint: fingerprint,
      );
    }
    return accepted;
  }

  String _connectErrorText(Object e) => switch (e) {
    SSHAuthFailError() =>
      'The server refused the username, password or key. '
          'Check them in the settings of this host.',
    SSHHandshakeError() => 'The secure connection failed: ${e.message}',
    SSHHostkeyError() => 'You chose not to trust this server.',
    SSHSocketError() => 'The connection broke off: ${e.error}',
    SocketException() =>
      'The server cannot be reached: ${e.osError?.message ?? e.message}',
    TimeoutException() => 'The server did not answer in time.',
    _ => '$e',
  };

  void _send(FolderView from, List<FileItem> items) {
    final toLeft = from == _right.folder;
    final to = toLeft ? _leftFolder : _right.folder;
    if (to == null) {
      _showError('Connect to a host first.');
      return;
    }
    for (final item in items) {
      if (item.isDir) continue;
      _copy(from.place, from.pathOf(item), to, size: item.size ?? 0);
    }
  }

  /// Files from another program, dropped on or chosen for [to].
  Future<void> _addFiles(List<String> paths, FolderView to) async {
    final place = _local.place;
    for (final path in paths) {
      // Folders are not copied, and a file stays where it already is.
      if (!await FileSystemEntity.isFile(path)) continue;
      if (to == _local && p.equals(p.dirname(path), to.path)) continue;
      final size = await File(path).length();
      if (!mounted) return;
      _copy(place, path, to, size: size);
    }
  }

  void _copy(FilePlace from, String path, FolderView to, {int size = 0}) {
    final name = from.paths.basename(path);
    final folder = to.path;
    _queue.add(
      Transfer(
        name: name,
        to: 'to ${_nameOf(to)}, $folder',
        from: from,
        fromPath: path,
        target: to.place,
        targetPath: to.place.join(folder, name),
        toLeft: to != _right.folder,
        total: size,
        onDone: () {
          final shown =
              to == _local || to == _left.folder || to == _right.folder;
          if (shown && to.path == folder) to.reload();
        },
      ),
    );
  }

  String _nameOf(FolderView folder) {
    if (folder == _local) return 'this device';
    final side = folder == _left.folder ? _left : _right;
    return side.host?.name ?? 'the host';
  }

  Future<void> _chooseFiles(FolderView to) async {
    final result = await FilePicker.pickFiles(
      allowMultiple: true,
      dialogTitle: 'Choose files to upload',
    );
    final paths = [
      for (final file in result?.files ?? const <PlatformFile>[]) ?file.path,
    ];
    if (mounted) await _addFiles(paths, to);
  }

  @override
  Widget build(BuildContext context) {
    final phone = isPhone(context);
    final left = _leftPane();
    final right = _rightPane();
    return LayoutBuilder(
      builder: (context, constraints) => Stack(
        children: [
          Padding(
            padding: EdgeInsets.all(phone ? 12 : 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (phone) ...[
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: FilterChips<bool>(
                      options: [
                        (false, _right.host?.name ?? 'Host'),
                        (true, _left.host?.name ?? 'This device'),
                      ],
                      value: _showLeft,
                      onChanged: (value) => setState(() => _showLeft = value),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Expanded(child: _showLeft ? left : right),
                ] else
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: left),
                        const SizedBox(width: 12),
                        Expanded(child: right),
                      ],
                    ),
                  ),
                if (_queue.items.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: constraints.maxHeight * 0.4,
                    ),
                    child: TransfersCard(queue: _queue),
                  ),
                ],
              ],
            ),
          ),
          if (_errors.isNotEmpty)
            Positioned(
              right: 14,
              bottom: 14,
              width: constraints.maxWidth < 448
                  ? constraints.maxWidth - 28
                  : 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [for (final message in _errors) _errorBox(message)],
              ),
            ),
        ],
      ),
    );
  }

  Widget _errorBox(String message) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        boxShadow: AppColors.popShadow,
        color: AppColors.surface,
      ),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.danger),
        ),
        child: Notice(
          message,
          kind: PillKind.bad,
          trailing: ToolButton(
            icon: Icons.close,
            size: 24,
            iconSize: 16,
            tooltip: 'Close',
            color: AppColors.danger,
            onTap: () => _dismissError(message),
          ),
        ),
      ),
    ),
  );

  Widget _leftPane() {
    if (_choosingLeft) {
      return _HostPicker(
        key: const ValueKey('left'),
        sub: 'Its files open on this side',
        onConnect: (host) => _connect(_left, host),
        onClose: () => setState(() => _choosingLeft = false),
      );
    }
    if (_left.host != null && _left.folder == null) return _waiting(_left);
    final folder = _leftFolder;
    final host = _left.host;
    final send = SendAction(
      icon: Icons.arrow_forward,
      verb: host == null ? 'Upload' : 'Copy',
      label: host == null ? 'Upload' : 'Copy to the other host',
      send: (items) => _send(folder, items),
    );
    if (host != null) {
      return _hostPane(
        side: _left,
        folder: folder,
        send: send,
        actions: [
          (
            icon: Icons.computer_outlined,
            label: 'Back to this device',
            run: () => setState(() => _drop(_left)),
          ),
        ],
      );
    }
    return FilePane(
      key: ObjectKey(folder),
      folder: folder,
      tile: const IconTile(Icons.computer_outlined),
      title: 'This device',
      sub: 'Your files',
      placeName: 'this device',
      send: send,
      moreActions: [
        (
          icon: Icons.dns_outlined,
          label: 'Show files of another host here',
          run: () => setState(() => _choosingLeft = true),
        ),
      ],
      onDropped: (files) => _send(files.from, files.items),
      onDroppedFromOutside: (paths) => _addFiles(paths, folder),
      onError: _showError,
    );
  }

  Widget _rightPane() {
    if (_right.host == null) {
      return _HostPicker(
        key: const ValueKey('right'),
        sub: 'Open its files to move them here and there',
        onConnect: (host) => _connect(_right, host),
      );
    }
    final folder = _right.folder;
    if (folder == null) return _waiting(_right);
    final other = _left.folder != null;
    return _hostPane(
      side: _right,
      folder: folder,
      send: SendAction(
        icon: other ? Icons.arrow_back : Icons.file_download_outlined,
        verb: other ? 'Copy' : 'Download',
        label: other ? 'Copy to the other host' : 'Download',
        send: (items) => _send(folder, items),
      ),
      actions: [
        (
          icon: Icons.link_off,
          label: 'Disconnect',
          run: () => setState(() => _drop(_right)),
        ),
      ],
    );
  }

  Widget _hostPane({
    required _Side side,
    required FolderView folder,
    required SendAction send,
    required List<PaneAction> actions,
  }) {
    final host = side.host!;
    final groups = ref.watch(scopedGroupsProvider).valueOrNull ?? const [];
    // The system may have been found out since the pane was opened.
    final saved = ref
        .watch(scopedHostsProvider)
        .valueOrNull
        ?.where((entry) => entry.id == host.id)
        .firstOrNull;
    return FilePane(
      key: ObjectKey(folder),
      folder: folder,
      tile: IconTile(hostIcon(saved ?? host), color: hostColor(host, groups)),
      title: host.name,
      sub: hostLogin(host),
      placeName: host.name,
      send: send,
      moreActions: [
        (
          icon: Icons.upload_file,
          label: 'Upload files from this device',
          run: () => _chooseFiles(folder),
        ),
        ...actions,
      ],
      onDropped: (files) => _send(files.from, files.items),
      onDroppedFromOutside: (paths) => _addFiles(paths, folder),
      onError: _showError,
    );
  }

  /// While connecting to a host, or when that failed.
  Widget _waiting(_Side side) {
    final host = side.host!;
    if (side.error == null) {
      return FilesBox(
        child: PaneMessage(
          top: const SizedBox.square(
            dimension: 34,
            child: CircularProgressIndicator(strokeWidth: 3),
          ),
          title: 'Connecting to ${host.name}',
          actions: [
            OutlinedButton(
              onPressed: () => _cancel(side),
              child: const Text('Cancel'),
            ),
          ],
        ),
      );
    }
    return FilesBox(
      child: PaneMessage(
        top: Icon(Icons.error_outline, size: 32, color: AppColors.danger),
        title: 'Could not connect to ${host.name}',
        text: side.error,
        actions: [
          OutlinedButton(
            onPressed: () => _cancel(side),
            child: const Text('Other host'),
          ),
          FilledButton.icon(
            onPressed: () => _connect(side, host),
            icon: const Icon(Icons.refresh, size: 17),
            label: const Text('Try again'),
          ),
        ],
      ),
    );
  }
}

/// The hosts whose files can be opened in a pane.
class _HostPicker extends ConsumerStatefulWidget {
  const _HostPicker({
    super.key,
    required this.sub,
    required this.onConnect,
    this.onClose,
  });

  final String sub;
  final ValueChanged<Host> onConnect;
  final VoidCallback? onClose;

  @override
  ConsumerState<_HostPicker> createState() => _HostPickerState();
}

class _HostPickerState extends ConsumerState<_HostPicker> {
  final _search = TextEditingController();
  String? _groupId;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final all = [
      for (final host
          in ref.watch(scopedHostsProvider).valueOrNull ?? const <Host>[])
        if (HostProtocol.fromId(host.protocol) == HostProtocol.ssh) host,
    ];
    final groups =
        ref.watch(scopedGroupsProvider).valueOrNull ?? const <Group>[];
    final used = [
      for (final group in groups)
        if (all.any((host) => host.groupId == group.id)) group,
    ];
    final groupId = used.any((group) => group.id == _groupId) ? _groupId : null;
    String groupName(Host host) =>
        groups.where((group) => group.id == host.groupId).firstOrNull?.name ??
        '';
    final query = _search.text.trim().toLowerCase();
    final never = DateTime.fromMillisecondsSinceEpoch(0);
    final hosts = [
      for (final host in all)
        if ((groupId == null || host.groupId == groupId) &&
            [
              host.name,
              host.address,
              host.username,
              host.tags,
              groupName(host),
            ].any((text) => text.toLowerCase().contains(query)))
          host,
    ];
    hosts.sort((a, b) {
      final byTime = (b.lastConnected ?? never).compareTo(
        a.lastConnected ?? never,
      );
      return byTime != 0 ? byTime : a.name.compareTo(b.name);
    });

    return FilesBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PaneHead(
            tile: const IconTile(Icons.dns_outlined),
            title: 'Choose a host',
            sub: widget.sub,
            actions: [
              if (widget.onClose != null)
                ToolButton(
                  icon: Icons.close,
                  iconSize: 18,
                  tooltip: 'Back to this device',
                  onTap: widget.onClose,
                ),
            ],
          ),
          if (all.isEmpty)
            Expanded(
              child: SingleChildScrollView(
                child: EmptyPage(
                  icon: Icons.dns_outlined,
                  title: 'No hosts yet',
                  message: 'Add a host first, then open its files here.',
                  action: FilledButton(
                    onPressed: () =>
                        ref.read(appSectionProvider.notifier).state =
                            AppSection.hosts,
                    child: const Text('Go to hosts'),
                  ),
                ),
              ),
            )
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: SearchBox(
                controller: _search,
                hint: 'Search hosts',
                onChanged: (_) => setState(() {}),
              ),
            ),
            if (used.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: FilterChips<String?>(
                    options: [
                      (null, 'All'),
                      for (final group in used) (group.id, group.name),
                    ],
                    value: groupId,
                    onChanged: (id) => setState(() => _groupId = id),
                  ),
                ),
              ),
            Divider(height: 1, color: AppColors.border),
            Expanded(
              child: hosts.isEmpty
                  ? const SingleChildScrollView(child: NoResults())
                  : ListView.builder(
                      padding: EdgeInsets.zero,
                      itemCount: hosts.length,
                      itemBuilder: (context, index) => DecoratedBox(
                        position: DecorationPosition.foreground,
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(color: AppColors.border),
                          ),
                        ),
                        child: _row(
                          hosts[index],
                          groups,
                          groupName(hosts[index]),
                        ),
                      ),
                    ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _row(Host host, List<Group> groups, String group) {
    return ListRow(
      onTap: () => widget.onConnect(host),
      child: LayoutBuilder(
        builder: (context, constraints) => Row(
          children: [
            IconTile(
              hostIcon(host),
              color: hostColor(host, groups),
              small: true,
            ),
            const SizedBox(width: 13),
            Expanded(
              child: CardText(
                host.name,
                hostLogin(host),
                trailing: host.favorite
                    ? const Icon(Icons.star, size: 14, color: AppColors.star)
                    : null,
              ),
            ),
            if (constraints.maxWidth > 390)
              SizedBox(
                width: 100,
                child: Text(
                  group,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 13,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            const SizedBox(width: 12),
            OutlinedButton(
              style: smallButtonStyle(),
              onPressed: () => widget.onConnect(host),
              child: const Text('Open'),
            ),
          ],
        ),
      ),
    );
  }
}
