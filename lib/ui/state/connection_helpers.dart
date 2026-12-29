import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database.dart';
import '../../core/host_protocol.dart';
import '../../core/ssh/host_credentials.dart';
import '../../core/ssh/session_manager.dart';
import '../widgets/kit.dart';
import '../widgets/side_panel.dart';
import '../widgets/text_prompt_dialog.dart';
import 'nav.dart';
import 'providers.dart';

export '../../core/ssh/host_credentials.dart' show ResolvedCredentials;

Future<ResolvedCredentials?> resolveCredentials(WidgetRef ref, Host host) =>
    resolveHostCredentials(
      ref.read(appDatabaseProvider),
      ref.read(vaultProvider),
      host,
    );

Future<void> connectSavedHost(BuildContext context, WidgetRef ref, Host host) =>
    _connectSavedHost(context, ref, host);

Future<(List<String>, String?)> resolveKeyMaterial(
  WidgetRef ref,
  String? identityId,
) async {
  if (identityId == null) return (const <String>[], null);
  final db = ref.read(appDatabaseProvider);
  final vault = ref.read(vaultProvider);
  final identity = await db.findIdentityById(identityId);
  if (identity == null) return (const <String>[], null);
  final pem = await vault.decrypt(identity.encryptedKeyPem);
  String? passphrase;
  if (identity.encryptedPassphrase != null) {
    passphrase = await vault.decrypt(identity.encryptedPassphrase!);
  }
  return ([pem], passphrase);
}

/// Opens a graphical (RDP/VNC) session and switches to the remote desktop
/// section.
void openGraphicalSession(
  WidgetRef ref, {
  required String title,
  required HostProtocol protocol,
  required String address,
  required int port,
  String? username,
  String? password,
  String? domain,
}) {
  ref
      .read(remoteManagerProvider)
      .open(
        title: title,
        protocol: protocol,
        address: address,
        port: port,
        username: username,
        password: password,
        domain: domain,
      );
  ref.read(appSectionProvider.notifier).state = AppSection.remotes;
  ref.read(liveSessionViewProvider.notifier).state = true;
}

/// One-time-per-host acknowledgement before connecting to an unencrypted
/// protocol (for example Telnet, which sends credentials in plain text).
Future<bool> confirmInsecureProtocol(
  BuildContext context,
  WidgetRef ref,
  HostProtocol protocol,
  String keySuffix,
) async {
  if (protocol.isEncrypted) return true;

  final db = ref.read(appDatabaseProvider);
  final key = 'insecureConnectAck:${protocol.id}:$keySuffix';
  if (await db.getSetting(key) == 'true') return true;

  if (!context.mounted) return false;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('${protocol.label} is not encrypted'),
      content: Text(
        '${protocol.label} sends everything you type, including passwords, '
        'as plain text. Only go on if you trust the network and the host.',
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Connect anyway'),
        ),
      ],
    ),
  );

  if (confirmed == true) {
    await db.setSetting(key, 'true');
    return true;
  }
  return false;
}

Future<void> _connectSavedHost(
  BuildContext context,
  WidgetRef ref,
  Host host,
) async {
  final protocol = HostProtocol.fromId(host.protocol);

  if (protocol.isGraphical) {
    final resolved = await resolveCredentials(ref, host);
    var username = resolved?.username;
    var password = resolved?.password;

    final needsUsername =
        protocol == HostProtocol.rdp && (username == null || username.isEmpty);
    final needsPassword = password == null || password.isEmpty;

    if (needsUsername) {
      if (!context.mounted) return;
      final result = await promptCredentials(context, ref, host);
      if (result == null || !context.mounted) return;
      username = result.username;
      password = result.password;
    } else if (needsPassword) {
      if (!context.mounted) return;
      final secret = await promptSecret(
        context,
        title: 'Password for ${host.name}',
        label: 'Password',
      );
      if (secret == null || !context.mounted) return;
      password = secret;
    }

    final db = ref.read(appDatabaseProvider);
    await db.updateHostLastConnected(host.id, DateTime.now());
    openGraphicalSession(
      ref,
      title: host.name,
      protocol: protocol,
      address: host.address,
      port: host.port,
      username: username,
      password: password,
      domain: host.domain,
    );
    return;
  }

  if (!await confirmInsecureProtocol(context, ref, protocol, host.id)) return;
  if (!context.mounted) return;

  final db = ref.read(appDatabaseProvider);
  await db.updateHostLastConnected(host.id, DateTime.now());

  String? username;
  String? password;
  String? keyId;

  if (protocol == HostProtocol.ssh) {
    final resolved = await resolveCredentials(ref, host);
    username = resolved?.username;
    password = resolved?.password;
    keyId = resolved?.keyId;

    if (username == null || username.isEmpty) {
      if (!context.mounted) return;
      final result = await promptCredentials(context, ref, host);
      if (result == null || !context.mounted) return;
      username = result.username;
      password = result.password;
    }
  }

  ref
      .read(sessionManagerProvider)
      .openSession(
        HostConnectionRequest(
          displayName: host.name,
          address: host.address,
          port: host.port,
          username: username ?? '',
          password: password,
          identityId: keyId,
          os: host.os,
          protocol: host.protocol,
          domain: host.domain,
        ),
      );

  ref.read(appSectionProvider.notifier).state = AppSection.terminals;
  ref.read(liveSessionViewProvider.notifier).state = true;
}

class PromptResult {
  final String username;
  final String password;

  const PromptResult(this.username, this.password);
}

Future<PromptResult?> promptCredentials(
  BuildContext context,
  WidgetRef ref,
  Host host,
) async {
  return showDialog<PromptResult>(
    context: context,
    builder: (context) => _CredentialsDialog(hostName: host.name),
  );
}

class _CredentialsDialog extends StatefulWidget {
  const _CredentialsDialog({required this.hostName});

  final String hostName;

  @override
  State<_CredentialsDialog> createState() => _CredentialsDialogState();
}

class _CredentialsDialogState extends State<_CredentialsDialog> {
  final _username = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  void _submit() {
    final username = _username.text.trim();
    if (username.isEmpty) return;
    Navigator.of(context).pop(PromptResult(username, _password.text));
  }

  @override
  Widget build(BuildContext context) {
    return OnCard(
      child: AlertDialog(
        title: Text('Sign in to ${widget.hostName}'),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('No username is saved for this host.'),
                const SizedBox(height: 14),
                AppTextField(
                  label: 'Username',
                  controller: _username,
                  autofocus: true,
                  textInputAction: TextInputAction.next,
                ),
                const SizedBox(height: 14),
                AppTextField(
                  label: 'Password',
                  controller: _password,
                  secret: true,
                  onSubmitted: (_) => _submit(),
                ),
              ],
            ),
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(onPressed: _submit, child: const Text('Connect')),
        ],
      ),
    );
  }
}

Future<String?> promptSecret(
  BuildContext context, {
  required String title,
  required String label,
}) => showTextPrompt(
  context,
  title: title,
  label: label,
  confirmLabel: 'Connect',
  obscure: true,
  requireText: true,
);
