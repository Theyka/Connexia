import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/db/database.dart';
import '../../core/host_protocol.dart';
import '../../core/sync/team_controller.dart';
import '../state/providers.dart';
import '../utils/host_icons.dart';
import 'key_select_field.dart';
import 'kit.dart';
import 'select_field.dart';
import 'side_panel.dart';

const _types = <(String, String, IconData?)>[
  ('local', 'Local', Icons.input_outlined),
  ('remote', 'Remote', Icons.arrow_outward_outlined),
  ('dynamic', 'Proxy', Icons.hub_outlined),
];

String tunnelTypeName(String type) =>
    _types.where((entry) => entry.$1 == type).firstOrNull?.$2 ?? type;

String _typeHelp(String type) => switch (type) {
  'remote' => 'Opens a service of your computer on the server.',
  'dynamic' => 'Sends any traffic through the server (SOCKS5 proxy).',
  _ => 'Opens a service of the server on your computer.',
};

/// The form for a tunnel; without a [tunnel] it makes a new one.
class TunnelDetailsPanel extends ConsumerStatefulWidget {
  const TunnelDetailsPanel({
    super.key,
    this.tunnel,
    required this.onClose,
    this.onDelete,
  });

  final Tunnel? tunnel;
  final VoidCallback onClose;
  final VoidCallback? onDelete;

  @override
  ConsumerState<TunnelDetailsPanel> createState() => _TunnelDetailsPanelState();
}

class _TunnelDetailsPanelState extends ConsumerState<TunnelDetailsPanel> {
  late final Tunnel? _tunnel = widget.tunnel;

  late final _name = TextEditingController(text: _tunnel?.name);
  late final _bindAddress = TextEditingController(
    text: _tunnel?.bindAddress ?? '127.0.0.1',
  );
  late final _bindPort = TextEditingController(
    text: _tunnel?.bindPort?.toString(),
  );
  late final _targetHost = TextEditingController(text: _tunnel?.targetHost);
  late final _targetPort = TextEditingController(
    text: _tunnel?.targetPort?.toString(),
  );
  late final _serverAddress = TextEditingController(text: _tunnel?.address);
  late final _serverPort = TextEditingController(
    text: _tunnel?.port.toString(),
  );
  late final _username = TextEditingController(text: _tunnel?.username);
  final _password = TextEditingController();
  late final _notes = TextEditingController(text: _tunnel?.notes);

  late String _type = _tunnel?.type ?? 'local';
  late bool _autoStart = _tunnel?.autoStart ?? false;
  late String? _hostId = _tunnel?.hostId;
  late String _authType = _tunnel?.authType ?? '';
  late String? _keyId = _tunnel?.keyId;
  String? _nameError;

  /// The workspace the tunnel is in, or will be created in.
  late final String? _workspaceId;
  List<Host> _hosts = const [];
  List<Identity> _identities = const [];

  List<TextEditingController> get _ports => [
    _bindPort,
    _targetPort,
    _serverPort,
  ];

  List<TextEditingController> get _controllers => [
    _name,
    _bindAddress,
    _targetHost,
    _serverAddress,
    _username,
    _password,
    _notes,
    ..._ports,
  ];

  @override
  void initState() {
    super.initState();
    _workspaceId = _tunnel != null
        ? _tunnel.workspaceId
        : ref.read(activeWorkspaceIdProvider);
    _load();
  }

  Future<void> _load() async {
    final db = ref.read(appDatabaseProvider);
    final hosts = await db.allHostsInScope(_workspaceId);
    final identities = await db.allIdentitiesInScope(_workspaceId);
    if (!mounted) return;
    setState(() {
      // Only SSH can forward ports.
      _hosts = [
        for (final host in hosts)
          if (host.protocol == HostProtocol.ssh.id) host,
      ];
      _identities = identities;
    });
  }

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    setState(() => _nameError = name.isEmpty ? 'Give the tunnel a name' : null);
    if (name.isEmpty || _ports.any((port) => portError(port.text) != null)) {
      return;
    }

    final ownServer = _hostId == null;
    String? password;
    if (ownServer && _authType == 'password') {
      password = _password.text.isEmpty
          ? _tunnel?.encryptedPassword
          : await ref.read(vaultProvider).encrypt(_password.text);
      if (!mounted) return;
    }
    String? text(TextEditingController controller) {
      final value = controller.text.trim();
      return value.isEmpty ? null : value;
    }

    int? port(TextEditingController controller) =>
        int.tryParse(controller.text.trim());

