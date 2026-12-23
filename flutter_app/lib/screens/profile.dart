import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/farm.dart';
import '../i18n.dart';
import '../main.dart';
import '../theme.dart';
import '../version.dart';
import '../widgets/common.dart';

/// Opens the signed-in account's profile as a full page.
Future<void> openProfile(BuildContext context) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => const ProfilePage(),
    settings: const RouteSettings(name: 'profile'),
  ),
);

/// Where the privacy policy is published (privacy.html in the repo).
const privacyUrl = 'https://vedantkasat.github.io/smart-farming-web/privacy.html';

/// Two letters for the round badge: the first letters of the first two words
/// of the name, or the first letter of the email. Works for Devanagari too.
String initialsOf(String? name, String? email) {
  final words = (name ?? '').trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isNotEmpty) {
    return words.take(2).map((w) => w.characters.first.toUpperCase()).join();
  }
  final e = (email ?? '').trim();
  return e.isEmpty ? '?' : e.characters.first.toUpperCase();
}

/// The name the app calls the account by: its display name, or the part of
/// its email before the @.
String shownName(Farm f) => f.displayName ?? (f.account ?? '').split('@').first;

/// dd/mm/yyyy, the way dates are written in India, in every language.
String fmtDate(DateTime? d) {
  if (d == null) return '--';
  final l = d.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(l.day)}/${two(l.month)}/${l.year}';
}

/// The access an account has, as a translation key and a chip kind.
(String, ChipKind) accessOf(Farm f) {
  if (f.connecting) return ('accessChecking', ChipKind.plain);
  if (f.live) return ('accessMember', ChipKind.ok);
  if (f.cloudDenied && f.signedIn) return ('accessNotMember', ChipKind.warn);
  return ('accessUnknown', ChipKind.plain);
}

class Monogram extends StatelessWidget {
  const Monogram({super.key, required this.text, this.size = 64});
  final String text;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Furrow.accent,
        shape: BoxShape.circle,
        border: Border.all(color: Furrow.ink, width: size >= 48 ? 1.5 : 1),
      ),
      child: Text(text, style: Furrow.display(size * .38).copyWith(letterSpacing: 0, height: 1)),
    ),
  );
}

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context) {
    final f = FarmScope.of(context), lang = f.lang;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => Navigator.maybePop(context)),
        automaticallyImplyLeading: false,
        titleSpacing: 0,
        title: Text(tr(lang, 'profile')),
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(wide ? 32 : 16, 24, wide ? 32 : 16, 64),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1040),
              child: f.signedIn ? _Profile(farm: f) : _SignedOut(farm: f),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shown if the account signed out (or was deleted) while the page was open.
class _SignedOut extends StatelessWidget {
  const _SignedOut({required this.farm});
  final Farm farm;

  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(tr(farm.lang, 'profileNotSignedIn'), style: Furrow.body(15)),
        const SizedBox(height: 16),
        FilledButton(onPressed: () => Navigator.maybePop(context), child: Text(tr(farm.lang, 'back'))),
      ],
    ),
  );
}

class _Profile extends StatelessWidget {
  const _Profile({required this.farm});
  final Farm farm;

  @override
  Widget build(BuildContext context) {
    final left = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _IdentityCard(farm: farm),
        const SizedBox(height: 16),
        _NameForm(farm: farm),
      ],
    );
    final right = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _LanguagePanel(farm: farm),
        const SizedBox(height: 16),
        _PasswordPanel(farm: farm),
        const SizedBox(height: 16),
        _SessionPanel(farm: farm),
        const SizedBox(height: 16),
        _AboutPanel(farm: farm),
      ],
    );
    return Columns([(7, left), (5, right)]);
  }
}

/// The signature "field record" card, here for the person: who they are,
/// how they sign in and what the account may do.
class _IdentityCard extends StatefulWidget {
  const _IdentityCard({required this.farm});
  final Farm farm;

  @override
  State<_IdentityCard> createState() => _IdentityCardState();
}

class _IdentityCardState extends State<_IdentityCard> {
  bool _copied = false;

