import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'chat/farm_snapshot.dart';
import 'data/farm.dart';
import 'i18n.dart';
import 'leaf/classifier.dart';
import 'screens/alerts.dart';
import 'screens/ask.dart';
import 'screens/dashboard.dart';
import 'screens/history.dart';
import 'screens/leaf_check.dart';
import 'screens/profile.dart';
import 'screens/setup.dart';
import 'theme.dart';
import 'widgets/common.dart';
import 'widgets/sign_in.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final farm = Farm()..start();
  runApp(FarmScope(farm: farm, child: const SmartFarmingApp()));
}

/// Gives every screen the shared [Farm] and rebuilds it when the farm changes.
class FarmScope extends InheritedNotifier<Farm> {
  const FarmScope({super.key, required Farm farm, required super.child}) : super(notifier: farm);
  static Farm of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<FarmScope>()!.notifier!;
}

class SmartFarmingApp extends StatelessWidget {
  const SmartFarmingApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    onGenerateTitle: (c) => tr(FarmScope.of(c).lang, 'appTitle'),
    debugShowCheckedModeBanner: false,
    theme: Furrow.theme(),
    home: const Shell(),
  );
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => ShellState();
}

class ShellState extends State<Shell> {
  int tab = 0;
  static const _keys = ['dash', 'hist', 'leaf', 'alerts', 'ask', 'setup'];
  static const _icons = [
    Icons.grass_outlined,
    Icons.show_chart,
    Icons.eco_outlined,
    Icons.notifications_outlined,
    Icons.forum_outlined,
    Icons.tune,
  ];

  /// Tabs opened so far. A tab is built the first time it is opened and then
  /// kept (so its scroll position and inputs survive), which keeps start-up to
  /// the dashboard alone.
  final _opened = <int>{0};

  void go(int i) => setState(() {
    tab = i;
    _opened.add(i);
  });

  // A write the person asked for that Firebase refused or could not send
  // (Farm.notices) shows as a snack bar, in the chosen language.
  Farm? _farm;
  StreamSubscription<String>? _notices;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final f = FarmScope.of(context);
    if (identical(f, _farm)) return;
    _farm = f;
    _notices?.cancel();
    _notices = f.notices.listen((key) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(tr(f.lang, key))));
    });
  }

  @override
  void dispose() {
    _notices?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    // The leaf check's class list and model results are two small JSON files.
    // Reading them now means the leaf tab shows the real figures the moment it
    // opens, not a placeholder first. The model itself still loads on demand.
    LeafClassifier.instance.loadLabels().ignore();
    LeafClassifier.instance.loadMetrics().ignore();
  }

  @override
  Widget build(BuildContext context) {
    final farm = FarmScope.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final screens = const [DashboardScreen(), HistoryScreen(), LeafCheckScreen(), AlertsScreen(), AskScreen(), SetupScreen()];
    Widget icon(int i) {
      final ic = Icon(_icons[i]);
      return i == 3 && farm.unacked > 0 ? Badge(label: Text('${farm.unacked}'), backgroundColor: Furrow.ink, child: ic) : ic;
    }

    final body = IndexedStack(
      index: tab,
      children: [
        for (var i = 0; i < screens.length; i++)
          if (_opened.contains(i))
            SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(wide ? 32 : 16, 24, wide ? 32 : 16, 64),
              child: Center(
                child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1240), child: screens[i]),
              ),
            )
          else
            const SizedBox.shrink(),
      ],
    );

    return Scaffold(
      appBar: AppBar(
        titleSpacing: wide ? 32 : 16,
        title: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [Flexible(child: Text(tr(farm.lang, 'appTitle'), overflow: TextOverflow.ellipsis, softWrap: false))],
        ),
        actions: [
          const ConnChip(),
          AccountButton(wide: wide),
          const SizedBox(width: 4),
          LanguageMenu(compact: MediaQuery.sizeOf(context).width < LanguageMenu.fullWidth),
          SizedBox(width: wide ? 24 : 4),
        ],
      ),
      body: wide
          ? Row(
              children: [
                NavigationRail(
                  selectedIndex: tab,
                  onDestinationSelected: go,
                  labelType: NavigationRailLabelType.all,
                  destinations: [
                    for (var i = 0; i < 6; i++) NavigationRailDestination(icon: icon(i), label: Text(tr(farm.lang, _keys[i]))),
                  ],
                ),
                const VerticalDivider(width: 1, color: Furrow.rule),
                Expanded(child: body),
              ],
            )
          : body,
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: tab,
              onDestinationSelected: go,
              labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
              destinations: [for (var i = 0; i < 6; i++) NavigationDestination(icon: icon(i), label: tr(farm.lang, _keys[i]))],
            ),
    );
  }
}

