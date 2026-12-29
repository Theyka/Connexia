import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/crypto/vault.dart';
import '../../core/db/database.dart';
import '../../core/host_protocol.dart';
import '../../core/sync/team_controller.dart';
import '../state/connection_helpers.dart';
import '../state/providers.dart';
import '../theme/app_colors.dart';
import '../utils/host_icons.dart';
import 'color_tile.dart';
import 'key_select_field.dart';
import 'kit.dart';
import 'select_field.dart';
import 'side_panel.dart';

const _protocolOptions = [
  SelectOption('ssh', 'SSH'),
  SelectOption('telnet', 'Telnet'),
  SelectOption('rdp', 'Remote desktop (RDP)'),
  SelectOption('vnc', 'VNC'),
];

const _authOptions = <(String, String, IconData?)>[
  ('password', 'Password', Icons.lock_outline),
  ('key', 'Key', Icons.vpn_key_outlined),
];

const _gap = SizedBox(height: 12);

/// Whether hosts in [group] can sign in with what is saved in the group.
bool groupHasSignIn(Group? group) =>
    group != null &&
    ((group.username ?? '').isNotEmpty ||
        group.keyId != null ||
        group.encryptedPassword != null);

/// Whether a saved password is more than an encrypted empty text, which hosts
/// made without a password have.
Future<bool> _hasPassword(Vault vault, String? encrypted) async {
  if (encrypted == null) return false;
  try {
    return (await vault.decrypt(encrypted)).isNotEmpty;
  } catch (_) {
    return false;
  }
}

/// The form for one host. Changes to an existing host save on their own, a new
/// one waits for the button.
class HostPanel extends ConsumerStatefulWidget {
  const HostPanel({
    super.key,
    this.host,
    required this.groups,
    required this.identities,
    this.initialGroupId,
    required this.onClose,
    this.onDelete,
  });

  final Host? host;
  final List<Group> groups;
  final List<Identity> identities;
  final String? initialGroupId;
  final VoidCallback onClose;
  final Future<void> Function()? onDelete;

  @override
  ConsumerState<HostPanel> createState() => _HostPanelState();
}

class _HostPanelState extends ConsumerState<HostPanel> {
  late final Host? _host = widget.host;
  late final String _id = _host?.id ?? const Uuid().v4();

  // Still needed when the panel closes with something left to save.
  late final AppDatabase _db = ref.read(appDatabaseProvider);
  late final Vault _vault = ref.read(vaultProvider);

  /// Where a new host goes. Fixed, so that switching the workspace while the
  /// form is open doesn't move it.
  late final String? _workspaceId = ref.read(activeWorkspaceIdProvider);

  /// The encrypted password the host had when the form was opened.
  late final String? _savedPassword = _host?.encryptedPassword;

  late final _name = TextEditingController(text: _host?.name);
  late final _address = TextEditingController(text: _host?.address);
  late final _port = TextEditingController(
    text: '${_host?.port ?? _protocol.defaultPort}',
  );
  late final _username = TextEditingController(text: _host?.username);
  final _password = TextEditingController();
  late final _tags = TextEditingController(text: _host?.tags);
  late final _domain = TextEditingController(text: _host?.domain);
  late final _notes = TextEditingController(text: _host?.notes);

  late HostProtocol _protocol = HostProtocol.fromId(_host?.protocol);
  late bool _protocolPicked = _editing;
  late String? _groupId = _host?.groupId ?? widget.initialGroupId;

  /// Whether the host has a sign-in of its own instead of the one of the group.
  late bool _ownSignIn;
  late String _authType;
  late String? _keyId = _host?.keyId;
  late int? _color = _host?.color;
  bool _savePassword = true;
  bool _hasSavedPassword = false;

  String? _addressError;
  Timer? _saveTimer;
  bool _saving = false;
  bool _saved = false;

  bool get _editing => _host != null;

  Group? get _group =>
      widget.groups.where((group) => group.id == _groupId).firstOrNull;