    await ref
        .read(appDatabaseProvider)
        .upsertTunnel(
          TunnelsCompanion(
            id: Value(_tunnel?.id ?? const Uuid().v4()),
            workspaceId: Value(_workspaceId),
            name: Value(name),
            hostId: Value(_hostId),
            type: Value(_type),
            address: Value(ownServer ? text(_serverAddress) : null),
            port: Value(ownServer ? port(_serverPort) ?? 22 : 22),
            username: Value(ownServer ? text(_username) : null),
            authType: Value(ownServer && _authType != '' ? _authType : null),
            keyId: Value(ownServer && _authType == 'key' ? _keyId : null),
            encryptedPassword: Value(password),
            bindAddress: Value(text(_bindAddress) ?? '127.0.0.1'),
            bindPort: Value(port(_bindPort)),
            targetHost: Value(text(_targetHost)),
            targetPort: Value(port(_targetPort)),
            autoStart: Value(_autoStart),
            color: Value(_tunnel?.color),
            notes: Value(_notes.text),
            createdAt: Value(_tunnel?.createdAt ?? DateTime.now()),
          ),
        );
    if (mounted) widget.onClose();
  }

  Widget _portField(
    TextEditingController controller, {
    String label = 'Port',
    String? hint,
  }) => AppTextField(
    label: label,
    hint: hint,
    controller: controller,
    keyboardType: TextInputType.number,
    errorText: portError(controller.text),
    onChanged: (_) => setState(() {}),
  );

  Widget _addressAndPort(
    TextEditingController address,
    TextEditingController port, {
    String? addressHint,
    String? portHint,
  }) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: AppTextField(
          label: 'Address',
          hint: addressHint,
          controller: address,
        ),
      ),
      const SizedBox(width: 10),
      SizedBox(width: 104, child: _portField(port, hint: portHint)),
    ],
  );

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 12);
    final remote = _type == 'remote';
    return SidePanel(
      tile: const IconTile(Icons.lan_outlined),
      title: _tunnel == null ? 'New tunnel' : 'Edit tunnel',
      subtitle: 'Runs while Connexia is open',
      draft: () => [
        for (final controller in _controllers) controller.text,
        _type,
        _autoStart,
        _hostId,
        _authType,
        _keyId,
      ],
      onClose: widget.onClose,
      footer: [
        if (widget.onDelete != null)
          PanelDeleteButton(tooltip: 'Delete tunnel', onTap: widget.onDelete)
        else
          OutlinedButton(
            onPressed: widget.onClose,
            child: const Text('Cancel'),
          ),
        FilledButton(onPressed: _save, child: const Text('Save tunnel')),
      ],
      children: [
        PanelStep(
          number: 1,
          title: 'What it does',
          first: true,
          children: [
            AppTextField(
              label: 'Name',
              hint: 'Production database',
              controller: _name,
              autofocus: !isPhone(context),
              errorText: _nameError,
              onChanged: (_) => setState(() => _nameError = null),
            ),
            gap,
            ChoiceRow(
              options: _types,
              value: _type,
              onChanged: (value) => setState(() => _type = value),
            ),
            const SizedBox(height: 8),
            NoteText(_typeHelp(_type)),
          ],
        ),
        PanelStep(
          number: 2,
          title: 'Server',
          children: [
            SelectField<String?>(
              label: 'Host',
              icon: Icons.dns_outlined,
              value: _hostId,
              options: [
                const SelectOption(
                  null,
                  'Another server',
                  subtitle: 'Enter its address and sign-in below',
                ),
                for (final host in _hosts)
                  SelectOption(host.id, host.name, subtitle: hostLogin(host)),
              ],
              onChanged: (value) => setState(() => _hostId = value),
            ),
            if (_hostId == null) ...[
              gap,
              AppTextField(
                label: 'Server address',
                hint: 'server.example.com',
                controller: _serverAddress,
              ),
              gap,
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: AppTextField(
                      label: 'Username',
                      hint: 'root',
                      controller: _username,
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 104,
                    child: _portField(
                      _serverPort,
                      label: 'Server port',
                      hint: '22',
                    ),
                  ),
                ],
              ),
              gap,
              ChoiceRow(
                options: const [
                  ('password', 'Password', Icons.lock_outline),
                  ('key', 'Key', Icons.vpn_key_outlined),
                ],
                value: _authType,
                onChanged: (value) => setState(() => _authType = value),
              ),
              if (_authType == 'password') ...[
                gap,
                AppTextField(
                  label: 'Password',
                  hint: _tunnel?.encryptedPassword == null
                      ? null
                      : 'Saved. Type here to replace it',
                  controller: _password,
                  secret: true,
                ),
              ],
              if (_authType == 'key') ...[
                gap,
                KeySelectField(
                  value: _keyId,
                  identities: _identities,
                  onChanged: (value) => setState(() => _keyId = value),
                ),
              ],
            ],
          ],
        ),
        PanelStep(
          number: 3,
          title: 'Ports',
          children: [
            _PortGroup(remote ? 'Open on the server' : 'Open on your computer'),
            _addressAndPort(_bindAddress, _bindPort, portHint: 'Any free'),
            const SizedBox(height: 8),
            const NoteText(
              'Use 0.0.0.0 to let other computers in your network use it too.',
            ),
            if (_type != 'dynamic') ...[
              const SizedBox(height: 14),
              _PortGroup(
                remote
                    ? 'Send to your computer'
                    : 'Send to, seen from the server',
              ),
              _addressAndPort(
                _targetHost,
                _targetPort,
                addressHint: 'localhost',
                portHint: '5432',
              ),
            ],
          ],
        ),
        PanelStep(
          children: [
            SwitchRow(
              title: 'Start with the app',
              subtitle: 'Runs as soon as Connexia opens',
              value: _autoStart,
              onChanged: (value) => setState(() => _autoStart = value),
            ),
            const SizedBox(height: 14),
            AppTextField(
              label: 'Notes',
              hint: 'Anything worth remembering',
              controller: _notes,
              minLines: 3,
              maxLines: 8,
            ),
          ],
        ),
      ],
    );
  }
}

class _PortGroup extends StatelessWidget {
  const _PortGroup(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 9),
    child: Text(
      text,
      style: const TextStyle(fontSize: 13.5, fontWeight: mediumWeight),
    ),
  );
}
