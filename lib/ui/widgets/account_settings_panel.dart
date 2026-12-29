import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/sync/sync_controller.dart';
import '../theme/app_colors.dart';
import 'kit.dart';
import 'settings_box.dart';
import 'side_panel.dart';
import 'text_prompt_dialog.dart';

/// Settings > Account: signing in, sync, and what belongs to the account.
class AccountSettingsPanel extends ConsumerStatefulWidget {
  const AccountSettingsPanel({super.key});

  @override
  ConsumerState<AccountSettingsPanel> createState() =>
      _AccountSettingsPanelState();
}

class _AccountSettingsPanelState extends ConsumerState<AccountSettingsPanel> {
  bool _register = false;
  bool _leaving = false;
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _repeat = TextEditingController();
  final _code = TextEditingController();

  /// What is wrong with the form, before anything is sent.
  String? _problem;

  SyncController get _sync => ref.read(syncControllerProvider.notifier);

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _repeat.dispose();
    _code.dispose();
    super.dispose();
  }

  void _submit() {
    final email = _email.text.trim();
    final password = _password.text;
    final problem = email.isEmpty || password.isEmpty
        ? 'Enter your email address and password'
        : _register && password.length < 8
        ? 'The password needs at least 8 characters'
        : _register && password != _repeat.text
        ? 'The two passwords are not the same'
        : null;
    setState(() => _problem = problem);
    if (problem != null) return;
    if (_register) {
      _sync.register(email, password);
    } else {
      _sync.login(email, password);
    }
  }

  void _submitCode({required bool verifyingEmail}) {
    final code = _code.text.trim();
    if (code.isEmpty) return;
    _code.clear();
    if (verifyingEmail) {
      _sync.verifyEmail(code);
    } else {
      _sync.completeTotpLogin(code);
    }
  }

  Future<void> _changeServer(String current) async {
    final url = (await showTextPrompt(
      context,
      title: 'Sync server',
      label: 'Address',
      initial: current,
      hint: defaultSyncServerUrl,
      confirmLabel: 'Save',
      keyboardType: TextInputType.url,
    ))?.trim();
    if (url == null) return;
    _sync.setServerUrl(url.isEmpty ? defaultSyncServerUrl : url);
  }

  @override
  Widget build(BuildContext context) {
    final sync = ref.watch(syncControllerProvider);
    final error = _problem ?? sync.error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (error != null && error.isNotEmpty) ...[
          Notice(error, kind: PillKind.bad),
          const SizedBox(height: 12),
        ],
        if (sync.status == SyncStatus.signedIn)
          ..._account(sync)
        else if (sync.pendingVerification)
          _codeForm(
            sync,
            title: 'Check your email',
            text:
                'We sent a 6-digit code to '
                '${_email.text.trim().isEmpty ? 'you' : _email.text.trim()}. '
                'Enter it to finish your account.',
            action: 'Verify email',
            verifyingEmail: true,
          )
        else if (sync.totpChallenge)
          _codeForm(
            sync,
            title: 'Two-factor sign-in',
            text: 'Enter the 6-digit code from your authenticator app.',
            action: 'Sign in',
            verifyingEmail: false,
          )
        else
          ..._signIn(sync),
      ],
    );
  }

  List<Widget> _signIn(SyncState sync) {
    final server = sync.serverUrl.isEmpty
        ? defaultSyncServerUrl
        : sync.serverUrl;
    return [
      _FormBox(
        title: _register ? 'Create an account' : 'Sign in',
        text:
            'Optional. Keeps your hosts, keys and snippets the same on all '
            'your devices. They are encrypted here first, so the server '
            'cannot read them.',
        children: [
          AppTextField(
            label: 'Email',
            hint: 'you@example.com',
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.email],
          ),
          const SizedBox(height: 12),
          AppTextField(
            label: 'Password',
            helper: _register
                ? 'At least 8 characters. It also encrypts your data, so '
                      'nobody can restore it for you.'
                : null,
            controller: _password,
            secret: true,
            onSubmitted: (_) => _submit(),
          ),
          if (_register) ...[
            const SizedBox(height: 12),
            AppTextField(
              label: 'Password again',
              controller: _repeat,
              secret: true,
              onSubmitted: (_) => _submit(),
            ),
          ],
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: sync.busy ? null : _submit,
                child: Text(
                  sync.busy
                      ? 'Please wait'
                      : _register
                      ? 'Create account'
                      : 'Sign in',
                ),
              ),
              TextButton(
                onPressed: () => setState(() {
                  _register = !_register;
                  _problem = null;
                  _repeat.clear();
                }),
                child: Text(
                  _register ? 'I have an account' : 'Create an account',
                ),
              ),
            ],
          ),
        ],
      ),
      const SizedBox(height: 12),
      SettingsBox(
        children: [
          SettingsRow(
            title: 'Sync server',
            note: server,
            trailing: [
              if (server != defaultSyncServerUrl)
                ToolButton(
                  icon: Icons.restart_alt,
                  tooltip: 'Use the normal server again',
                  onTap: () => _sync.setServerUrl(defaultSyncServerUrl),
                ),
              OutlinedButton(
                style: smallButtonStyle(),
                onPressed: () => _changeServer(server),
                child: const Text('Change'),
              ),
            ],
          ),
        ],
      ),
    ];
  }

  Widget _codeForm(
    SyncState sync, {
    required String title,
    required String text,
    required String action,
    required bool verifyingEmail,
  }) {
    void submit() => _submitCode(verifyingEmail: verifyingEmail);
    return _FormBox(
      title: title,
      text: text,
      children: [
        _CodeField(controller: _code, onSubmitted: submit),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton(
              onPressed: sync.busy ? null : submit,
              child: Text(sync.busy ? 'Please wait' : action),
            ),
            if (verifyingEmail)
              OutlinedButton(
                onPressed: sync.busy ? null : _sync.resendVerification,
                child: const Text('Send a new code'),
              ),
            TextButton(
              onPressed: () {
                _code.clear();
                _sync.cancelPendingAuth();
              },
              child: const Text('Back'),
            ),
          ],
        ),
      ],
    );
  }

  List<Widget> _account(SyncState sync) {
    final blocked = sync.busy || _leaving;
    final synced = sync.lastSyncedAt;
    return [
      SettingsBox(
        children: [
          SettingsRow(
            leading: Avatar(sync.email ?? '', size: 40),
            title: sync.email ?? 'Your account',
            note: Uri.tryParse(sync.serverUrl)?.host ?? sync.serverUrl,
            trailing: [
              sync.emailVerified
                  ? const Pill('Email verified', kind: PillKind.ok)
                  : const Pill('Email not verified', kind: PillKind.warn),
            ],
          ),
          SettingsRow(
            title: 'Sync',
            note: sync.busy
                ? 'Syncing'
                : sync.pendingSync
                ? 'Saving your changes soon'
                : synced == null
                ? 'Nothing synced yet'
                : 'Last synced ${timeAgo(synced).toLowerCase()}',
            trailing: [
              OutlinedButton(
                style: smallButtonStyle(),
                onPressed: blocked ? null : _sync.syncNow,
                child: const Text('Sync now'),
              ),
            ],
          ),
        ],
      ),
      const SectionHeading('Security'),
      SettingsBox(
        children: [
          SettingsRow(
            title: 'Two-factor sign-in',
            note: sync.totpEnabled
                ? 'A code from your phone is needed to sign in'
                : 'Ask for a code from your phone when signing in',
            trailing: [
              if (sync.totpEnabled) const Pill('On', kind: PillKind.ok),
              OutlinedButton(
                style: smallButtonStyle(),
                onPressed: blocked
                    ? null
                    : sync.totpEnabled
                    ? _turnOffTwoFactor
                    : _turnOnTwoFactor,
                child: Text(sync.totpEnabled ? 'Turn off' : 'Turn on'),
              ),
            ],
          ),
        ],
      ),
      const SizedBox(height: 12),
      const NoteText(
        'Your data is encrypted on this device before it is sent. Changes are '
        'saved a few seconds after you make them, and changes from your other '
        'devices arrive every 2 minutes.',
      ),
      const SectionHeading('Leave'),
      SettingsBox(
        children: [
          SettingsRow(
            title: 'Sign out',
            note: 'Stops syncing on this device',
            trailing: [
              OutlinedButton(
                style: smallButtonStyle(),
                onPressed: blocked
                    ? null
                    : () => _leave(() => signOutOfSync(context, ref)),
                child: const Text('Sign out'),
              ),
            ],
          ),
          SettingsRow(
            title: 'Delete account',
            note: 'Removes the account and everything saved in it',
            trailing: [
              FilledButton(
                style: dangerButtonStyle().merge(smallButtonStyle()),
                onPressed: blocked ? null : _deleteAccount,
                child: const Text('Delete account'),
              ),
            ],
          ),
        ],
      ),
    ];
  }

  Future<void> _leave(Future<void> Function() action) async {
    setState(() => _leaving = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _leaving = false);
    }
  }

  Future<void> _deleteAccount() async {
    final email = ref.read(syncControllerProvider).email;
    final confirmed = await confirmDanger(
      context,
      title: 'Delete account?',
      message:
          'This removes the account${email == null ? '' : ' $email'} and '
          'everything saved in it from the server: hosts, keys, snippets and '
          'logs.\n\nThis cannot be undone.',
      action: 'Delete account',
    );
    if (confirmed && mounted) await _leave(_sync.deleteAccount);
  }

  Future<void> _turnOnTwoFactor() async {
    final setup = await _sync.enable2fa();
    if (setup == null || !mounted) return;
    final (secret, link) = setup;
    final done = await showDialog<bool>(
      context: context,
      builder: (_) => _TwoFactorDialog(
        title: 'Turn on two-factor sign-in',
        text:
            'Add this key to your authenticator app (Google Authenticator, '
            'Authy, 1Password), then enter the code it shows.',
        secret: secret,
        link: link,
        action: 'Turn on',
        onConfirm: _sync.confirm2fa,
      ),
    );
    if (done == true && mounted) {
      showMessage(context, 'Two-factor sign-in is on');
    }
  }

  Future<void> _turnOffTwoFactor() async {
    final done = await showDialog<bool>(
      context: context,
      builder: (_) => _TwoFactorDialog(
        title: 'Turn off two-factor sign-in',
        text: 'Enter the current code from your authenticator app to confirm.',
        action: 'Turn off',
        onConfirm: _sync.disable2fa,
      ),
    );
    if (done == true && mounted) {
      showMessage(context, 'Two-factor sign-in is off');
    }
  }
}

