import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../firebase_options.dart';
import '../i18n.dart';
import '../leaf/diseases.dart';
import 'app_check.dart';
import 'models.dart';
import 'rules.dart';

/// One ESP32 cycle is 60 s of simulated time.
const cycleSec = 60;

class _RunStart {
  final int t, simStart;
  final String mode;
  final double soil;
  _RunStart(this.t, this.mode, this.soil, this.simStart);
}

/// Everything the screens show. Firebase is the meeting point for the ESP32
/// and every open app. Until the hardware exists, one open copy of the app
/// acts as a simulated ESP32 and writes the ESP32's paths. It steps aside when
/// `device.source == "esp32"`.
class Farm extends ChangeNotifier {
  Farm();

  final cfg = FieldConfig();
  String lang = 'en';

  // ---- live state (what the ESP32 reports) ----
  double soil = 22, temp = 29, hum = 58;
  int ts = DateTime.now().millisecondsSinceEpoch;
  bool pump = false;
  String mode = 'auto'; // auto | manual
  int runMin = 0;
  Fault fault = const Fault.none();
  List<HistPoint> hist = [];
  List<PumpRun> runs = [];
  List<FarmAlert> alerts = [];
  LeafScan? lastScan;

  // ---- simulator internals ----
  double? _trueSoil, _stuckVal;
  _RunStart? _runStart;
  bool fStuck = false, fRange = false, fOff = false;
  int _missed = 0;
  double? _flatV;
  int _flatSince = 0;
  int simT = 0;
  int? _lastH;
  bool simEnabled = true;
  int speed = 5;
  final _rnd = Random();

  // ---- cloud ----
  bool booted = false, live = false, owner = false;

  /// Why Firebase could not be reached, in English for the debug log.
  String? cloudError;

  /// The same reason as translation keys, for the offline dialog: the stage
  /// that failed (null when Firebase is not set up) and the raw error (null
  /// when it timed out).
  String? cloudErrorStage;
  Object? cloudErrorRaw;

  /// True when Firebase answered but the database rules turned this account
  /// away: nobody is signed in, or the account is not on the `members` list.
  bool cloudDenied = false;

  /// The signed-in team account's email, or null when nobody is signed in
  /// (an anonymous session counts as nobody).
  String? account;
  bool get signedIn => account != null;

  /// The signed-in account's Firebase ID (uid), which goes under `members`
  /// to give it live data. Null when nobody is signed in.
  String? accountId;

  /// The signed-in account's profile, read from Firebase Auth: its display
  /// name (null when it has none), how it signs in ('google.com' or
  /// 'password'), whether its email is verified, and when it was made and
  /// last signed in. Shown on the profile page.
  String? displayName, provider;
  bool emailVerified = false;
  DateTime? createdAt, lastSignInAt;

  /// False while the database connection has dropped (`.info/connected`),
  /// so the app can say that the readings on screen may be old. Writes made
  /// meanwhile are kept by Firebase and sent once it is back.
  bool online = true;
  Timer? _offlineTimer;

  /// Messages for the person, as translation keys, when a write to Firebase
  /// fails (the screen shows them as a snack bar).
  final _notices = StreamController<String>.broadcast();
  Stream<String> get notices => _notices.stream;

  /// Shows the person a message (a translation key) as a snack bar.
  void notice(String key) {
    if (!_notices.isClosed) _notices.add(key);
  }

  /// Whether this platform can reach Firebase at all, so the app offers the
  /// team sign-in. Tests override it.
  bool get canSignIn => FirebaseConfig.current != null;
  final String me = List.generate(8, (_) => 'abcdefghijklmnopqrstuvwxyz0123456789'[Random().nextInt(36)]).join();
  Map dev = {};
  int _offset = 0;
  final Map<String, int> _seq = {'h': 0, 'a': 0, 'r': 0, 'd': 0};
  Map<String, Object?> _q = {};
  DatabaseReference? _db;
  final List<StreamSubscription> _subs = [];
  Timer? _timer;

  int now() => DateTime.now().millisecondsSinceEpoch + _offset;
  Thresholds get t => cfg.thresholds;
  int get unacked => alerts.where((a) => !a.ack).length;
  String get deviceSource => (dev['source'] ?? '').toString();

  int get runMinutes {
    if (!pump) return 0;
    final rs = _runStart;
    return rs != null ? ((simT - rs.simStart) / 60).round() : runMin;
  }