/// Connection state: offline demo, live simulator, live ESP32 or a fault.
class ConnChip extends StatelessWidget {
  const ConnChip({super.key});
  @override
  Widget build(BuildContext context) {
    final f = FarmScope.of(context), lang = f.lang;
    // the same key the chat uses to say where its data comes from
    final key = connKey(f);
    final kind = switch (key) {
      'connOffline' || 'connConnecting' => ChipKind.plain,
      'connEspOff' => ChipKind.bad,
      'connFault' => ChipKind.warn,
      _ => ChipKind.ok,
    };
    final chip = StatusChip(tr(lang, f.connecting ? 'connConnecting' : key), kind: kind);
    if (!f.booted || f.connecting) return chip;
    if (f.live && !f.online) {
      // The connection dropped: say so, since the readings may be old.
      return InkWell(
        borderRadius: BorderRadius.circular(Furrow.radiusPill),
        onTap: () => showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(tr(lang, 'connReconnecting')),
            content: Text(tr(lang, 'reconnectBody')),
            actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(tr(lang, 'close')))],
          ),
        ),
        child: StatusChip(tr(lang, 'connReconnecting'), kind: ChipKind.warn, key: const ValueKey('conn-reconnecting')),
      );
    }
    if (f.live) {
      // Live: tap for the team account (on phones the top bar has no room for its own button).
      if (!f.canSignIn) return chip;
      return InkWell(borderRadius: BorderRadius.circular(Furrow.radiusPill), onTap: () => showAccount(context, f), child: chip);
    }
    // Offline: tap to see why, sign in or try again.
    return InkWell(
      borderRadius: BorderRadius.circular(Furrow.radiusPill),
      onTap: () => showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(tr(lang, 'offTitle')),
          content: Text(tr(lang, 'offBody', {'reason': f.cloudErrorText(lang)})),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: Text(tr(lang, 'close'))),
            if (f.canSignIn && !f.signedIn)
              TextButton(
                onPressed: () {
                  Navigator.pop(c);
                  showAccount(context, f);
                },
                child: Text(tr(lang, 'signIn')),
              ),
            FilledButton(
              onPressed: () {
                Navigator.pop(c);
                f.retryCloud();
              },
              child: Text(tr(lang, 'retry')),
            ),
          ],
        ),
      ),
      child: chip,
    );
  }
}

/// The account in the top bar. Signed out: "Team sign-in", a labelled
/// button on wide screens and an icon on narrower ones, which opens the
/// sign-in box. Signed in: the person's initials (and name on wide screens),
/// which open the profile page. Hidden where Firebase is not set up.
class AccountButton extends StatelessWidget {
  const AccountButton({super.key, required this.wide});
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final f = FarmScope.of(context), lang = f.lang;
    if (!f.canSignIn || !f.booted) return const SizedBox.shrink();
    if (f.signedIn) {
      final badge = Monogram(text: initialsOf(f.displayName, f.account), size: wide ? 26 : 30);
      void open() => openProfile(context);
      if (wide) {
        return Padding(
          padding: const EdgeInsets.only(left: 8),
          child: Tooltip(
            message: tr(lang, 'profile'),
            child: TextButton.icon(
              key: const ValueKey('profile-button'),
              onPressed: open,
              icon: badge,
              label: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 160),
                child: Text(shownName(f), overflow: TextOverflow.ellipsis, softWrap: false),
              ),
            ),
          ),
        );
      }
      return IconButton(key: const ValueKey('profile-button'), onPressed: open, icon: badge, tooltip: tr(lang, 'profile'));
    }
    final label = tr(lang, 'signIn');
    void open() => showAccount(context, f);
    if (wide) {
      return Padding(
        padding: const EdgeInsets.only(left: 8),
        child: TextButton.icon(onPressed: f.connecting ? null : open, icon: const Icon(Icons.login, size: 20), label: Text(label)),
      );
    }
    return IconButton(onPressed: f.connecting ? null : open, icon: const Icon(Icons.login, size: 22), tooltip: label);
  }
}

/// Language choice in the top bar: the language's name next to the icon,
/// or the icon alone on phones, where the bar has little room.
class LanguageMenu extends StatelessWidget {
  const LanguageMenu({super.key, required this.compact});
  final bool compact;
  static const fullWidth = 600.0;

  @override
  Widget build(BuildContext context) {
    final farm = FarmScope.of(context);
    return PopupMenuButton<String>(
      key: const ValueKey('language-menu'),
      tooltip: tr(farm.lang, 'language'),
      initialValue: farm.lang,
      onSelected: farm.setLang,
      itemBuilder: (_) => [for (final e in languages.entries) PopupMenuItem(value: e.key, child: Text(e.value))],
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.translate, size: 20),
              if (!compact) ...[const SizedBox(width: 4), Text(languages[farm.lang]!, style: Furrow.body(13))],
            ],
          ),
        ),
      ),
    );
  }
}
