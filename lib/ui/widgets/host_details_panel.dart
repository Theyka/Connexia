import 'dart:async';

import 'package:drift/drift.dart' as drift;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/db/database.dart';
import '../../core/debug_log.dart';
import '../../core/host_protocol.dart';
import '../../core/sync/team_controller.dart';
import '../state/connection_helpers.dart';
import '../state/providers.dart';
import '../theme/app_colors.dart';
import 'key_select_field.dart';
import 'select_field.dart';

class HostDetailsPanel extends ConsumerStatefulWidget {
  final Host? host;
  final bool editing;
  final bool creating;
  final Group? group;
  final bool groupCreating;
  final List<Group> groups;
  final List<Identity> identities;
  final String? initialGroupId;
  final VoidCallback onClose;

  const HostDetailsPanel({
    super.key,
    this.host,
    this.editing = false,
    this.creating = false,
    this.group,
    this.groupCreating = false,
    required this.groups,
    required this.identities,
    this.initialGroupId,
    required this.onClose,
  });

  @override
  ConsumerState<HostDetailsPanel> createState() => _HostDetailsPanelState();
}

class _HostDetailsPanelState extends ConsumerState<HostDetailsPanel> {
  @override
  Widget build(BuildContext context) {
    if (widget.groupCreating || widget.group != null) {
      return _GroupFormPanel(
        group: widget.group,
        identities: widget.identities,
        onSaved: widget.onClose,
      );
    }
    if (widget.creating || (widget.editing && widget.host != null)) {
      return _HostFormPanel(
        host: widget.host,
        groups: widget.groups,
        identities: widget.identities,
        initialGroupId: widget.initialGroupId,
        onSaved: widget.onClose,
      );
    }
    return const _PanelScaffold(child: SizedBox.shrink());
  }
}

class _PanelScaffold extends StatelessWidget {
  final Widget child;

  const _PanelScaffold({required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOutCubic,

      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset((1 - t) * 14, 0),
          child: child,
        ),
      ),
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(maxWidth: 320),
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border(left: BorderSide(color: AppColors.border)),
        ),
        child: Theme(
          data: theme.copyWith(
            textTheme: theme.textTheme.copyWith(
              bodyLarge: TextStyle(fontSize: 13, color: AppColors.textPrimary),
              bodyMedium: TextStyle(fontSize: 13, color: AppColors.textPrimary),
            ),
            inputDecorationTheme: theme.inputDecorationTheme.copyWith(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 12,
              ),
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _SaveStatusLabel extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _SaveStatusLabel({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: color),
        const SizedBox(width: 4),
        Text(label, style: TextStyle(fontSize: 11, color: color)),
        const SizedBox(width: 6),
      ],
    );
  }
}

class _SectionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final List<Widget> children;

  const _SectionCard({
    required this.icon,
    required this.title,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Row(
              children: [
                Icon(icon, size: 15, color: AppColors.accent),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ],
      ),
    );
  }
}

class _HostFormPanel extends ConsumerStatefulWidget {
  final Host? host;
  final List<Group> groups;
  final List<Identity> identities;
  final String? initialGroupId;
  final VoidCallback onSaved;

  const _HostFormPanel({
    required this.host,
    required this.groups,
    required this.identities,
    required this.onSaved,
    this.initialGroupId,
  });

  @override
  ConsumerState<_HostFormPanel> createState() => _HostFormPanelState();
}

