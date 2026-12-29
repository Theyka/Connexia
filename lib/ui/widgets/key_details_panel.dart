import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:drift/drift.dart' show Value;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/db/database.dart';
import '../../core/sync/team_controller.dart';
import '../state/key_utils.dart';
import '../state/providers.dart';
import '../theme/app_colors.dart';
import 'kit.dart';
import 'side_panel.dart';

const _gap = SizedBox(height: 12);

/// The form for a key that already exists, saved here or not yet.
class KeyFormPanel extends ConsumerStatefulWidget {
  const KeyFormPanel({
    super.key,
    this.identity,
    required this.onClose,
    this.onDelete,
  });

  final Identity? identity;
  final VoidCallback onClose;
  final VoidCallback? onDelete;

  @override
  ConsumerState<KeyFormPanel> createState() => _KeyFormPanelState();
}

class _KeyFormPanelState extends ConsumerState<KeyFormPanel> {
  late final Identity? _identity = widget.identity;
  late final _name = TextEditingController(text: _identity?.name);
  final _privateKey = TextEditingController();

  /// The private key as it is saved.
  String _savedPem = '';
  late final _publicKey = TextEditingController(text: _identity?.publicKey);
  late final _certificate = TextEditingController(text: _identity?.certificate);
  final _passphrase = TextEditingController();

  late bool _loading = _identity != null;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final identity = _identity;
    if (identity == null) return;
    String? pem;
    try {
      pem = await ref.read(vaultProvider).decrypt(identity.encryptedKeyPem);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      if (pem != null) _privateKey.text = _savedPem = pem;
      _loading = false;
    });
  }

  @override
  void dispose() {
    for (final controller in [
      _name,
      _privateKey,
      _publicKey,
      _certificate,
      _passphrase,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _chooseFile() async {
    final result = await FilePicker.pickFiles(
      type: FileType.any,
      dialogTitle: 'Choose a private key',
    );
    final path = result?.files.firstOrNull?.path;
    if (path != null) await _loadFile(path);
  }

  Future<void> _loadFile(String path) async {
    try {
      final content = await File(path).readAsString();
      if (!mounted) return;
      setState(() {
        _error = null;
        _privateKey.text = content;
        if (_publicKey.text.trim().isEmpty) {
          _publicKey.text = publicKeyFromPem(content) ?? '';
        }
      });
    } catch (e) {
      if (mounted) showMessage(context, 'Could not read the file: $e');
    }
  }

  Future<void> _save() async {
    final pem = _privateKey.text.trim();
    if (pem.isEmpty) {
      setState(() => _error = 'Paste a private key or choose a file');
      return;
    }
    final vault = ref.read(vaultProvider);
    final db = ref.read(appDatabaseProvider);
    final workspaceId = ref.read(activeWorkspaceIdProvider);
    final name = _name.text.trim();
    final publicKey = _publicKey.text.trim();
    final certificate = _certificate.text.trim();
    final passphrase = _passphrase.text;

    await db.upsertIdentity(
      IdentitiesCompanion(
        id: Value(_identity?.id ?? const Uuid().v4()),
        workspaceId: _identity != null
            ? const Value.absent()
            : Value(workspaceId),
        name: Value(name.isEmpty ? 'SSH key' : name),
        encryptedKeyPem: Value(await vault.encrypt(pem)),
        publicKey: Value(publicKey),
        certificate: Value(certificate),
        encryptedPassphrase: passphrase.isNotEmpty
            ? Value(await vault.encrypt(passphrase))
            : _identity?.encryptedPassphrase == null
            ? const Value(null)
            : const Value.absent(),
      ),
    );
    if (mounted) widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    final identity = _identity;
    final drop = _DropArea(onChoose: _chooseFile, onFile: _loadFile);
    final extra = [
      AppTextField(
        label: 'Public key',
        optional: true,
        hint: 'ssh-ed25519 AAAA...',
        controller: _publicKey,
        mono: true,
        minLines: 4,
        maxLines: 8,
      ),
      _gap,
      AppTextField(
        label: 'Certificate',
        optional: true,
        controller: _certificate,
        mono: true,
        minLines: 4,
        maxLines: 8,
      ),
    ];
    return SidePanel(
      tile: const IconTile(Icons.vpn_key_outlined),
      title: identity?.name ?? 'Add a key',
      subtitle: identity == null
          ? 'A key you already have'
          : [
              keyTypeOf(identity.publicKey),
              identity.comment,
            ].where((text) => text.isNotEmpty).join(', '),
      draft: () => [
        _name.text,
        _privateKey.text == _savedPem,
        _publicKey.text,
        _certificate.text,
        _passphrase.text,
      ],
      onClose: widget.onClose,
      footer: [
        if (widget.onDelete != null)
          PanelDeleteButton(tooltip: 'Delete key', onTap: widget.onDelete)
        else
          OutlinedButton(
            onPressed: widget.onClose,
            child: const Text('Cancel'),
          ),
        FilledButton(
          onPressed: _loading ? null : _save,
          child: const Text('Save key'),
        ),
      ],
      children: [
        PanelStep(
          first: true,
          children: [
            AppTextField(
              label: 'Name',
              hint: 'Work laptop',
              controller: _name,
              autofocus: identity == null && !isPhone(context),
            ),
            _gap,
            if (identity == null) ...[drop, _gap],
            AppTextField(
              label: 'Private key',
              hint: '-----BEGIN OPENSSH PRIVATE KEY-----',
              controller: _privateKey,
              mono: true,
              minLines: 8,
              maxLines: 14,
              errorText: _error,
              onChanged: (_) => setState(() => _error = null),
            ),
            _gap,
            AppTextField(
              label: 'Passphrase',
              optional: true,
              hint: identity?.encryptedPassphrase == null
                  ? null
                  : 'Saved. Type here to replace it',
              helper: 'Only if the private key is protected with one',
              controller: _passphrase,
              secret: true,
            ),
          ],
        ),
        if (identity == null)
          MoreOptions(summary: 'Public key, certificate', children: extra)
        else
          PanelStep(children: [...extra, _gap, drop]),
      ],
    );
  }
}

/// Files can be dropped here; a click opens the file dialog.
class _DropArea extends StatefulWidget {
  const _DropArea({required this.onChoose, required this.onFile});

  final VoidCallback onChoose;
  final ValueChanged<String> onFile;

  @override
  State<_DropArea> createState() => _DropAreaState();
}

class _DropAreaState extends State<_DropArea> {
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    return DropTarget(
      onDragEntered: (_) => setState(() => _dragging = true),
      onDragExited: (_) => setState(() => _dragging = false),
      onDragDone: (detail) {
        setState(() => _dragging = false);
        final file = detail.files.firstOrNull;
        if (file != null) widget.onFile(file.path);
      },
      child: InkWell(
        onTap: widget.onChoose,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
          decoration: BoxDecoration(
            color: _dragging ? AppColors.nav : AppColors.field,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: _dragging ? AppColors.hi : AppColors.edge,
              width: _dragging ? 1.6 : 1,
            ),
          ),
          child: Column(
            children: [
              Icon(
                Icons.upload_file,
                size: 22,
                color: _dragging ? AppColors.accent : AppColors.textSecondary,
              ),
              const SizedBox(height: 6),
              Text(
                'Choose a key file',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              const NoteText('or drop it here'),
            ],
          ),
        ),
      ),
    );
  }
}