  List<TextEditingController> get _controllers => [
    _name,
    _address,
    _port,
    _username,
    _password,
    _tags,
    _domain,
    _notes,
  ];

  @override
  void initState() {
    super.initState();
    final authType = _host?.authType ?? 'password';
    _authType = authType.isEmpty ? 'password' : authType;
    _ownSignIn = _editing ? authType.isNotEmpty : !groupHasSignIn(_group);
    if (!_editing) _useGroupDefaults();
    // Read now: they must not be created while the panel closes.
    _db;
    _vault;
    _workspaceId;
    for (final controller in _controllers) {
      controller.addListener(_changed);
    }
    _hasPassword(_vault, _savedPassword).then((value) {
      if (mounted && value) setState(() => _hasSavedPassword = true);
    });
  }

  @override
  void dispose() {
    // What was typed in the last moment must not get lost.
    if (_saveTimer?.isActive ?? false) _save();
    _saveTimer?.cancel();
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  void _changed() {
    setState(() {
      _addressError = null;
      _saved = false;
      _saving = _editing;
    });
    if (!_editing) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 700), _save);
  }

  /// [change] is something that was picked, not typed.
  void _set(VoidCallback change) {
    change();
    _changed();
  }

  void _useGroupDefaults() {
    final group = _group;
    if (_protocolPicked || (group?.protocol == null && group?.port == null)) {
      return;
    }
    if (group!.protocol != null) {
      _protocol = HostProtocol.fromId(group.protocol);
    }
    _port.text = '${group.port ?? _protocol.defaultPort}';
    if (_protocol == HostProtocol.rdp && group.domain != null) {
      _domain.text = group.domain!;
    }
  }

  void _pickGroup(String? id) => _set(() {
    _groupId = id;
    if (!groupHasSignIn(_group)) {
      _ownSignIn = true;
    } else if (!_editing) {
      _ownSignIn = false;
    }
    _useGroupDefaults();
  });

  void _pickProtocol(HostProtocol next) => _set(() {
    if (int.tryParse(_port.text) == _protocol.defaultPort) {
      _port.text = '${next.defaultPort}';
    }
    _protocol = next;
    _protocolPicked = true;
  });

  String get _effectiveAuthType => !_ownSignIn
      ? ''
      : _protocol == HostProtocol.ssh
      ? _authType
      : 'password';

  /// The password for the current form contents, encrypted. A blank field keeps
  /// the password that was already saved: it is never shown in the form.
  Future<String?> _encryptedPassword(String typed) async {
    if (typed.isEmpty) return _savePassword ? _savedPassword : null;
    return _vault.encrypt(typed);
  }

  /// Returns the host as it is now in the database, or null when there is
  /// nothing to save yet.
  Future<Host?> _save() async {
    _saveTimer?.cancel();
    // Everything from the form is read before the first wait, because it may
    // be gone afterwards.
    final address = _address.text.trim();
    final name = _name.text.trim();
    final authType = _effectiveAuthType;
    final typed = authType == 'password' ? _password.text.trim() : '';
    final domain = _protocol == HostProtocol.rdp ? _domain.text.trim() : '';
    final values = HostsCompanion(
      id: Value(_id),
      workspaceId: _editing ? const Value.absent() : Value(_workspaceId),
      name: Value(name.isEmpty ? address : name),
      address: Value(address),
      port: Value(int.tryParse(_port.text) ?? _protocol.defaultPort),
      username: Value(authType.isEmpty ? '' : _username.text.trim()),
      authType: Value(authType),
      keyId: Value(authType == 'key' ? _keyId : null),
      groupId: Value(_groupId),
      tags: Value(_tags.text.trim()),
      protocol: Value(_protocol.id),
      domain: Value(domain.isEmpty ? null : domain),
      color: Value(_color),
      notes: Value(_notes.text),
    );
    if (address.isEmpty) {
      if (mounted) {
        setState(() {
          _addressError = 'Enter the address of the server';
          _saving = false;
        });
      }
      return null;
    }

    String? password;
    if (authType == 'password') {
      try {
        password = _savePassword ? await _encryptedPassword(typed) : null;
      } catch (_) {
        password = _savedPassword;
      }
    }
    // It may have been deleted while the form was open.
    if (_editing && await _db.findHostById(_id) == null) return null;
    await _db.upsertHost(values.copyWith(encryptedPassword: Value(password)));
    if (mounted) {
      setState(() {
        _saving = false;
        _saved = _editing;
      });
    }
    return _db.findHostById(_id);
  }

  Future<void> _saveNew() async {
    if (await _save() != null && mounted) widget.onClose();
  }

  Future<void> _connect() async {
    final typed = _password.text.trim();
    var host = await _save();
    if (host == null || !mounted) return;
    // A typed password is used for this connection even if it isn't saved.
    if (host.authType == 'password' && typed.isNotEmpty && !_savePassword) {
      host = host.copyWith(
        encryptedPassword: Value(await _vault.encrypt(typed)),
      );
      if (!mounted) return;
    }
    await connectSavedHost(context, ref, host);
    if (mounted) widget.onClose();
  }

  Future<void> _delete() async {
    if (_saveTimer?.isActive ?? false) await _save();
    await widget.onDelete?.call();
  }

  @override
  Widget build(BuildContext context) {
    final group = _group;
    final color = _color ?? group?.color;
    return SidePanel(
      tile: ColorTile(
        icon: _host == null ? protocolIcon(_protocol) : hostIcon(_host),
        shown: color == null ? null : Color(color),
        value: _color,
        noneLabel: group == null ? 'No color' : 'Same as the group',
        onChanged: (value) => _set(() => _color = value),
      ),
      draft: _editing
          ? null
          : () => [
              for (final controller in _controllers)
                // It follows the protocol and the group.
                if (controller != _port) controller.text,
            ],
      title: _host?.name ?? 'New host',
      subtitle: _editing
          ? 'Changes save on their own'
          : 'Only the address is required',
      status: SaveStatus(saving: _saving, saved: _saved),
      onClose: widget.onClose,
      footer: _editing
          ? [
              if (widget.onDelete != null)
                PanelDeleteButton(tooltip: 'Delete host', onTap: _delete),
              FilledButton.icon(
                onPressed: _connect,
                icon: const Icon(Icons.terminal, size: 17),
                label: const Text('Connect'),
              ),
            ]
          : [
              OutlinedButton(
                onPressed: widget.onClose,
                child: const Text('Cancel'),
              ),
              FilledButton(onPressed: _saveNew, child: const Text('Save host')),
            ],
      children: [
        PanelStep(
          number: _editing ? null : 1,
          title: 'Your server',
          first: true,
          children: [
            AppTextField(
              label: 'Address',
              hint: '192.168.1.10',
              helper: 'An IP address or a name like server.example.com',
              controller: _address,
              autofocus: !_editing && !isPhone(context),
              errorText: _addressError,
            ),
            _gap,
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: AppTextField(
                    label: 'Name',
                    optional: true,
                    hint: 'My web server',
                    controller: _name,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SelectField<String?>(
                    label: 'Group',
                    value: _groupId,
                    options: [
                      const SelectOption(null, 'No group'),
                      for (final group in widget.groups)
                        SelectOption(group.id, group.name),
                    ],
                    onChanged: _pickGroup,
                  ),
                ),
              ],
            ),
            _gap,
            SelectField<String>(
              label: 'Connection',
              value: _protocol.id,
              options: _protocolOptions,
              onChanged: (value) => _pickProtocol(HostProtocol.fromId(value)),
            ),
            if (_protocolNote(_protocol) case final note?) ...[
              const SizedBox(height: 10),
              Notice(
                note,
                kind: _protocol == HostProtocol.rdp
                    ? PillKind.info
                    : PillKind.warn,
              ),
            ],
          ],
        ),
        PanelStep(
          number: _editing ? null : 2,
          title: 'Sign in',
          children: _signIn(group),
        ),
        MoreOptions(
          summary: 'Port, tags, notes',
          children: [
            AppTextField(
              label: 'Port',
              hint: '${_protocol.defaultPort}',
              helper:
                  '${protocolName(_protocol)} normally uses '
                  '${_protocol.defaultPort}',
              controller: _port,
              keyboardType: TextInputType.number,
              errorText: portError(_port.text),
            ),
            _gap,
            AppTextField(
              label: 'Tags',
              hint: 'web, production',
              helper: 'Words to find it by, separated with commas',
              controller: _tags,
            ),
            _gap,
            AppTextField(
              label: 'Notes',
              hint: 'Anything worth remembering',
              controller: _notes,
              minLines: 4,
              maxLines: 10,
            ),
          ],
        ),
      ],
    );
  }

  List<Widget> _signIn(Group? group) => [
    if (groupHasSignIn(group) || !_ownSignIn) ...[
      WayOption(
        title: 'Same as the group',
        note: _groupSignInNote(group),
        selected: !_ownSignIn,
        onTap: () => _set(() => _ownSignIn = false),
      ),
      const SizedBox(height: 8),
      WayOption(
        title: 'Only for this host',
        note: 'Its own username and password or key',
        selected: _ownSignIn,
        onTap: () => _set(() => _ownSignIn = true),
      ),
      if (_ownSignIn) const SizedBox(height: 14),
    ],
    if (_ownSignIn) ...[
      if (_protocol != HostProtocol.vnc) ...[
        AppTextField(label: 'Username', hint: 'root', controller: _username),
        _gap,
      ],
      if (_protocol == HostProtocol.rdp) ...[
        AppTextField(
          label: 'Domain',
          optional: true,
          hint: 'CORP',
          controller: _domain,
        ),
        _gap,
      ],
      if (_protocol == HostProtocol.ssh) ...[
        ChoiceRow(
          options: _authOptions,
          value: _authType,
          onChanged: (value) => _set(() => _authType = value),
        ),
        _gap,
      ],
      if (_effectiveAuthType == 'key')
        KeySelectField(
          value: _keyId,
          identities: widget.identities,
          onChanged: (value) => _set(() => _keyId = value),
        )
      else ...[
        AppTextField(
          label: 'Password',
          hint: _hasSavedPassword && _savePassword
              ? 'Saved. Type here to replace it'
              : 'Leave blank to ask every time',
          controller: _password,
          secret: true,
        ),
        if (_editing) ...[
          const SizedBox(height: 4),
          CheckRow(
            label: 'Save password with host',
            value: _savePassword,
            onChanged: (value) => _set(() => _savePassword = value),
          ),
        ],
      ],
    ],
  ];

  String _groupSignInNote(Group? group) {
    if (!groupHasSignIn(group)) {
      return 'The group has no sign-in, so you will be asked';
    }
    final key = widget.identities
        .where((identity) => identity.id == group!.keyId)
        .firstOrNull;
    return [
      if ((group!.username ?? '').isNotEmpty) group.username!,
      group.authType == 'key' ? 'key "${key?.name ?? 'missing'}"' : 'password',
    ].join(', ');
  }
}

