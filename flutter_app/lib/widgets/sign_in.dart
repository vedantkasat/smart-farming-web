import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/farm.dart';
import '../i18n.dart';
import '../screens/profile.dart';
import '../theme.dart';

/// Team sign-in, the same as the web app's: Google, email and password, or a
/// new email account. Any account can sign in, but the database rules let in
/// only accounts on the members list, so everyone else runs the offline demo
/// and sees their account ID (on the profile page) to send to the team.
///
/// Signed in, it opens the profile page; otherwise the sign-in box.
/// Afterwards a short note says whether live data came back; an account that
/// is not on the list gets the profile page, which shows its ID.
Future<void> showAccount(BuildContext context, Farm farm) async {
  if (farm.signedIn) return openProfile(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => SignInDialog(farm: farm),
  );
  if (ok != true || !context.mounted) return;
  if (farm.signedIn && farm.cloudDenied) return openProfile(context);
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
  String? _err, _info;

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

  /// "Forgot password?": emails a reset link to the address typed above.
  Future<void> _forgot() async {
    if (_busy) return;
    final email = _email.text.trim();
    if (email.isEmpty) {
      setState(() {
        _err = 'resetNeedEmail';
        _info = null;
      });
      return;
    }
    setState(() {
      _busy = true;
      _err = null;
      _info = null;
    });
    final err = await widget.farm.sendPasswordReset(email);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _err = err;
      _info = err == null ? tr(widget.farm.lang, 'resetSent', {'email': email}) : null;
    });
  }

  Future<void> _run(Future<String?> Function() f, {bool needsFields = true}) async {
    if (_busy || (needsFields && !_filled)) return;
    setState(() {
      _busy = true;
      _err = null;
      _info = null;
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
              Text(
                tr(lang, 'orEmail'),
                textAlign: TextAlign.center,
                style: Furrow.body(13, color: Furrow.muted),
              ),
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
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  key: const ValueKey('signin-forgot'),
                  onPressed: _busy ? null : _forgot,
                  child: Text(tr(lang, 'forgotPassword')),
                ),
              ),
              if (_info != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _info!,
                    key: const ValueKey('signin-info'),
                    style: Furrow.body(13, color: Furrow.green),
                  ),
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
