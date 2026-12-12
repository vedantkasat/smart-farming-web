import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/farm.dart';
import '../i18n.dart';
import '../theme.dart';

/// Team sign-in, the same as the web app's: Email/Password for the Group
/// B-18 accounts. The database rules let in only accounts on the members
/// list, so without signing in the app runs the offline demo.
///
/// Signed in, it shows the account and offers to sign out; otherwise it
/// opens the sign-in box. Afterwards a short note says whether live data came
/// back, and if not, why.
Future<void> showAccount(BuildContext context, Farm farm) async {
  final lang = farm.lang;
  if (farm.signedIn) {
    final out = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr(lang, 'signIn')),
        content: Text(tr(lang, 'signedInAs', {'email': farm.account})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr(lang, 'close'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr(lang, 'signOut'))),
        ],
      ),
    );
    if (out == true) await farm.signOut();
    return;
  }
  final ok = await showDialog<bool>(context: context, builder: (_) => SignInDialog(farm: farm));
  if (ok != true || !context.mounted) return;
  final note = farm.live ? tr(farm.lang, 'signedInAs', {'email': farm.account}) : farm.cloudErrorText(farm.lang);
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(note)));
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

  Future<void> _submit() async {
    if (_busy || !_filled) return;
    setState(() {
      _busy = true;
      _err = null;
    });
    final err = await widget.farm.signIn(_email.text, _pass.text);
    if (!mounted) return;
    if (err == null) {
      TextInput.finishAutofillContext();
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _busy = false;
      _err = err;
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