String? _protocolNote(HostProtocol protocol) => switch (protocol) {
  HostProtocol.ssh => null,
  HostProtocol.telnet =>
    'Telnet is not encrypted. Others on the network can read what you type, '
        'including the password.',
  HostProtocol.vnc =>
    'VNC only protects the password weakly. Use it on your own network or '
        'through a tunnel.',
  HostProtocol.rdp =>
    'The connection is encrypted. Check the certificate of the server when '
        'you are asked.',
};

/// The form for a group: its name and color, and what its hosts share.
class GroupPanel extends ConsumerStatefulWidget {
  const GroupPanel({
    super.key,
    this.group,
    this.hosts = const [],
    required this.identities,
    required this.onClose,
    this.onDelete,
  });

  final Group? group;
  final List<Host> hosts;
  final List<Identity> identities;
  final VoidCallback onClose;
  final Future<void> Function()? onDelete;

  @override
  ConsumerState<GroupPanel> createState() => _GroupPanelState();
}

class _GroupPanelState extends ConsumerState<GroupPanel> {
  late final Group? _group = widget.group;
  late final _name = TextEditingController(text: _group?.name);
  late final _username = TextEditingController(text: _group?.username);
  final _password = TextEditingController();
  late final _port = TextEditingController(text: _group?.port?.toString());
  late final _domain = TextEditingController(text: _group?.domain);