/// Makes a new key pair.
class KeyGeneratePanel extends ConsumerStatefulWidget {
  const KeyGeneratePanel({
    super.key,
    required this.onClose,
    required this.onGenerated,
  });

  final VoidCallback onClose;
  final ValueChanged<String> onGenerated;

  @override
  ConsumerState<KeyGeneratePanel> createState() => _KeyGeneratePanelState();
}

class _KeyGeneratePanelState extends ConsumerState<KeyGeneratePanel> {
  final _name = TextEditingController();
  final _passphrase = TextEditingController();
  final _rounds = TextEditingController(text: '100');

  GenKeyType _type = GenKeyType.ed25519;
  int _ecdsaCurve = 521;
  int _rsaBits = 4096;
  int _mlDsaParam = 87;
  String _cipher = 'aes256-ctr';
  bool _savePassphrase = true;
  bool _creating = false;

  @override
  void dispose() {
    _name.dispose();
    _passphrase.dispose();
    _rounds.dispose();
    super.dispose();
  }

  String? get _roundsError =>
      _type == GenKeyType.ed25519 &&
          (int.tryParse(_rounds.text.trim()) ?? 0) < 1
      ? 'Enter a number above 0'
      : null;

  Future<void> _create() async {
    if (_roundsError != null) return;
    if (_type == GenKeyType.mlDsa) {
      showMessage(
        context,
        'ML-DSA keys need OpenSSH 9.9 or newer, which is not installed on '
        'this computer.',
        seconds: 5,
      );
      return;
    }

    setState(() => _creating = true);
    try {
      final name = _name.text.trim();
      final passphrase = _passphrase.text;
      final vault = ref.read(vaultProvider);
      final db = ref.read(appDatabaseProvider);
      final workspaceId = ref.read(activeWorkspaceIdProvider);
      final key = await generateSshKey(
        type: _type,
        bitSize: switch (_type) {
          GenKeyType.ecdsa => _ecdsaCurve,
          GenKeyType.rsa => _rsaBits,
          _ => null,
        },
        rounds: _type == GenKeyType.ed25519
            ? int.tryParse(_rounds.text.trim())
            : null,
        passphrase: passphrase.isEmpty ? null : passphrase,
        cipher: _cipher,
        comment: name.isEmpty ? 'connexia' : name,
      );
      final id = const Uuid().v4();
      await db.upsertIdentity(
        IdentitiesCompanion.insert(
          id: id,
          workspaceId: Value(workspaceId),
          name: name.isEmpty ? '${_type.label} key' : name,
          encryptedKeyPem: await vault.encrypt(key.privatePem),
          encryptedPassphrase: Value(
            _savePassphrase && passphrase.isNotEmpty
                ? await vault.encrypt(passphrase)
                : null,
          ),
          comment: Value('${_type.label} (generated)'),
          publicKey: Value(key.publicKey),
        ),
      );
      if (mounted) widget.onGenerated(id);
    } catch (e) {
      if (!mounted) return;
      showMessage(
        context,
        e is GenKeyException ? e.message : 'Could not create the key: $e',
        seconds: 6,
      );
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  Widget _sizes(
    String label,
    List<int> sizes,
    int value,
    ValueChanged<int> onChanged,
  ) => LabeledField(
    label: label,
    child: ChoiceRow(
      options: [for (final size in sizes) (size, '$size', null)],
      value: value,
      onChanged: (value) => setState(() => onChanged(value)),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return SidePanel(
      tile: const IconTile(Icons.vpn_key_outlined),
      title: 'Create key',
      subtitle: 'Made on this device and saved encrypted',
      draft: () => [_name.text, _passphrase.text],
      onClose: widget.onClose,
      footer: [
        OutlinedButton(onPressed: widget.onClose, child: const Text('Cancel')),
        FilledButton(
          onPressed: _creating ? null : _create,
          child: Text(_creating ? 'Creating' : 'Create key'),
        ),
      ],
      children: [
        PanelStep(
          number: 1,
          title: 'Key',
          first: true,
          children: [
            AppTextField(
              label: 'Name',
              optional: true,
              hint: 'Work laptop',
              controller: _name,
              autofocus: !isPhone(context),
            ),
            _gap,
            ChoiceRow(
              options: [
                for (final type in GenKeyType.values) (type, type.label, null),
              ],
              value: _type,
              onChanged: (value) => setState(() => _type = value),
            ),
            const SizedBox(height: 8),
            NoteText(_type.info),
          ],
        ),
        PanelStep(
          number: 2,
          title: 'Protection',
          children: [
            AppTextField(
              label: 'Passphrase',
              optional: true,
              hint: 'Leave empty for no passphrase',
              controller: _passphrase,
              secret: true,
            ),
            const SizedBox(height: 14),
            SwitchRow(
              title: 'Save passphrase',
              subtitle: 'So you are not asked for it when connecting',
              value: _savePassphrase,
              onChanged: (value) => setState(() => _savePassphrase = value),
            ),
          ],
        ),
        MoreOptions(
          summary: 'Size, encryption',
          children: [
            switch (_type) {
              GenKeyType.ed25519 => AppTextField(
                label: 'Rounds',
                helper:
                    'More rounds make a passphrase harder to guess, but '
                    'slower to check',
                controller: _rounds,
                keyboardType: TextInputType.number,
                errorText: _roundsError,
                onChanged: (_) => setState(() {}),
              ),
              GenKeyType.ecdsa => _sizes(
                'Size',
                const [521, 384, 256],
                _ecdsaCurve,
                (value) => _ecdsaCurve = value,
              ),
              GenKeyType.rsa => _sizes(
                'Size',
                const [4096, 2048, 1024],
                _rsaBits,
                (value) => _rsaBits = value,
              ),
              GenKeyType.mlDsa => _sizes(
                'Strength',
                const [87, 65, 44],
                _mlDsaParam,
                (value) => _mlDsaParam = value,
              ),
            },
            _gap,
            LabeledField(
              label: 'Encryption',
              child: ChoiceRow(
                options: [
                  for (final cipher in genKeyCiphers)
                    (cipher.sshName, cipher.label, null),
                ],
                value: _cipher,
                onChanged: (value) => setState(() => _cipher = value),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