class _FormBox extends StatelessWidget {
  const _FormBox({
    required this.title,
    required this.text,
    required this.children,
  });

  final String title;
  final String text;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SettingsBox(
    children: [
      Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PanelTitle(title),
            const SizedBox(height: 5),
            NoteText(text),
            const SizedBox(height: 16),
            ...children,
          ],
        ),
      ),
    ],
  );
}

class _CodeField extends StatelessWidget {
  const _CodeField({
    required this.controller,
    required this.onSubmitted,
    this.error,
  });

  final TextEditingController controller;
  final VoidCallback onSubmitted;
  final String? error;

  @override
  Widget build(BuildContext context) => AppTextField(
    label: '6-digit code',
    hint: '123456',
    controller: controller,
    autofocus: true,
    keyboardType: TextInputType.number,
    autofillHints: const [AutofillHints.oneTimeCode],
    errorText: error,
    onSubmitted: (_) => onSubmitted(),
  );
}

class _TwoFactorDialog extends StatefulWidget {
  const _TwoFactorDialog({
    required this.title,
    required this.text,
    this.secret,
    this.link,
    required this.action,
    required this.onConfirm,
  });

  final String title;
  final String text;

  /// The key for the authenticator app, and the same as a link.
  final String? secret;
  final String? link;
  final String action;
  final Future<bool> Function(String code) onConfirm;

