import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

/// Set by the GitHub workflow; 0 in development builds, which never update.
const buildNumber = int.fromEnvironment('BUILD_NUMBER');

const releasesUrl = 'https://github.com/aymenleknouchedev/izi-fastfood/releases';
const installerName = 'izi-food-setup.exe';

enum CheckResult { upToDate, ready, offline }

/// Mandatory updates for a shop that is often offline: nothing is required until
/// a newer installer has been fully downloaded and verified. From then on it must
/// be installed, with or without internet.
class Updater extends ChangeNotifier {
  Updater({required this.dir, required this.current, required this.launch, this.base = releasesUrl});

  /// Folder for the downloaded installer.
  final Directory dir;
  final int current;
  final String base;

  /// Runs the installer and leaves the app.
  final Future<void> Function(File installer) launch;

  /// Build number of the installer waiting to be installed.
  int? ready;

  /// How many times installing [ready] was started without succeeding.
  int attempts = 0;
  bool skipped = false;
  bool busy = false;
  Timer? _timer;

  bool get mustUpdate => ready != null && !skipped;

  /// After two failed installs the shop may keep selling until the next start.
  bool get canSkip => attempts >= 2;

  File get _installer => File(p.join(dir.path, installerName));
  File get _state => File(p.join(dir.path, 'pending.json'));

  Future<void> start({Duration every = const Duration(minutes: 15)}) async {
    await restore();
    _timer = Timer.periodic(every, (_) => check());
    await check();
  }

  /// Picks up an installer downloaded earlier, or cleans up after a successful one.
  Future<void> restore() async {
    try {
      if (!_state.existsSync()) return;
      final j = jsonDecode(await _state.readAsString()) as Map<String, dynamic>;
      final build = j['build'] as int;
      if (build > current && await _verified(_installer, j['sha256'] as String)) {
        ready = build;
        attempts = j['attempts'] as int? ?? 0;
        notifyListeners();
      } else {
        await dir.delete(recursive: true);
      }
    } on Exception catch (e) {
      debugPrint('update restore failed: $e');
    }
  }

  Future<CheckResult> check() async {
    if (busy) return ready == null ? CheckResult.upToDate : CheckResult.ready;
    busy = true;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final manifest =
          jsonDecode(utf8.decode(await _get(client, '$base/latest/download/version.json'))) as Map<String, dynamic>;
      final build = manifest['build'] as int;
      if (build <= current) return CheckResult.upToDate;
      if (build == ready) return CheckResult.ready;
      final sha = manifest['sha256'] as String;
      await dir.create(recursive: true);
      final part = File('${_installer.path}.part');
      await _download(client, '$base/download/build-$build/$installerName', part);
      if (!await _verified(part, sha)) throw const FormatException('checksum mismatch');
      await part.rename(_installer.path);
      attempts = 0;
      await _save(build, sha);
      ready = build;
      skipped = false;
      notifyListeners();
      return CheckResult.ready;
    } on Exception catch (e) {
      debugPrint('update check failed: $e');
      return ready == null ? CheckResult.offline : CheckResult.ready;
    } finally {
      client.close(force: true);
      busy = false;
    }
  }

  Future<void> install() async {
    final build = ready;
    if (build == null) return;
    final j = jsonDecode(await _state.readAsString()) as Map<String, dynamic>;
    attempts++;
    await _save(build, j['sha256'] as String);
    try {
      await launch(_installer);
    } on Exception catch (e) {
      debugPrint('update install failed: $e');
    }
    notifyListeners();
  }

  void skip() {
    skipped = true;
    notifyListeners();
  }

  Future<void> _save(int build, String sha) =>
      _state.writeAsString(jsonEncode({'build': build, 'sha256': sha, 'attempts': attempts}), flush: true);

  static Future<bool> _verified(File f, String sha) async =>
      f.existsSync() && (await sha256.bind(f.openRead()).first).toString() == sha.toLowerCase();

  static Future<HttpClientResponse> _open(HttpClient client, String url) async {
    final request = await client.getUrl(Uri.parse(url)).timeout(const Duration(seconds: 20));
    final response = await request.close().timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) throw HttpException('HTTP ${response.statusCode}', uri: Uri.parse(url));
    return response;
  }

  static Future<List<int>> _get(HttpClient client, String url) async {
    final response = await _open(client, url);
    return response.expand((chunk) => chunk).toList().timeout(const Duration(seconds: 30));
  }

  static Future<void> _download(HttpClient client, String url, File to) async {
    final response = await _open(client, url);
    // Gives up when the line goes quiet, however long the whole file takes.
    await response.timeout(const Duration(seconds: 60)).pipe(to.openWrite());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