  @override
  Widget build(BuildContext context) {
    final f = widget.farm, lang = f.lang, id = f.accountId ?? '';
    final (accessKey, accessKind) = accessOf(f);
    final provider = switch (f.provider) {
      'google.com' => tr(lang, 'provGoogle'),
      'password' => tr(lang, 'provEmail'),
      _ => '--',
    };
    final mono = Furrow.mono(14);
    return EntryCard(
      head: Text(tr(lang, 'profile')),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
          child: Row(
            children: [
              Monogram(text: initialsOf(f.displayName, f.account)),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      shownName(f),
                      key: const ValueKey('profile-name'),
                      style: Furrow.display(26),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    SelectableText(
                      f.account ?? '',
                      key: const ValueKey('profile-email'),
                      style: Furrow.mono(14, color: Furrow.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              RuledRow(
                top: true,
                label: Text(tr(lang, 'access')),
                value: StatusChip(tr(lang, accessKey), kind: accessKind, key: const ValueKey('profile-access')),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 4),
                child: Text(f.live ? tr(lang, 'memberBody') : f.cloudErrorText(lang), style: Furrow.body(13.5, color: Furrow.muted)),
              ),
              if (f.cloudDenied) Text(tr(lang, 'accountIdNote'), style: Furrow.body(13.5, color: Furrow.muted)),
              // The ID is long and must be readable whole, so it gets a line of its own.
              Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: Furrow.rule)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(tr(lang, 'accountId'), style: Furrow.body(15))),
                        TextButton(
                          key: const ValueKey('account-copy'),
                          onPressed: () async {
                            await Clipboard.setData(ClipboardData(text: id));
                            if (mounted) setState(() => _copied = true);
                          },
                          child: Text(tr(lang, _copied ? 'copied' : 'copyId')),
                        ),
                      ],
                    ),
                    SelectableText(id, key: const ValueKey('account-id'), style: Furrow.mono(13)),
                  ],
                ),
              ),
              RuledRow(
                label: Text(tr(lang, 'signedInWith')),
                value: Text(provider, style: Furrow.body(14)),
              ),
              if (f.provider == 'password')
                RuledRow(
                  label: Text(tr(lang, 'email')),
                  value: StatusChip(
                    tr(lang, f.emailVerified ? 'emailVerified' : 'emailNotVerified'),
                    kind: f.emailVerified ? ChipKind.ok : ChipKind.plain,
                  ),
                ),
              RuledRow(
                label: Text(tr(lang, 'accountCreated')),
                value: Text(fmtDate(f.createdAt), style: mono),
              ),
              RuledRow(
                label: Text(tr(lang, 'lastSignIn')),
                value: Text(fmtDate(f.lastSignInAt), style: mono),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _NameForm extends StatefulWidget {
  const _NameForm({required this.farm});
  final Farm farm;

  @override
  State<_NameForm> createState() => _NameFormState();
}

class _NameFormState extends State<_NameForm> {
  late final _name = TextEditingController(text: widget.farm.displayName ?? '');
  bool _busy = false;
  String? _err;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final f = widget.farm;
    if (_busy) return;
    if (Farm.cleanName(_name.text) == null) {
      setState(() => _err = 'nameInvalid');
      return;
    }
    setState(() {
      _busy = true;
      _err = null;
    });
    final err = await f.setDisplayName(_name.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _err = err;
      if (err == null) _name.text = f.displayName ?? _name.text;
    });
    if (err == null) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(tr(f.lang, 'nameSaved'))));
  }

  @override
  Widget build(BuildContext context) {
    final lang = widget.farm.lang;
    return Panel(
      title: tr(lang, 'yourName'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('profile-name-field'),
            controller: _name,
            enabled: !_busy,
            maxLength: 40,
            textCapitalization: TextCapitalization.words,
            autofillHints: const [AutofillHints.name],
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _save(),
            decoration: InputDecoration(
              labelText: tr(lang, 'yourName'),
              helperText: tr(lang, 'nameNote'),
              helperMaxLines: 2,
              errorText: _err == null ? null : tr(lang, _err!),
              errorMaxLines: 3,
            ),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(
              key: const ValueKey('profile-name-save'),
              onPressed: _busy ? null : _save,
              child: _busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(tr(lang, 'saveName')),
            ),
          ),
        ],
      ),
    );
  }
}

class _LanguagePanel extends StatelessWidget {
  const _LanguagePanel({required this.farm});
  final Farm farm;

  @override
  Widget build(BuildContext context) => Panel(
    title: tr(farm.lang, 'language'),
    child: RadioGroup<String>(
      groupValue: farm.lang,
      onChanged: (v) {
        if (v != null) farm.setLang(v);
      },
      // The tiles paint their ink on a Material of their own, above the panel's colour.
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          children: [
            for (final e in languages.entries)
              RadioListTile<String>(
                key: ValueKey('profile-lang-${e.key}'),
                value: e.key,
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(e.value, style: Furrow.body(15)),
              ),
          ],
        ),
      ),
    ),
  );
}

class _PasswordPanel extends StatefulWidget {
  const _PasswordPanel({required this.farm});
  final Farm farm;