  late int? _color = _group?.color;
  late bool _shared = groupHasSignIn(_group);
  late String _authType = _group?.authType == 'key' ? 'key' : 'password';
  late String? _keyId = _group?.keyId;
  late HostProtocol? _protocol = _group?.protocol == null
      ? null
      : HostProtocol.fromId(_group!.protocol);
  bool _savePassword = true;
  bool _hasSavedPassword = false;
  String? _nameError;
  String? _keyError;

  bool get _editing => _group != null;

  @override
  void initState() {
    super.initState();
    _hasPassword(ref.read(vaultProvider), _group?.encryptedPassword).then((
      value,
    ) {
      if (mounted && value) setState(() => _hasSavedPassword = true);
    });
  }

  @override
  void dispose() {
    for (final controller in [_name, _username, _password, _port, _domain]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _pickProtocol(HostProtocol? next) => setState(() {
    final port = _port.text.trim();
    if (port.isEmpty || port == '${_protocol?.defaultPort}') {
      _port.text = '${next?.defaultPort ?? ''}';
    }
    _protocol = next;
  });

  Future<void> _save() async {
    final name = _name.text.trim();
    final username = _username.text.trim();
    final useKey = _shared && _authType == 'key';
    setState(() {
      _nameError = name.isEmpty ? 'Give the group a name' : null;
      _keyError = useKey && _keyId == null ? 'Choose a key' : null;
    });
    if (_nameError != null ||
        _keyError != null ||
        portError(_port.text) != null) {
      return;
    }

    String? password;
    if (_shared && _authType == 'password') {
      final typed = _password.text.trim();
      if (typed.isNotEmpty) {
        password = await ref.read(vaultProvider).encrypt(typed);
      } else if (_savePassword) {
        password = _group?.encryptedPassword;
      }
      if (!mounted) return;
    }
    final domain = _protocol == HostProtocol.rdp ? _domain.text.trim() : '';
    await ref
        .read(appDatabaseProvider)
        .upsertGroup(
          GroupsCompanion(
            id: Value(_group?.id ?? const Uuid().v4()),
            workspaceId: _editing
                ? const Value.absent()
                : Value(ref.read(activeWorkspaceIdProvider)),
            name: Value(name),
            color: Value(_color),
            username: Value(_shared && username.isNotEmpty ? username : null),
            authType: Value(_shared ? _authType : null),
            keyId: Value(useKey ? _keyId : null),
            encryptedPassword: Value(password),
            protocol: Value(_protocol?.id),
            port: Value(int.tryParse(_port.text.trim())),
            domain: Value(domain.isEmpty ? null : domain),
          ),
        );
    if (mounted) widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    final inside = widget.hosts.where((host) => host.groupId == _group?.id);
    final using = inside.where((host) => host.authType.isEmpty).length;
    return SidePanel(
      tile: ColorTile(
        icon: Icons.folder_outlined,
        shown: _color == null ? AppColors.folder : Color(_color!),
        value: _color,
        noneLabel: 'No color',
        onChanged: (value) => setState(() => _color = value),
      ),
      draft: () => [
        for (final controller in [_name, _username, _password, _port, _domain])
          controller.text,
        _color,
        _shared,
        _authType,
        _keyId,
        _protocol,
        _savePassword,
      ],
      title: _group?.name ?? 'New group',
      subtitle: _editing
          ? plural(inside.length, 'host')
          : 'Keeps hosts that belong together in one place',
      onClose: widget.onClose,
      footer: [
        if (_editing && widget.onDelete != null)
          PanelDeleteButton(tooltip: 'Delete group', onTap: widget.onDelete)
        else
          OutlinedButton(
            onPressed: widget.onClose,
            child: const Text('Cancel'),
          ),
        FilledButton(
          onPressed: _save,
          child: Text(_editing ? 'Save' : 'Create group'),
        ),
      ],
      children: [
        PanelStep(
          first: true,
          children: [
            AppTextField(
              label: 'Name',
              hint: 'Customer servers',
              controller: _name,
              autofocus: !_editing && !isPhone(context),
              errorText: _nameError,
              onChanged: (_) => setState(() => _nameError = null),
            ),
          ],
        ),
        PanelStep(
          children: [
            SwitchRow(
              title: 'Shared sign-in',
              subtitle:
                  'Hosts in this group use it, unless they have their own',
              value: _shared,
              onChanged: (value) => setState(() => _shared = value),
            ),
            if (_shared) ...[
              const SizedBox(height: 14),
              AppTextField(
                label: 'Username',
                hint: 'root',
                controller: _username,
              ),
              _gap,
              ChoiceRow(
                options: _authOptions,
                value: _authType,
                onChanged: (value) => setState(() => _authType = value),
              ),
              _gap,
              if (_authType == 'key') ...[
                KeySelectField(
                  value: _keyId,
                  identities: widget.identities,
                  onChanged: (value) => setState(() {
                    _keyId = value;
                    _keyError = null;
                  }),
                ),
                if (_keyError != null) ...[
                  const SizedBox(height: 5),
                  NoteText(_keyError!, color: AppColors.danger),
                ],
              ] else ...[
                AppTextField(
                  label: 'Password',
                  hint: _hasSavedPassword && _savePassword
                      ? 'Saved. Type here to replace it'
                      : 'Leave blank to ask every time',
                  controller: _password,
                  secret: true,
                ),
                if (_hasSavedPassword) ...[
                  const SizedBox(height: 4),
                  CheckRow(
                    label: 'Keep the saved password',
                    value: _savePassword,
                    onChanged: (value) => setState(() => _savePassword = value),
                  ),
                ],
              ],
              if (inside.isNotEmpty) ...[
                const SizedBox(height: 10),
                NoteText(
                  'Used by $using of ${plural(inside.length, 'host')} in this '
                  'group.',
                ),
              ],
            ],
          ],
        ),
        MoreOptions(
          summary: 'What new hosts in this group start with',
          open: _protocol != null || _group?.port != null,
          children: [
            SelectField<String?>(
              label: 'Connection',
              value: _protocol?.id,
              options: const [
                SelectOption<String?>(null, 'Not set'),
                ..._protocolOptions,
              ],
              onChanged: (value) => _pickProtocol(
                value == null ? null : HostProtocol.fromId(value),
              ),
            ),
            _gap,
            AppTextField(
              label: 'Port',
              hint: '${_protocol?.defaultPort ?? 22}',
              controller: _port,
              keyboardType: TextInputType.number,
              errorText: portError(_port.text),
              onChanged: (_) => setState(() {}),
            ),
            if (_protocol == HostProtocol.rdp) ...[
              _gap,
              AppTextField(
                label: 'Domain',
                optional: true,
                hint: 'CORP',
                controller: _domain,
              ),
            ],
          ],
        ),
      ],
    );
  }
}

void showHostEditor(WidgetRef ref, {Host? host, String? groupId}) {
  ref.read(hostEditorRequestProvider.notifier).state = HostEditorRequest(
    hostId: host?.id,
    groupId: groupId,
  );
}

void showGroupEditor(WidgetRef ref, {Group? group}) {
  ref.read(groupEditorRequestProvider.notifier).state = GroupEditorRequest(
    groupId: group?.id,
  );
}