  // ====================== boot ======================
  Future<void> start() async {
    await _loadPrefs();
    live = await _initCloud();
    booted = true;
    if (!live) {
      _trueSoil ??= soil;
      for (var i = 0; i < 8; i++) {
        _tick(8);
      }
    }
    _run();
    notifyListeners();
  }

  /// Starts the 2 s loop: watch or simulate the live farm, or run the
  /// offline demo and try Firebase again every minute.
  void _run() {
    _timer?.cancel();
    if (live) {
      _step();
      _timer = Timer.periodic(const Duration(seconds: 2), (_) => _step());
    } else {
      _trueSoil ??= soil;
      var n = 0;
      _timer = Timer.periodic(const Duration(seconds: 2), (_) {
        _tick(speed);
        if (++n % 30 == 0) retryCloud(); // try Firebase again every minute
      });
    }
  }

  bool connecting = false;

  /// Tries Firebase again (from the Retry button, or every minute while offline).
  Future<void> retryCloud() async {
    if (live || connecting) return;
    connecting = true;
    notifyListeners();
    final ok = await _initCloud();
    connecting = false;
    if (ok && !live) {
      live = true;
      _run();
    }
    notifyListeners();
  }

  // ====================== team sign-in ======================
  // The database rules (firebase/database.rules.json) let in only accounts
  // listed under members/. Like the web app, a team account stays signed in
  // between visits, and everyone else runs the offline demo.

  /// Signs in with email and password and reconnects. Returns null when the
  /// account signed in, or the translation key of the reason it did not.
  /// Signing in does not by itself mean live data: an account that is not on
  /// the members list is turned away, which [cloudErrorText] then explains.
  Future<String?> signIn(String email, String password) =>
      _signInWith((auth) => auth.signInWithEmailAndPassword(email: email.trim(), password: password).timeout(_wait));

  /// Makes a new email account and signs in with it. It gets live data only
  /// once its account ID is added under `members` in Firebase.
  Future<String?> createAccount(String email, String password) {
    if (password.length < 6) return Future.value('loginWeak');
    return _signInWith((auth) => auth.createUserWithEmailAndPassword(email: email.trim(), password: password).timeout(_wait));
  }

  /// Signs in with a Google account: a pop-up on the web, a Google sign-in
  /// page on Android (needs the app's SHA fingerprints in Firebase). Returns
  /// [cancelled] when the person closes it.
  Future<String?> signInWithGoogle() => _signInWith(
    (auth) => kIsWeb ? auth.signInWithPopup(GoogleAuthProvider()) : auth.signInWithProvider(GoogleAuthProvider()),
    google: true,
  );

  /// What the sign-in calls return when the person closed the Google page,
  /// which needs no message.
  static const cancelled = 'cancelled';

  Future<String?> _signInWith(Future<UserCredential> Function(FirebaseAuth auth) f, {bool google = false}) async {
    try {
      await f(await _auth());
    } on FirebaseAuthException catch (e) {
      final key = signInErrorKey(e.code, google: google);
      if (key == 'loginFailed') debugPrint('Sign-in failed: ${e.code} ${e.message}');
      return key;
    } catch (e) {
      debugPrint('Sign-in failed: $e');
      return 'loginFailed';
    }
    await _reconnect();
    return null;
  }

  /// Signs the team account out. Without it the database turns the app away,
  /// so it goes back to the offline demo.
  Future<void> signOut() async {
    try {
      await (await _auth()).signOut();
      _readUser(null);
    } catch (e) {
      debugPrint('Sign-out failed: $e');
    }
    await _reconnect();
  }

  /// Deletes the signed-in account for good (Google Play asks that anyone who
  /// can make an account can also delete it). Farm data stays. Returns null
  /// when it is gone, or the translation key of the reason it is not.
  Future<String?> deleteAccount() async {
    try {
      final u = (await _auth()).currentUser;
      if (u == null || u.isAnonymous) return null;
      await u.delete().timeout(_wait);
      _readUser(null);
    } on FirebaseAuthException catch (e) {
      return e.code.endsWith('requires-recent-login') ? 'deleteRecent' : 'loginFailed';
    } catch (e) {
      debugPrint('Deleting the account failed: $e');
      return 'loginFailed';
    }
    await _reconnect();
    return null;
  }

  /// A display name as it will be saved: trimmed, inner spaces collapsed, 2
  /// to 40 characters with no control characters or angle brackets. Null when
  /// [raw] is not a usable name. The web app uses the same rule.
  static String? cleanName(String raw) {
    final n = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    final len = n.runes.length;
    if (len < 2 || len > 40 || RegExp(r'[<>\u0000-\u001f\u007f]').hasMatch(n)) return null;
    return n;
  }