class _HostFormPanelState extends ConsumerState<_HostFormPanel> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _name;
  late final TextEditingController _address;
  late final TextEditingController _port;
  late final TextEditingController _username;
  late final TextEditingController _password;
  late final TextEditingController _tags;
  late final TextEditingController _domain;

  late HostProtocol _protocol;
  late String _authType;
  String? _keyId;
  String? _groupId;
  bool _savePassword = true;
  bool _showPassword = false;

  bool _initializing = true;
  Timer? _saveTimer;
  bool _saving = false;
  bool _justSaved = false;
  late final String _draftId;

  /// Where a new host goes. Fixed, so that switching the workspace while the
  /// form is open doesn't move it.
  String? _workspaceId;

  /// The encrypted password the host had when the form was opened.
  late final String? _savedPassword = widget.host?.encryptedPassword;

  bool get _isEditing => widget.host != null;

  @override
  void initState() {
    super.initState();
    if (!_isEditing) _workspaceId = ref.read(activeWorkspaceIdProvider);
    final host = widget.host;
    final sw = Stopwatch()..start();
    writeDebugLog(
      'editor: host form initState editing=${host != null} '
      'groups=${widget.groups.length} keys=${widget.identities.length}',
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      writeDebugLog('editor: host form built in ${sw.elapsedMilliseconds}ms');
    });
    _draftId = host?.id ?? const Uuid().v4();
    _protocol = HostProtocol.fromId(host?.protocol);
    _name = TextEditingController(text: host?.name ?? '');
    _address = TextEditingController(text: host?.address ?? '');
    _port = TextEditingController(
      text: (host?.port ?? _protocol.defaultPort).toString(),
    );
    _username = TextEditingController(text: host?.username ?? '');
    _password = TextEditingController();
    _tags = TextEditingController(text: host?.tags ?? '');
    _domain = TextEditingController(text: host?.domain ?? '');

    _authType = host?.authType ?? 'password';
    _keyId = host?.keyId;
    _groupId = host?.groupId ?? widget.initialGroupId;

    for (final controller in [
      _name,
      _address,
      _port,
      _username,
      _password,
      _tags,
      _domain,
    ]) {
      controller.addListener(_onFormChanged);
    }

    if (host == null) {
      _applyGroupDefaults().whenComplete(() {
        _initializing = false;
        if (mounted) _scheduleSave();
      });
    } else {
      _initializing = false;
      final saved = _savedPassword;
      if (saved != null) _checkSavedPassword(saved);
    }
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    for (final controller in [
      _name,
      _address,
      _port,
      _username,
      _password,
      _tags,
      _domain,
    ]) {
      controller.removeListener(_onFormChanged);
    }
    _name.dispose();
    _address.dispose();
    _port.dispose();
    _username.dispose();
    _password.dispose();
    _tags.dispose();
    _domain.dispose();
    super.dispose();
  }

  void _onFormChanged() {
    if (_initializing) return;
    setState(() => _justSaved = false);
    _scheduleSave();
  }

  void _markDirty() {
    if (_initializing) return;
    setState(() => _justSaved = false);
    _scheduleSave();
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    setState(() => _saving = true);
    _saveTimer = Timer(const Duration(milliseconds: 700), _saveNow);
  }

  String get _effectiveAuthType =>
      _protocol == HostProtocol.ssh ? _authType : 'password';

  String? get _domainForSave {
    if (_protocol != HostProtocol.rdp) return null;
    final d = _domain.text.trim();
    return d.isEmpty ? null : d;
  }

  void _onProtocolChanged(HostProtocol next) {
    final prevDefault = _protocol.defaultPort;
    setState(() {
      _protocol = next;
      if (int.tryParse(_port.text) == prevDefault) {
        _port.text = next.defaultPort.toString();
      }
      _markDirty();
    });
  }

  /// Whether to tell the user that a password is stored. Hosts that were
  /// created without one have an encrypted empty string instead.
  bool _hasSavedPassword = false;

  Future<void> _checkSavedPassword(String encrypted) async {
    try {
      final password = await ref.read(vaultProvider).decrypt(encrypted);
      if (mounted && password.isNotEmpty) {
        setState(() => _hasSavedPassword = true);
      }
    } catch (_) {}
  }

  /// The password to store for the current form contents. A blank field keeps
  /// the password that was already saved: it is never shown in the form.
  Future<String?> _encryptedPasswordForSave() async {
    if (_effectiveAuthType != 'password') return null;
    final password = _password.text.trim();
    if (password.isEmpty) {
      if (!_savePassword) return null;
      if (_isEditing) return _savedPassword;
    }
    try {
      return await ref.read(vaultProvider).encrypt(password);
    } catch (_) {
      return _savedPassword;
    }
  }

  Future<void> _saveNow() async {
    _saveTimer?.cancel();
    final db = ref.read(appDatabaseProvider);
    final authType = _effectiveAuthType;
    final encryptedPassword = _savePassword
        ? await _encryptedPasswordForSave()
        : null;

    final effectiveName = _name.text.trim().isEmpty
        ? _address.text.trim()
        : _name.text.trim();
    final address = _address.text.trim();

    if (effectiveName.isEmpty && address.isEmpty) {
      if (mounted) {
        setState(() {
          _saving = false;
          _justSaved = false;
        });
      }
      return;
    }

    await db.upsertHost(
      HostsCompanion(
        id: drift.Value(_draftId),
        workspaceId: _isEditing
            ? const drift.Value.absent()
            : drift.Value(_workspaceId),
        name: drift.Value(effectiveName),
        address: drift.Value(address),
        port: drift.Value(int.tryParse(_port.text) ?? _protocol.defaultPort),
        username: drift.Value(authType.isEmpty ? '' : _username.text.trim()),
        authType: drift.Value(authType),
        keyId: drift.Value(
          _protocol == HostProtocol.ssh && authType == 'key' ? _keyId : null,
        ),
        encryptedPassword: drift.Value(encryptedPassword),
        groupId: drift.Value(_groupId),
        tags: drift.Value(_tags.text.trim()),
        protocol: drift.Value(_protocol.id),
        domain: drift.Value(_domainForSave),
      ),
    );

    if (!mounted) return;
    setState(() {
      _saving = false;
      _justSaved = true;
    });
  }

  Future<void> _saveAndConnect() async {
    await _saveNow();
    if (!mounted) return;
    final address = _address.text.trim();
    final effectiveName = _name.text.trim().isEmpty
        ? address
        : _name.text.trim();
    if (address.isEmpty) return;

    final authType = _effectiveAuthType;
    // A typed password is used for this connection even if it isn't saved.
    final encryptedPassword = await _encryptedPasswordForSave();

    if (!mounted) return;

    await connectSavedHost(
      context,
      ref,
      Host(
        id: _draftId,
        name: effectiveName,
        address: address,
        port: int.tryParse(_port.text) ?? _protocol.defaultPort,
        username: authType.isEmpty ? '' : _username.text.trim(),
        authType: authType,
        keyId: _protocol == HostProtocol.ssh && authType == 'key'
            ? _keyId
            : null,
        encryptedPassword: encryptedPassword,
        groupId: _groupId,
        tags: _tags.text.trim(),
        favorite: widget.host?.favorite ?? false,
        notes: widget.host?.notes ?? '',
        lastConnected: widget.host?.lastConnected,
        os: widget.host?.os,
        protocol: _protocol.id,
        domain: _domainForSave,
      ),
    );
    if (mounted) widget.onSaved();
  }

  Future<void> _applyGroupDefaults() async {
    if (_groupId == null) return;
    Group? group;
    for (final g in widget.groups) {
      if (g.id == _groupId) {
        group = g;
        break;
      }
    }
    if (group == null) return;

    if (group.username != null && group.username!.isNotEmpty) {
      _username.text = group.username!;
    }
    final authType = (group.authType == null || group.authType!.isEmpty)
        ? 'password'
        : group.authType!;
    _authType = authType;
    if (authType == 'key') _keyId = group.keyId;

    final groupProtocol = group.protocol == null
        ? null
        : HostProtocol.fromId(group.protocol!);
    if (groupProtocol != null || group.port != null) {
      _protocol = groupProtocol ?? _protocol;
      _port.text = (group.port ?? _protocol.defaultPort).toString();
      if (_protocol == HostProtocol.rdp && group.domain != null) {
        _domain.text = group.domain!;
      }
    }

    if (authType == 'password' && group.encryptedPassword != null) {
      try {
        final password = await ref
            .read(vaultProvider)
            .decrypt(group.encryptedPassword!);
        if (mounted) setState(() => _password.text = password);
      } catch (_) {}
    }
  }

  Widget _passwordField() => TextFormField(
    controller: _password,
    obscureText: !_showPassword,
    decoration: InputDecoration(
      labelText: 'Password',
      hintText: _hasSavedPassword && _savePassword
          ? 'Saved — leave blank to keep'
          : null,
      floatingLabelBehavior: _hasSavedPassword && _savePassword
          ? FloatingLabelBehavior.always
          : null,
      suffixIcon: IconButton(
        tooltip: _showPassword ? 'Hide password' : 'Show password',
        icon: Icon(
          _showPassword
              ? Icons.visibility_off_outlined
              : Icons.visibility_outlined,
          size: 16,
        ),
        onPressed: () => setState(() => _showPassword = !_showPassword),
      ),
    ),
  );

  Widget _savePasswordTile() => Material(
    type: MaterialType.transparency,
    child: CheckboxListTile(
      value: _savePassword,
      onChanged: (v) => setState(() {
        _savePassword = v ?? true;
        _markDirty();
      }),
      title: const Text('Save password with host'),
      contentPadding: EdgeInsets.zero,
      dense: true,
      controlAffinity: ListTileControlAffinity.leading,
    ),
  );

  @override
  Widget build(BuildContext context) {
    return _PanelScaffold(
      child: Form(
        key: _formKey,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _isEditing ? 'Edit host' : 'New host',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (_saving)
                        const Padding(
                          padding: EdgeInsets.only(right: 6),
                          child: SizedBox(
                            width: 13,
                            height: 13,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      else if (_justSaved)
                        _SaveStatusLabel(
                          icon: Icons.check_circle_outline,
                          label: 'Saved',
                          color: AppColors.accent,
                        ),
                      IconButton(
                        tooltip: 'Close',
                        icon: const Icon(Icons.close, size: 20),
                        onPressed: widget.onSaved,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _SectionCard(
                    icon: Icons.lan_outlined,
                    title: 'ADDRESS',
                    children: [
                      TextFormField(
                        controller: _address,
                        decoration: const InputDecoration(
                          labelText: 'Address',
                          hintText: 'e.g. 192.168.1.10 or host.example.com',
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? 'Address is required'
                            : null,
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: _port,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Port'),
                      ),
                    ],
                  ),
                  _SectionCard(
                    icon: Icons.folder_outlined,
                    title: 'GENERAL',
                    children: [
                      TextFormField(
                        controller: _name,
                        decoration: const InputDecoration(
                          labelText: 'Name',
                          hintText: 'Leave blank to use the address',
                        ),
                      ),
                      const SizedBox(height: 10),
                      SelectField<String?>(
                        value: _groupId,
                        label: 'Group',
                        icon: Icons.folder_outlined,
                        searchable: widget.groups.length >= 8,
                        options: [
                          const SelectOption<String?>(null, 'Ungrouped'),
                          for (final group in widget.groups)
                            SelectOption<String?>(group.id, group.name),
                        ],
                        onChanged: (v) => setState(() {
                          _groupId = v;
                          _markDirty();
                        }),
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: _tags,
                        decoration: const InputDecoration(
                          labelText: 'Tags (comma separated)',
                        ),
                      ),
                    ],
                  ),
                  _SectionCard(
                    icon: Icons.lock_outline,
                    title: 'CONNECTION',
                    children: [
                      SelectField<String>(
                        value: _protocol.id,
                        label: 'Protocol',
                        icon: Icons.swap_horiz,
                        options: const [
                          SelectOption('ssh', 'SSH'),
                          SelectOption('telnet', 'Telnet'),
                          SelectOption('rdp', 'Remote desktop (RDP)'),
                          SelectOption('vnc', 'VNC'),
                        ],
                        onChanged: (v) {
                          if (v == null) return;
                          _onProtocolChanged(HostProtocol.fromId(v));
                        },
                      ),
                      const SizedBox(height: 12),
                      if (_protocol != HostProtocol.vnc) ...[
                        TextFormField(
                          controller: _username,
                          decoration: const InputDecoration(
                            labelText: 'Username',
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (_protocol == HostProtocol.rdp) ...[
                        TextFormField(
                          controller: _domain,
                          decoration: const InputDecoration(
                            labelText: 'Domain (optional)',
                            hintText: 'e.g. CORP',
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (_protocol == HostProtocol.ssh) ...[
                        _AuthSegmented(
                          options: const [
                            (
                              value: 'password',
                              label: 'Password',
                              icon: Icons.key_outlined,
                            ),
                            (
                              value: 'key',
                              label: 'Key',
                              icon: Icons.vpn_key_outlined,
                            ),
                          ],
                          selected: _authType,
                          onChanged: (v) => setState(() {
                            _authType = v;
                            _markDirty();
                          }),
                          showInherit: false,
                        ),
                        const SizedBox(height: 12),
                        if (_authType.isEmpty) ...[
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.accentMuted,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: AppColors.accentBorder),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.folder_copy_outlined,
                                  size: 15,
                                  color: AppColors.accent,
                                ),
                                SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Uses the group credentials. If the group '
                                    'has none, you will be asked when '
                                    'connecting.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      height: 1.4,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ] else if (_authType == 'password') ...[
                          _passwordField(),
                          if (_isEditing) _savePasswordTile(),
                        ] else ...[
                          KeySelectField(
                            key: ValueKey('key-$_keyId'),
                            value: _keyId,
                            identities: widget.identities,
                            onChanged: (v) => setState(() {
                              _keyId = v;
                              _markDirty();
                            }),
                            validator: (v) => _authType == 'key' && v == null
                                ? 'Select a key'
                                : null,
                          ),
                          if (widget.identities.isEmpty)
                            const Padding(
                              padding: EdgeInsets.only(top: 8),
                              child: Text(
                                'No keys imported yet. Add one in the Keys '
                                'section.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.warning,
                                ),
                              ),
                            ),
                        ],
                      ] else ...[
                        _passwordField(),
                        if (_isEditing) _savePasswordTile(),
                      ],
                      if (!_protocol.isEncrypted) ...[
                        const SizedBox(height: 12),
                        _InsecureProtocolNotice(protocol: _protocol),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              decoration: BoxDecoration(
                color: AppColors.surfaceAlt,
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: FilledButton.icon(
                onPressed: _saveAndConnect,
                icon: const Icon(Icons.play_arrow, size: 16),
                label: const Text('Connect'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(40),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AuthSegmented extends StatelessWidget {
  final List<({String value, String label, IconData icon})> options;
  final String selected;
  final ValueChanged<String> onChanged;
  final bool showInherit;

  const _AuthSegmented({
    required this.options,
    required this.selected,
    required this.onChanged,
    required this.showInherit,
  });

  @override
  Widget build(BuildContext context) {
    final visible = showInherit
        ? options
        : options.where((o) => o.value != '').toList();
    return Container(
      height: 34,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < visible.length; i++) ...[
            if (i > 0) const SizedBox(width: 2),
            Expanded(
              child: _SegmentOption(
                label: visible[i].label,
                icon: visible[i].icon,
                selected: selected == visible[i].value,
                onTap: () => onChanged(visible[i].value),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SegmentOption extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _SegmentOption({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(5),
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? AppColors.accent : Colors.transparent,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 13,
              color: selected
                  ? const Color(0xFF0B1220)
                  : AppColors.textSecondary,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected
                    ? const Color(0xFF0B1220)
                    : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InsecureProtocolNotice extends StatelessWidget {
  final HostProtocol protocol;

  const _InsecureProtocolNotice({required this.protocol});

  @override
  Widget build(BuildContext context) {
    final text = switch (protocol) {
      HostProtocol.telnet =>
        'Telnet is unencrypted. Credentials and session data are sent in '
            'plaintext.',
      HostProtocol.vnc =>
        'VNC authentication is weak. Prefer an SSH tunnel where possible.',
      HostProtocol.rdp =>
        'RDP encrypts the session. Verify the server certificate when '
            'prompted.',
      HostProtocol.ssh => '',
    };
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            size: 16,
            color: AppColors.warning,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GroupFormPanel extends ConsumerStatefulWidget {
  final Group? group;
  final List<Identity> identities;
  final VoidCallback onSaved;

  const _GroupFormPanel({
    required this.group,
    required this.identities,
    required this.onSaved,
  });

  @override
  ConsumerState<_GroupFormPanel> createState() => _GroupFormPanelState();
}

class _GroupFormPanelState extends ConsumerState<_GroupFormPanel> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _name;
  late final TextEditingController _username;
  late final TextEditingController _password;
  late final TextEditingController _port;
  late final TextEditingController _domain;

  late String _authType;
  String? _keyId;
  HostProtocol? _protocol;
  bool _showPassword = false;

  bool get _isEditing => widget.group != null;

  @override
  void initState() {
    super.initState();
    final group = widget.group;
    final sw = Stopwatch()..start();
    writeDebugLog('editor: group form initState editing=${group != null}');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      writeDebugLog('editor: group form built in ${sw.elapsedMilliseconds}ms');
    });
    _name = TextEditingController(text: group?.name ?? '');
    _username = TextEditingController(text: group?.username ?? '');
    _password = TextEditingController();
    _authType = group?.authType ?? 'password';
    _keyId = group?.keyId;
    _protocol = group?.protocol == null
        ? null
        : HostProtocol.fromId(group!.protocol!);
    _port = TextEditingController(
      text: group?.port?.toString() ??
          _protocol?.defaultPort.toString() ??
          '',
    );
    _domain = TextEditingController(text: group?.domain ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    _password.dispose();
    _port.dispose();
    _domain.dispose();
    super.dispose();
  }

  void _onGroupProtocolChanged(HostProtocol? next) {
    final prevDefault = _protocol?.defaultPort;
    setState(() {
      _protocol = next;
      if (next != null &&
          (int.tryParse(_port.text.trim()) == prevDefault ||
              _port.text.trim().isEmpty)) {
        _port.text = next.defaultPort.toString();
      }
    });
  }

  String? get _domainForSave {
    if (_protocol != HostProtocol.rdp) return null;
    final d = _domain.text.trim();
    return d.isEmpty ? null : d;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    final db = ref.read(appDatabaseProvider);
    final vault = ref.read(vaultProvider);

    String? encryptedPassword;
    if (_authType == 'password') {
      final password = _password.text.trim();
      if (password.isNotEmpty) {
        encryptedPassword = await vault.encrypt(password);
      } else if (widget.group?.encryptedPassword != null) {
        encryptedPassword = widget.group!.encryptedPassword;
      }
    }

    await db.upsertGroup(
      GroupsCompanion(
        id: drift.Value(widget.group?.id ?? const Uuid().v4()),
        workspaceId: _isEditing
            ? const drift.Value.absent()
            : drift.Value(ref.read(activeWorkspaceIdProvider)),
        name: drift.Value(_name.text.trim()),
        username: drift.Value(
          _username.text.trim().isEmpty ? null : _username.text.trim(),
        ),
        authType: drift.Value(_authType),
        keyId: drift.Value(_authType == 'key' ? _keyId : null),
        encryptedPassword: drift.Value(encryptedPassword),
        protocol: drift.Value(_protocol?.id),
        port: drift.Value(int.tryParse(_port.text.trim())),
        domain: drift.Value(_domainForSave),
      ),
    );

    if (!mounted) return;
    widget.onSaved();
  }

  @override
  Widget build(BuildContext context) {
    return _PanelScaffold(
      child: Form(
        key: _formKey,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _isEditing ? 'Edit group' : 'New group',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        icon: const Icon(Icons.close, size: 20),
                        onPressed: widget.onSaved,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _SectionCard(
                    icon: Icons.folder_outlined,
                    title: 'GENERAL',
                    children: [
                      TextFormField(
                        controller: _name,
                        decoration: const InputDecoration(
                          labelText: 'Group name',
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? 'Name is required'
                            : null,
                      ),
                    ],
                  ),
                  _SectionCard(
                    icon: Icons.lan_outlined,
                    title: 'CONNECTION',
                    children: [
                      Text(
                        'Defaults applied to new hosts created in this group.',
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.4,
                          color: AppColors.textFaint,
                        ),
                      ),
                      const SizedBox(height: 12),
                      SelectField<String?>(
                        value: _protocol?.id,
                        label: 'Protocol',
                        icon: Icons.swap_horiz,
                        options: const [
                          SelectOption<String?>(null, 'Not set'),
                          SelectOption<String?>('ssh', 'SSH'),
                          SelectOption<String?>('telnet', 'Telnet'),
                          SelectOption<String?>('rdp', 'Remote desktop (RDP)'),
                          SelectOption<String?>('vnc', 'VNC'),
                        ],
                        onChanged: (v) => _onGroupProtocolChanged(
                          v == null ? null : HostProtocol.fromId(v),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _port,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: 'Port',
                          hintText: _protocol == null
                              ? 'e.g. 22'
                              : '${_protocol!.defaultPort}',
                        ),
                        validator: (v) {
                          final text = v?.trim() ?? '';
                          if (text.isEmpty) return null;
                          final port = int.tryParse(text);
                          if (port == null || port < 1 || port > 65535) {
                            return 'Enter a port between 1 and 65535';
                          }
                          return null;
                        },
                      ),
                      if (_protocol == HostProtocol.rdp) ...[
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _domain,
                          decoration: const InputDecoration(
                            labelText: 'Domain (optional)',
                            hintText: 'e.g. CORP',
                          ),
                        ),
                      ],
                    ],
                  ),
                  _SectionCard(
                    icon: Icons.lock_outline,
                    title: 'GROUP CREDENTIALS',
                    children: [
                      Text(
                        'Used by hosts that do not define their own '
                        'credentials.',
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.4,
                          color: AppColors.textFaint,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _username,
                        decoration: const InputDecoration(
                          labelText: 'Username',
                        ),
                      ),
                      const SizedBox(height: 12),
                      _AuthSegmented(
                        options: const [
                          (
                            value: 'password',
                            label: 'Password',
                            icon: Icons.key_outlined,
                          ),
                          (
                            value: 'key',
                            label: 'Key',
                            icon: Icons.vpn_key_outlined,
                          ),
                        ],
                        selected: _authType,
                        onChanged: (v) => setState(() => _authType = v),
                        showInherit: false,
                      ),
                      const SizedBox(height: 12),
                      if (_authType == 'password')
                        TextFormField(
                          controller: _password,
                          obscureText: !_showPassword,
                          decoration: InputDecoration(
                            labelText: _isEditing
                                ? 'Password (leave blank to keep)'
                                : 'Password',
                            suffixIcon: IconButton(
                              tooltip: _showPassword
                                  ? 'Hide password'
                                  : 'Show password',
                              icon: Icon(
                                _showPassword
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                                size: 16,
                              ),
                              onPressed: () => setState(
                                () => _showPassword = !_showPassword,
                              ),
                            ),
                          ),
                        )
                      else
                        KeySelectField(
                          key: ValueKey('gkey-$_keyId'),
                          value: _keyId,
                          identities: widget.identities,
                          onChanged: (v) => setState(() => _keyId = v),
                          validator: (v) => v == null ? 'Select a key' : null,
                        ),
                    ],
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              decoration: BoxDecoration(
                color: AppColors.surfaceAlt,
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: FilledButton.icon(
                onPressed: _save,
                icon: const Icon(Icons.check, size: 16),
                label: const Text('Save group'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(40),
                ),
              ),
            ),
          ],
        ),
      ),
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