  @override
  State<_TwoFactorDialog> createState() => _TwoFactorDialogState();
}

class _TwoFactorDialogState extends State<_TwoFactorDialog> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final code = _code.text.trim();
    if (code.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = await widget.onConfirm(code);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _busy = false;
      _error =
          'That code is not right. Check your authenticator app and try again.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final secret = widget.secret;
    final link = widget.link;
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 400,
        child: OnCard(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                NoteText(widget.text),
                if (secret != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
                    decoration: BoxDecoration(
                      color: AppColors.code,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: SelectableText(
                            secret,
                            style: TextStyle(
                              fontFamily: 'JetBrainsMono',
                              fontSize: 12.5,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        ToolButton(
                          icon: Icons.content_copy_outlined,
                          tooltip: 'Copy the key',
                          onTap: () => copyText(context, secret, 'Key copied'),
                        ),
                      ],
                    ),
                  ),
                ],
                if (link != null) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      style: smallButtonStyle(),
                      onPressed: () => copyText(context, link, 'Link copied'),
                      icon: const Icon(Icons.link),
                      label: const Text('Copy as a setup link'),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                _CodeField(
                  controller: _code,
                  onSubmitted: _submit,
                  error: _error,
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(_busy ? 'Checking' : widget.action),
        ),
      ],
    );
  }
}

/// Signs out. When the server can't be reached it asks whether to do it on
/// this device only.
Future<void> signOutOfSync(BuildContext context, WidgetRef ref) async {
  final controller = ref.read(syncControllerProvider.notifier);
  if (await controller.signOut() || !context.mounted) return;
  final force = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text("The sync server can't be reached"),
      content: const Text(
        'Without it, the sign-in of this device stays valid on the server for '
        'up to 30 days. Sign out here anyway?',
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Sign out anyway'),
        ),
      ],
    ),
  );
  if (force == true) await controller.signOut(force: true);
}