  /// Saves the signed-in account's display name in Firebase Auth. Returns
  /// null when saved, or the translation key of the reason it was not.
  Future<String?> setDisplayName(String raw) async {
    final name = cleanName(raw);
    if (name == null) return 'nameInvalid';
    try {
      final u = (await _auth()).currentUser;
      if (u == null || u.isAnonymous) return 'profileNotSignedIn';
      await u.updateDisplayName(name).timeout(_wait);
      displayName = name;
      notifyListeners();
      return null;
    } on FirebaseAuthException catch (e) {
      return _authErrorKey(e.code);
    } catch (e) {
      debugPrint('Saving the name failed: $e');
      return 'loginFailed';
    }
  }

  /// Emails a password reset link to [email] (the signed-in account's email
  /// when null). Returns null when Firebase took the request, or the
  /// translation key of the reason. An unknown email also returns null, so
  /// the app does not tell anyone which emails have accounts.
  Future<String?> sendPasswordReset([String? email]) async {
    final e = (email ?? (provider == 'password' ? account : null) ?? '').trim();
    if (e.isEmpty || !e.contains('@')) return 'resetNeedEmail';
    try {
      await (await _auth()).sendPasswordResetEmail(email: e).timeout(_wait);
      return null;
    } on FirebaseAuthException catch (x) {
      if (x.code.endsWith('user-not-found')) return null;
      if (x.code.endsWith('invalid-email') || x.code.endsWith('missing-email')) return 'resetNeedEmail';
      return _authErrorKey(x.code);
    } catch (x) {
      debugPrint('Reset email not sent: $x');
      return 'loginFailed';
    }
  }

  /// Emails the signed-in account a link that verifies its address.
  Future<String?> sendVerification() async {
    try {
      final u = (await _auth()).currentUser;
      if (u == null || u.isAnonymous) return 'profileNotSignedIn';
      await u.sendEmailVerification().timeout(_wait);
      return null;
    } on FirebaseAuthException catch (e) {
      return _authErrorKey(e.code);
    } catch (e) {
      debugPrint('Verification email not sent: $e');
      return 'loginFailed';
    }
  }

  /// The message for a failed profile action (name, reset or verification
  /// email): too many tries, or a general one that asks to check the connection.
  static String _authErrorKey(String code) => signInErrorKey(code) == 'loginTooMany' ? 'loginTooMany' : 'loginFailed';

  void _readUser(User? u) {
    final real = u != null && !u.isAnonymous;
    account = real ? (u.email ?? u.uid) : null;
    accountId = real ? u.uid : null;
    displayName = real && (u.displayName ?? '').trim().isNotEmpty ? u.displayName!.trim() : null;
    provider = real
        ? (u.providerData.any((p) => p.providerId == 'google.com')
              ? 'google.com'
              : u.providerData.any((p) => p.providerId == 'password')
              ? 'password'
              : null)
        : null;
    emailVerified = real && u.emailVerified;
    createdAt = real ? u.metadata.creationTime : null;
    lastSignInAt = real ? u.metadata.lastSignInTime : null;
  }

  /// The message for a failed sign-in, the same as the web app's.
  static String signInErrorKey(String code, {bool google = false}) {
    // Codes come without the "auth/" prefix on Android and with it on some web builds.
    final c = code.startsWith('auth/') ? code.substring(5) : code;
    if (const {'invalid-credential', 'wrong-password', 'user-not-found', 'invalid-email', 'invalid-login-credentials'}.contains(c)) {
      return 'loginBadCreds';
    }
    if (const {'popup-closed-by-user', 'cancelled-popup-request', 'web-context-canceled', 'canceled'}.contains(c)) return cancelled;
    return switch (c) {
      'operation-not-allowed' => google ? 'loginGoogleNotOn' : 'loginNotOn',
      'email-already-in-use' => 'loginInUse',
      'weak-password' => 'loginWeak',
      'account-exists-with-different-credential' => 'loginOtherWay',
      'unauthorized-domain' => 'loginDomain',
      'popup-blocked' => 'loginPopup',
      'too-many-requests' => 'loginTooMany',
      _ => 'loginFailed',
    };
  }

  /// Drops the current connection and connects again as whoever is signed in
  /// now. Data already on screen stays until the new connection replaces it.
  Future<void> _reconnect() async {
    // Let a retry that is already under way finish first, so the two never listen twice.
    while (connecting) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    _timer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    if (live && !owner) _trueSoil = soil; // carry on the demo from the last live reading
    live = false;
    owner = false;
    connecting = true;
    notifyListeners();
    live = await _initCloud();
    connecting = false;
    _run();
    notifyListeners();
  }