  @override
  State<_PasswordPanel> createState() => _PasswordPanelState();
}

class _PasswordPanelState extends State<_PasswordPanel> {
  bool _busy = false;
  String? _msg;
  bool _ok = false;

  Future<void> _do(Future<String?> Function() f, String okKey) async {
    setState(() {
      _busy = true;
      _msg = null;
    });
    final err = await f();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _ok = err == null;
      _msg = err ?? okKey;
    });
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.farm, lang = f.lang, email = f.account ?? '';
    final children = <Widget>[];
    if (f.provider == 'password') {
      children
        ..add(Text(tr(lang, 'resetNote', {'email': email}), style: Furrow.body(14)))
        ..add(const SizedBox(height: 12))
        ..add(
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                key: const ValueKey('profile-reset'),
                onPressed: _busy ? null : () => _do(f.sendPasswordReset, 'resetSent'),
                child: Text(tr(lang, 'sendReset')),
              ),
              if (!f.emailVerified)
                OutlinedButton(
                  key: const ValueKey('profile-verify'),
                  onPressed: _busy ? null : () => _do(f.sendVerification, 'verifySent'),
                  child: Text(tr(lang, 'sendVerify')),
                ),
            ],
          ),
        );
    } else {
      children.add(Text(tr(lang, f.provider == 'google.com' ? 'googlePasswordNote' : 'unknown'), style: Furrow.body(14)));
    }
    if (_msg != null) {
      children
        ..add(const SizedBox(height: 12))
        ..add(
          Semantics(
            liveRegion: true,
            child: Text(
              tr(lang, _msg!, {'email': email}),
              key: const ValueKey('profile-password-msg'),
              style: Furrow.body(13.5, color: _ok ? Furrow.green : Furrow.error),
            ),
          ),
        );
    }
    return Panel(
      title: tr(lang, 'password'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
    );
  }
}

class _SessionPanel extends StatefulWidget {
  const _SessionPanel({required this.farm});
  final Farm farm;

  @override
  State<_SessionPanel> createState() => _SessionPanelState();
}

class _SessionPanelState extends State<_SessionPanel> {
  bool _busy = false;
  String? _err;

  Future<void> _signOut() async {
    final nav = Navigator.of(context);
    setState(() => _busy = true);
    await widget.farm.signOut();
    if (mounted) nav.maybePop();
  }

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
            style: FilledButton.styleFrom(backgroundColor: Furrow.error, foregroundColor: Furrow.paper2),
            onPressed: () => Navigator.pop(c, true),
            child: Text(tr(lang, 'deleteAccount')),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() {
      _busy = true;
      _err = null;
    });
    final err = await farm.deleteAccount();
    if (!mounted) return;
    if (err == null) {
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).maybePop();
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
    final lang = widget.farm.lang;
    return Panel(
      title: tr(lang, 'sessionTitle'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr(lang, 'signOutNote'), style: Furrow.body(14)),
          const SizedBox(height: 12),
          FilledButton(key: const ValueKey('profile-signout'), onPressed: _busy ? null : _signOut, child: Text(tr(lang, 'signOut'))),
          const SizedBox(height: 20),
          const Divider(),
          const SizedBox(height: 16),
          Text(tr(lang, 'deleteNote'), style: Furrow.body(14)),
          const SizedBox(height: 12),
          OutlinedButton(
            key: const ValueKey('account-delete'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Furrow.error,
              side: const BorderSide(color: Furrow.error),
            ),
            onPressed: _busy ? null : _delete,
            child: Text(tr(lang, 'deleteAccount')),
          ),
          if (_err != null) ...[
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Text(tr(lang, _err!), style: Furrow.body(13.5, color: Furrow.error)),
            ),
          ],
        ],
      ),
    );
  }
}

class _AboutPanel extends StatelessWidget {
  const _AboutPanel({required this.farm});
  final Farm farm;

  @override
  Widget build(BuildContext context) {
    final lang = farm.lang;
    return Panel(
      title: tr(lang, 'aboutTitle'),
      child: Column(
        children: [
          RuledRow(
            top: true,
            label: Text(tr(lang, 'version')),
            value: Text('$appVersion ($appBuild)', key: const ValueKey('profile-version'), style: Furrow.mono(14)),
          ),
          RuledRow(
            label: Text(tr(lang, 'privacyPolicy')),
            value: IconButton(
              tooltip: tr(lang, 'privacyPolicy'),
              icon: const Icon(Icons.open_in_new, size: 20),
              onPressed: () => launchUrl(Uri.parse(privacyUrl), mode: LaunchMode.externalApplication),
            ),
          ),
        ],
      ),
    );
  }
}
