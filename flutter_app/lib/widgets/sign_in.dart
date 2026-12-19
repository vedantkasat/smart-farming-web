import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/farm.dart';
import '../i18n.dart';
import '../theme.dart';

/// Team sign-in, the same as the web app's: Google, email and password, or a
/// new email account. Any account can sign in, but the database rules let in
/// only accounts on the members list, so everyone else runs the offline demo
/// and sees their account ID to send to the team.
///
/// Signed in, it shows the account and offers to sign out; otherwise it
/// opens the sign-in box. Afterwards a short note says whether live data came
/// back; an account that is not on the list gets the account box with its ID.
Future<void> showAccount(BuildContext context, Farm farm) async {
  if (farm.signedIn) {
    final out = await showDialog<bool>(context: context, builder: (_) => AccountDialog(farm: farm));
    if (out == true) await farm.signOut();
    return;
  }
  final ok = await showDialog<bool>(context: context, builder: (_) => SignInDialog(farm: farm));
  if (ok != true || !context.mounted) return;
  if (farm.signedIn && farm.cloudDenied) return showAccount(context, farm);
  final note = farm.live ? tr(farm.lang, 'signedInAs', {'email': farm.account}) : farm.cloudErrorText(farm.lang);
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(note)));
}

/// The signed-in account: who it is, whether it gets live data, and, when it
/// is not on the members list, its account ID with a copy button.
class AccountDialog extends StatefulWidget {
  const AccountDialog({super.key, required this.farm});
  final Farm farm;

  @override
  State<AccountDialog> createState() => _AccountDialogState();
}

class _AccountDialogState extends State<AccountDialog> {
  bool _copied = false, _busy = false;
  String? _err;

  Future<void> _delete() async {
    final farm = widget.farm, lang = farm.lang;
    final sure = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        content: Text(tr(lang, 'deleteConfirm', {'email': farm.account})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr(lang, 'cancel'))),
          FilledButton(
            key: const ValueKey('account-delete-yes'),
            onPressed: () => Navigator.pop(c, true),
            child: Text(tr(lang, 'deleteAccount')),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() => _busy = true);
    final err = await farm.deleteAccount();
    if (!mounted) return;
    if (err == null) {
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.pop(context, false);
      messenger?.showSnackBar(SnackBar(content: Text(tr(lang, 'accountDeleted'))));
      return;
    }
    setState(() {
      _busy = false;
      _err = err;
    });
  }

  @override
  Widget build(BuildContext context) {
    final farm = widget.farm, lang = farm.lang, id = farm.accountId;
    final notMember = farm.cloudDenied;
    return AlertDialog(
      title: Text(tr(lang, 'signIn')),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr(lang, 'signedInAs', {'email': farm.account})),
            if (farm.live) ...[const SizedBox(height: 8), Text(tr(lang, 'acctLive'), style: Furrow.body(13, color: Furrow.muted))],
            if (notMember) ...[
              const SizedBox(height: 8),
              Text(farm.cloudErrorText(lang), style: Furrow.body(13)),
              if (id != null) ...[
                const SizedBox(height: 12),
                Text(tr(lang, 'accountIdNote'), style: Furrow.body(13, color: Furrow.muted)),
                const SizedBox(height: 4),
                SelectableText(id, key: const ValueKey('account-id'), style: Furrow.mono(13)),
              ],
            ],
            if (_err != null) ...[
              const SizedBox(height: 12),
              Semantics(liveRegion: true, child: Text(tr(lang, _err!), style: Furrow.body(13, color: Furrow.error))),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('account-delete'),
          onPressed: _busy ? null : _delete,
          child: Text(tr(lang, 'deleteAccount')),
        ),
        if (notMember && id != null)
          TextButton(
            key: const ValueKey('account-copy'),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: id));
              if (mounted) setState(() => _copied = true);
            },
            child: Text(tr(lang, _copied ? 'copied' : 'copyId')),
          ),
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr(lang, 'close'))),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(tr(lang, 'signOut'))),
      ],
    );
  }
}

class SignInDialog extends StatefulWidget {
  const SignInDialog({super.key, required this.farm});
  final Farm farm;

  @override
  State<SignInDialog> createState() => SignInDialogState();
}

class SignInDialogState extends State<SignInDialog> {
  final _email = TextEditingController(), _pass = TextEditingController();
  bool _busy = false;
  String? _err;

  bool get _filled => _email.text.trim().isNotEmpty && _pass.text.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _email.addListener(_changed);
    _pass.addListener(_changed);
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    _email.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _submit() => _run(() => widget.farm.signIn(_email.text, _pass.text));
  Future<void> _create() => _run(() => widget.farm.createAccount(_email.text, _pass.text));
  Future<void> _google() => _run(widget.farm.signInWithGoogle, needsFields: false);

  Future<void> _run(Future<String?> Function() f, {bool needsFields = true}) async {
    if (_busy || (needsFields && !_filled)) return;
    setState(() {
      _busy = true;
      _err = null;
    });
    final err = await f();
    if (!mounted) return;
    if (err == null) {
      if (needsFields) TextInput.finishAutofillContext();
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _busy = false;
      _err = err == Farm.cancelled ? null : err;
    });
  }

  @override
  Widget build(BuildContext context) {
    final lang = widget.farm.lang;
    return AlertDialog(
      title: Text(tr(lang, 'signIn')),
      content: SizedBox(
        width: 360,
        child: AutofillGroup(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr(lang, 'loginNote'), style: Furrow.body(13, color: Furrow.muted)),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                key: const ValueKey('signin-google'),
                onPressed: _busy ? null : _google,
                icon: const Icon(Icons.account_circle_outlined, size: 20),
                label: Text(tr(lang, 'signInGoogle')),
              ),
              const SizedBox(height: 8),
              Text(tr(lang, 'orEmail'), textAlign: TextAlign.center, style: Furrow.body(13, color: Furrow.muted)),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('signin-email'),
                controller: _email,
                enabled: !_busy,
                autofocus: true,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autocorrect: false,
                enableSuggestions: false,
                autofillHints: const [AutofillHints.email, AutofillHints.username],
                decoration: InputDecoration(labelText: tr(lang, 'email')),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('signin-password'),
                controller: _pass,
                enabled: !_busy,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.password],
                decoration: InputDecoration(labelText: tr(lang, 'password')),
                onSubmitted: (_) => _submit(),
              ),
              if (_err != null) ...[
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Text(tr(lang, _err!), style: Furrow.body(13, color: Furrow.error)),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: Text(tr(lang, 'cancel'))),
        TextButton(
          key: const ValueKey('signin-create'),
          onPressed: _busy || !_filled ? null : _create,
          child: Text(tr(lang, 'createAccount')),
        ),
        FilledButton(
          key: const ValueKey('signin-go'),
          onPressed: _busy || !_filled ? null : _submit,
          child: _busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(tr(lang, 'signInBtn')),
        ),
      ],
    );
  }
}