  /// Why Firebase could not be reached, in [lang], for the offline dialog.
  String cloudErrorText(String lang) {
    if (cloudError == null) return tr(lang, 'unknown');
    if (cloudDenied) return signedIn ? tr(lang, 'errNotMember', {'email': account}) : tr(lang, 'errNeedSignIn');
    if (cloudErrorStage == null) return tr(lang, 'errNotSetUp');
    return tr(lang, 'errFailedWhile', {'stage': tr(lang, cloudErrorStage!), 'err': cloudErrorRaw ?? tr(lang, 'errNoAnswer')});
  }

  @override
  void dispose() {
    _timer?.cancel();
    _offlineTimer?.cancel();
    _notices.close();
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  Future<void> _loadPrefs() async {
    try {
      final p = await SharedPreferences.getInstance();
      final s = p.getString('sf-cfg2');
      if (s != null) cfg.apply(jsonDecode(s) as Map);
      lang = p.getString('sf-lang') ?? 'en';
    } catch (_) {}
    cfg.normalise();
  }

  Future<void> _savePrefs() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString('sf-cfg2', jsonEncode(cfg.toJson()));
      await p.setString('sf-lang', lang);
    } catch (_) {}
  }

  void setLang(String l) {
    lang = l;
    _savePrefs();
    notifyListeners();
  }

  // ====================== simulated ESP32 (report 6.2 to 6.4) ======================
  void _setPump(bool on, [String why = '']) {
    if (on == pump) return;
    pump = on;
    if (on) {
      _runStart = _RunStart(DateTime.now().millisecondsSinceEpoch, mode, soil, simT);
    } else if (_runStart != null) {
      final rs = _runStart!;
      final r = PumpRun(
        t: rs.t,
        dur: max(1, ((simT - rs.simStart) / 60).round()),
        mode: rs.mode == 'auto' ? 'Auto' : 'Manual',
        why: why,
        moistureAtStart: rs.soil,
      );
      runs.insert(0, r);
      if (runs.length > 20) runs.removeLast();
      _out('r', r.toMap(0), 20, 'pump/runs');
      _runStart = null;
    }
    final m = mode == 'auto' ? 'Auto' : 'Manual';
    _alert(
      'pump',
      on ? 'Pump ON' : 'Pump OFF',
      (on ? '$m, moisture ${soil.toStringAsFixed(1)}%' : 'Moisture ${soil.toStringAsFixed(1)}%') + (why.isNotEmpty ? ', $why' : ''),
    );
  }

  void _command(String c) {
    if (c == 'AUTO') {
      mode = 'auto';
      if (pump) _setPump(false, 'returned to Auto');
    } else if (c == 'ON') {
      mode = 'manual';
      if (fault.code != 'nodata') _setPump(true);
    } else if (c == 'OFF') {
      mode = 'manual';
      _setPump(false);
    }
    notifyListeners();
  }

  void _alert(String type, String title, String message) {
    final a = FarmAlert(type: type, title: title, message: message, time: now());
    alerts.insert(0, a);
    if (alerts.length > alertLimit) alerts.removeLast();
    _out('a', a.toMap(), 50, 'alerts');
  }

  @visibleForTesting
  void tickForTest(int speed) => _tick(speed);

  void _tick(int speed) {
    final th = t;
    final steps = max(1, (speed * 2 * 30 / cycleSec).round());
    for (var k = 0; k < steps; k++) {
      _cycle(th);
    }
    notifyListeners();
  }

  void _cycle(Thresholds th) {
    simT += cycleSec;
    var ts0 = _trueSoil ?? soil;
    final evap = .012 * (1 + (temp - 25) / 20);
    ts0 = (ts0 - evap + (pump && !fStuck ? 0.55 : 0)).clamp(2, th.fc + 6).toDouble();
    _trueSoil = ts0;
    temp = _r1(29 + 4 * sin(simT / 5400) + (_rnd.nextDouble() - .5) * .3);
    hum = (58 - 8 * sin(simT / 5400) + (_rnd.nextDouble() - .5) * 2).roundToDouble();
    var fresh = false;
    if (fOff) {
      _missed++;
    } else {
      _missed = 0;
      fresh = true;
      var v = ts0 + (_rnd.nextDouble() - .5) * .2;
      if (fStuck) {
        _stuckVal ??= soil;
        v = _stuckVal!;
      }
      if (fRange) v = -3 + _rnd.nextDouble();
      soil = _r1(v);
      ts = now();
    }
    final f = _detect(fresh);
    if (!f.ok && f.code != 'range') {
      if (pump) _setPump(false, 'sensor fault');
    } else if (f.ok && mode == 'auto') {
      if (!pump && soil <= th.dry) {
        _alert('dry', 'Dry soil', 'Moisture ${fmtNum(soil)}% reached the dry limit of ${fmtNum(th.dry)}%.');
        _setPump(true);
      } else if (pump && soil >= th.stop) {
        _setPump(false, 'field capacity reached');
      }
    }
    // Maximum run applies in both modes.
    if (pump && _runStart != null && (simT - _runStart!.simStart) / 60 >= cfg.maxRunMin) {
      _alert('fault', 'Maximum run time', 'Pump stopped after ${cfg.maxRunMin} min.');
      _setPump(false, 'maximum run time');
    }
    if (_lastH == null || simT - _lastH! >= 300) {
      _lastH = simT;
      final p = HistPoint(moisture: soil, temperature: temp, humidity: hum, pump: pump, ok: f.ok, timestamp: now());
      hist.add(p);
      if (hist.length > 400) hist.removeAt(0);
      _out('h', p.toMap(0), 400, 'sensors/history');
    }
    fault = f;
  }

  /// Table 6.4 fault rules.
  Fault _detect(bool fresh) {
    final was = fault.code;
    String? code;
    var msg = 'All readings normal';
    if (_missed >= 3) {
      code = 'nodata';
      msg = 'No valid reading for 3 cycles';
    } else if (fresh && (soil < 0 || soil > 100)) {
      code = 'range';
      msg = 'Reading out of range (${fmtNum(soil)}%), rejected';
    } else if (pump) {
      if (_flatV == null || (soil - _flatV!).abs() >= .5) {
        _flatV = soil;
        _flatSince = simT;
      } else if (simT - _flatSince >= 1800) {
        code = 'stuck';
        msg = 'Moisture flat for 30 min with the pump ON: sensor or pump fault';
      }
    } else {
      _flatV = null;
      _flatSince = 0;
    }
    if (code != null && was != code) _alert('fault', 'Sensor fault', msg);
    return code != null ? Fault(code, msg) : const Fault.none();
  }

  void _applyFault(String k) {
    switch (k) {
      case 'stuck':
        fStuck = true;
        _stuckVal = null;
      case 'range':
        fRange = true;
      case 'off':
        fOff = true;
      case 'dry':
        _trueSoil = t.dry - .3;
      case 'clear':
        fStuck = fRange = fOff = false;
        _stuckVal = null;
        _missed = 0;
        _flatV = null;
        _flatSince = 0;
        fault = const Fault.none();
    }
    notifyListeners();
  }

  static double _r1(double v) => (v * 10).roundToDouble() / 10;

  // ====================== user actions ======================
  /// Pump command (pump/command). The screen asks for confirmation first.
  void pumpCommand(String c) {
    if (live && !owner) {
      _guard(_db!.child('pump/command').set({'command': c, 'requestedAt': now()}));
    } else {
      _command(c);
    }
    notifyListeners();
  }

  void simulateFault(String k) {
    if (live && !owner) {
      _guard(_db!.child('device/simFaults').set({'k': k, 'ts': now()}));
    } else {
      _applyFault(k);
    }
  }

  void setSimEnabled(bool v) {
    simEnabled = v;
    notifyListeners();
  }

  void setSpeed(int v) {
    speed = v;
    notifyListeners();
  }

  void saveConfig(void Function(FieldConfig c) change) {
    change(cfg);
    cfg.normalise();
    _savePrefs();
    if (live) _guard(_db!.child('config').set(cfg.toDoc(now())));
    notifyListeners();
  }

  void ack(FarmAlert a) {
    a.ack = true;
    if (live && a.key != null) _guard(_db!.child('alerts/${a.key}/ack').set(true));
    notifyListeners();
  }

  void ackAll() {
    final up = <String, Object?>{};
    for (final a in alerts) {
      a.ack = true;
      if (a.key != null) up['alerts/${a.key}/ack'] = true;
    }
    if (live && up.isNotEmpty) _guard(_db!.update(up));
    notifyListeners();
  }

  void clearAlerts() {
    alerts = [];
    if (live) _guard(_db!.child('alerts').remove());
    notifyListeners();
  }

  /// Saves a leaf check to disease/{push} and raises an alert when a disease is found.
  void recordScan(LeafScan s) {
    lastScan = s;
    // s.crop and s.disease are translation keys; Firebase records stay in English.
    final crop = tr('en', s.crop), name = tr('en', s.disease);
    final sick = s.accepted && s.disease != 'disHealthy';
    final msg = '$crop: $name, ${(s.confidence * 100).toStringAsFixed(0)}% confidence';
    if (live) {
      _guard(
        _db!.child('disease').push().set({
          'class': s.label,
          'crop': crop,
          'name': name,
          'confidence': double.parse(s.confidence.toStringAsFixed(3)),
          'accepted': s.accepted,
          'time': now(),
        }),
      );
      if (sick) {
        _guard(_db!.child('alerts').push().set(FarmAlert(type: 'disease', title: 'Disease detected', message: msg, time: now()).toMap()));
      }
    } else if (sick) {
      alerts.insert(0, FarmAlert(type: 'disease', title: 'Disease detected', message: msg, time: now()));
    }
    notifyListeners();
  }

  /// Sends an "Ask an expert" answer that the user flagged to aiReports/ in
  /// the database, for the team to review (Google Play requires apps with AI
  /// answers to let users report them without leaving the app). Works for
  /// anyone the app has signed in, members or not; the rules let them add a
  /// report but not read any. Returns false when Firebase cannot be reached.
  Future<bool> reportAnswer({required String question, required String answer, required String model}) async {
    final db = _db;
    if (db == null) return false;
    String clip(String v, int n) => v.length <= n ? v : v.substring(0, n);
    try {
      await db
          .child('aiReports')
          .push()
          .set({'question': clip(question, 2000), 'answer': clip(answer, 4000), 'lang': lang, 'model': model, 'time': now()})
          .timeout(_wait);
      return true;
    } catch (e) {
      debugPrint('Report not sent: $e');
      return false;
    }
  }

  // ====================== Firebase ======================
  void _out(String k, Map<String, Object?> obj, int ring, String path) {
    if (!live || !owner) return;
    final s = _seq[k]!;
    _seq[k] = s + 1;
    obj['seq'] = s;
    _q['$path/${s % ring}'] = obj;
  }

  static const _wait = Duration(seconds: 15);

  /// Runs a write the person asked for and, if Firebase refuses it or it
  /// fails, tells them so instead of failing silently. A write made while the
  /// connection is down just waits; Firebase sends it once it is back.
  void _guard(Future<void> write) {
    write.then<void>(
      (_) {},
      onError: (Object e) {
        debugPrint('Firebase write failed: $e');
        notice(_isDenied(e) ? 'writeDenied' : 'writeFailed');
      },
    );
  }

  /// Follows `.info/connected`. A drop shorter than 4 s (and the moment of
  /// connecting, when it reads false) is not shown.
  void _connected(Object? v) {
    if (v == true) {
      _offlineTimer?.cancel();
      _offlineTimer = null;
      if (!online) {
        online = true;
        notifyListeners();
      }
    } else {
      _offlineTimer ??= Timer(const Duration(seconds: 4), () {
        _offlineTimer = null;
        online = false;
        notifyListeners();
      });
    }
  }

  /// Local Firebase emulators for testing, from
  /// `--dart-define=FIREBASE_EMULATOR=host`. Empty in every normal build, so
  /// the app talks to the real project.
  static const _emulatorHost = String.fromEnvironment('FIREBASE_EMULATOR');
  static bool _emulatorsSet = false;

  /// Starts Firebase once and returns its sign-in service.
  Future<FirebaseAuth> _auth() async {
    final opts = FirebaseConfig.current;
    if (opts == null) throw StateError('Firebase is not set up for this platform yet');
    final fresh = Firebase.apps.isEmpty;
    final app = fresh ? await Firebase.initializeApp(options: opts).timeout(_wait) : Firebase.app();
    if (fresh) await activateAppCheck(app);
    final auth = FirebaseAuth.instanceFor(app: app);
    if (_emulatorHost.isNotEmpty && !_emulatorsSet) {
      _emulatorsSet = true;
      await auth.useAuthEmulator(_emulatorHost, 9099);
      FirebaseDatabase.instanceFor(app: app, databaseURL: FirebaseConfig.databaseURL).useDatabaseEmulator(_emulatorHost, 9000);
    }
    return auth;
  }

  Future<bool> _initCloud() async {
    if (FirebaseConfig.current == null) {
      cloudError = 'Firebase is not set up for this platform yet';
      cloudErrorStage = null;
      return false;
    }
    var stage = 'starting Firebase', stageKey = 'stageStart';
    cloudDenied = false;
    try {
      final auth = await _auth();
      // A team account stays signed in between visits. Anyone else gets an
      // anonymous session, which the database rules turn away, so the app
      // falls back to the offline demo (the same as the web app).
      stage = 'checking who is signed in';
      stageKey = 'stageAuth';
      await auth.authStateChanges().first.timeout(_wait);
      if (auth.currentUser == null) {
        stage = 'anonymous sign-in';
        stageKey = 'stageAnon';
        await auth.signInAnonymously().timeout(_wait);
      }
      _readUser(auth.currentUser);
      stage = 'reading the database';
      stageKey = 'stageRead';
      _db ??= FirebaseDatabase.instanceFor(app: auth.app, databaseURL: FirebaseConfig.databaseURL).ref();
      final d = await _db!.child('device').get().timeout(_wait);
      dev = (d.value as Map?) ?? {};
      _mergeSeq(dev['seq']);
      _listen();
      cloudError = null;
      return true;
    } catch (e) {
      cloudDenied = stageKey == 'stageRead' && _isDenied(e);
      cloudError = cloudDenied
          ? (signedIn ? '$account is not on the members list' : 'Only team accounts can read the database; nobody is signed in')
          : 'Failed while $stage: ${e is TimeoutException ? 'no answer in 15 s (check the internet connection)' : e}';
      cloudErrorStage = stageKey;
      cloudErrorRaw = e is TimeoutException ? null : e;
      debugPrint('Firebase not reachable, running the offline demo: $cloudError');
      return false;
    }
  }

  /// The database rules refused the read.
  static bool _isDenied(Object e) {
    if (e is FirebaseException && e.code == 'permission-denied') return true;
    final s = '$e'.toLowerCase();
    return s.contains('permission-denied') || s.contains('permission_denied') || s.contains('permission denied');
  }

  void _mergeSeq(Object? s) {
    if (s is Map) {
      s.forEach((k, v) {
        if (v is num) _seq['$k'] = v.toInt();
      });
    }
  }

  List<Map> _vals(Object? v) {
    if (v is Map) return v.values.whereType<Map>().toList();
    if (v is List) return v.whereType<Map>().toList();
    return [];
  }

  void _on(String path, void Function(Object? v) f, {Query Function(DatabaseReference r)? query}) {
    final ref = _db!.child(path);
    // A listener the rules refuse (say, the account was taken off the members
    // list) ends with an error; log it rather than crash.
    _subs.add(
      (query?.call(ref) ?? ref).onValue.listen(
        (e) => f(e.snapshot.value),
        onError: (Object e) => debugPrint('Firebase listener on $path stopped: $e'),
      ),
    );
  }

  /// Alerts the app keeps and downloads: the newest 50 by time (needs
  /// ".indexOn": ["time"] under alerts in the database rules). Disease alerts
  /// are pushed and never overwritten, so without a limit every phone would
  /// download the whole history on every change.
  static const alertLimit = 50;

  void _listen() {
    online = true;
    _on('.info/serverTimeOffset', (v) => _offset = (v as num?)?.toInt() ?? 0);
    _on('.info/connected', _connected);
    _on('device', (v) {
      dev = (v as Map?) ?? {};
      if (!owner) {
        _mergeSeq(dev['seq']);
        if (dev['fault'] is Map) fault = Fault.fromMap(dev['fault'] as Map);
        if (dev['simT'] is num) simT = (dev['simT'] as num).toInt();
      }
      notifyListeners();
    });
    _on('sensors/latest', (v) {
      if (owner || v is! Map) return;
      soil = (v['moisture'] as num?)?.toDouble() ?? soil;
      temp = (v['temperature'] as num?)?.toDouble() ?? temp;
      hum = (v['humidity'] as num?)?.toDouble() ?? hum;
      ts = (v['timestamp'] as num?)?.toInt() ?? ts;
      notifyListeners();
    });
    _on('pump/status', (v) {
      if (owner || v is! Map) return;
      pump = v['state'] == 'ON';
      mode = v['mode'] == 'MANUAL' ? 'manual' : 'auto';
      runMin = (v['runMin'] as num?)?.toInt() ?? 0;
      _runStart = null;
      notifyListeners();
    });
    _on('sensors/history', (v) {
      if (owner) return;
      hist = _vals(v).map(HistPoint.fromMap).toList()..sort((a, b) => a.seq.compareTo(b.seq));
      notifyListeners();
    });
    _on('pump/runs', (v) {
      if (owner) return;
      runs = _vals(v).map(PumpRun.fromMap).toList()..sort((a, b) => b.seq.compareTo(a.seq));
      notifyListeners();
    });
    _on('alerts', (v) {
      final out = <FarmAlert>[];
      if (v is Map) {
        v.forEach((k, x) {
          if (x is Map) out.add(FarmAlert.fromMap('$k', x));
        });
      } else if (v is List) {
        for (var i = 0; i < v.length; i++) {
          if (v[i] is Map) out.add(FarmAlert.fromMap('$i', v[i] as Map));
        }
      }
      alerts = out..sort((a, b) => b.time.compareTo(a.time));
      notifyListeners();
    }, query: (r) => r.orderByChild('time').limitToLast(alertLimit));
    // The latest leaf check from any phone or browser, so the chat everywhere
    // knows it. Push keys sort by time, so this reads one record however long
    // the list grows.
    _on('disease', (v) {
      final m = v is Map ? v.values.whereType<Map>().lastOrNull : null;
      if (m == null || m['class'] == null) return;
      final time = (m['time'] as num?)?.toInt() ?? 0;
      if (lastScan != null && lastScan!.time >= time) return;
      final d = describe('${m['class']}');
      lastScan = LeafScan(
        crop: d.$1,
        disease: d.$2,
        label: '${m['class']}',
        confidence: (m['confidence'] as num?)?.toDouble() ?? 0,
        accepted: m['accepted'] == true,
        time: time,
      );
      notifyListeners();
    }, query: (r) => r.orderByKey().limitToLast(1));
    _on('config', (v) {
      if (v is! Map) return;
      cfg.apply(v);
      _savePrefs();
      notifyListeners();
    });
    _on('pump/command', (v) {
      if (v is! Map || !owner) return;
      _db!.child('pump/command').remove();
      _command('${v['command']}');
    });
    _on('device/simFaults', (v) {
      if (v is! Map || !owner) return;
      _db!.child('device/simFaults').remove();
      _applyFault('${v['k']}');
    });
  }

  /// Every 2 s: decide who simulates the ESP32, then simulate or watch.
  void _step() {
    final d = dev, n = now();
    final hb = (d['heartbeat'] as num?)?.toInt() ?? 0;
    final free = d['owner'] == null || d['owner'] == me || n - hb > 10000;
    final was = owner;
    owner = simEnabled && d['source'] != 'esp32' && free;
    if (owner && !was) {
      _trueSoil = soil;
      if (hist.isEmpty) {
        for (var i = 0; i < 8; i++) {
          _tick(8);
        }
      }
      if (d['owner'] == null) {
        _db!.child('config').get().then((x) {
          if (!x.exists) _db!.child('config').set(cfg.toDoc(now()));
        });
      }
      for (final p in ['pump/command', 'device/simFaults']) {
        _db!.child(p).get().then((x) {
          final c = x.value;
          if (c is! Map) return;
          _db!.child(p).remove();
          p == 'pump/command' ? _command('${c['command']}') : _applyFault('${c['k']}');
        });
      }
    }
    if (owner) {
      _tick(speed);
      _publish();
    } else {
      if (n - hb > 3 * cycleSec * 1000 / max(1, speed) && n - hb > 15000) {
        fault = const Fault('nodata', 'No heartbeat from the ESP32');
      }
      notifyListeners();
    }
  }

  void _publish() {
    final n = now(), up = _q;
    _q = {};
    if (!fOff) up['sensors/latest'] = {'moisture': soil, 'temperature': temp, 'humidity': hum, 'timestamp': n};
    final rs = _runStart;
    up['pump/status'] = {
      'state': pump ? 'ON' : 'OFF',
      'mode': mode == 'auto' ? 'AUTO' : 'MANUAL',
      'startTime': pump && rs != null ? rs.t : null,
      'runMin': pump && rs != null ? ((simT - rs.simStart) / 60).round() : 0,
    };
    up.addAll({
      'device/owner': me,
      'device/heartbeat': n,
      'device/source': 'simulator',
      'device/firmware': 'flutter-sim-1.0',
      'device/rssi': null,
      'device/simT': simT,
      'device/fault': fault.toMap(),
      'device/seq': Map<String, int>.from(_seq),
    });
    _db!.update(up).catchError((e) => debugPrint('Firebase write failed: $e'));
  }
}
