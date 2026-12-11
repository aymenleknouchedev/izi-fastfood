import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../core/i18n.dart';
import '../core/license.dart';
import 'pos.dart';

/// What the licence server said.
typedef LicenceReply = ({String status, String? licence});

/// Talks to the licence server. Replaced in tests.
abstract class LicenceClient {
  Future<LicenceReply> ask(Map<String, Object?> request);
}

class HttpLicenceClient implements LicenceClient {
  HttpLicenceClient(this.server);
  final String server;

  @override
  Future<LicenceReply> ask(Map<String, Object?> request) async {
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await http.postUrl(Uri.parse('$server/api/v1/activate'));
      req.headers
        ..contentType = ContentType.json
        ..set(HttpHeaders.acceptHeader, 'application/json');
      req.write(jsonEncode(request));
      final res = await req.close().timeout(const Duration(seconds: 15));
      final body = jsonDecode(await res.transform(utf8.decoder).join());
      return (status: '${body['status']}', licence: body['licence'] as String?);
    } finally {
      http.close(force: true);
    }
  }
}

/// Whether this computer may sell. The licence is kept in the database, so a
/// copy of the data on another computer no longer fits and asks again.
class Activation extends ChangeNotifier {
  Activation(
    this.pos, {
    required this.machine,
    required this.client,
    this.publicKey = licensePublicKey,
    this.product = licenseProduct,
    this.version = '',
    this.computer = '',
    DateTime? graceUntil,
  }) : graceUntil = graceUntil ?? DateTime(2000);

  final Pos pos;
  final LicenceClient client;
  final String publicKey;
  final String product;
  final String version;
  final String computer;

  /// What the till shows and the owner may read out over the phone.
  final String machine;

  /// Until this date, a till that already sold keeps working while the server
  /// cannot be reached. IZI Food was born with activation, so by default none does.
  final DateTime graceUntil;

  /// checking, pending, trial, trial_ended, active, blocked, offline or error.
  String status = 'checking';
  Timer? _timer;
  Timer? _tick;
  bool _closed = false;

  String get _licence => pos.db.setting('license') ?? '';
  bool get _fits => licenceFits(publicKey, _licence, product, machine);
  bool get _hasSales => pos.db.recentSales(1).isNotEmpty;

  /// The end of the free days, when this computer is on trial.
  DateTime? get trialEnd => _fits ? licenceEnd(publicKey, _licence) : null;

  /// The computer's clock, which may never go back: putting the date back
  /// does not give the trial more days, internet or not.
  DateTime get clock {
    final seen = int.tryParse(pos.db.setting('clockSeen') ?? '') ?? 0;
    final now = pos.now();
    return now.millisecondsSinceEpoch >= seen ? now : DateTime.fromMillisecondsSinceEpoch(seen);
  }

  void _remember() {
    final seen = int.tryParse(pos.db.setting('clockSeen') ?? '') ?? 0;
    final now = pos.now().millisecondsSinceEpoch;
    if (now > seen) pos.db.setSetting('clockSeen', '$now');
  }

  bool get licensed => _fits && (trialEnd == null || clock.isBefore(trialEnd!));

  /// The free days are over and the owner has not approved this computer yet.
  bool get trialOver => _fits && trialEnd != null && !licensed || status == 'trial_ended';

  /// Whole days left of the trial, the current one counted.
  int get trialDaysLeft => trialEnd == null ? 0 : (trialEnd!.difference(clock).inHours / 24).ceil();

  /// A till that was on trial never gets the old offline grace.
  bool get _everOnTrial => (pos.db.setting('trialSeen') ?? '').isNotEmpty;

  bool get active => licensed || (status == 'offline' && !_everOnTrial && _hasSales && pos.now().isBefore(graceUntil));

  /// Asks now, then again: often while waiting, rarely once active. The clock
  /// is noted every minute, and a trial stops on time while the till is open.
  void start() {
    unawaited(check());
    _remember();
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      _remember();
      notifyListeners();
    });
  }

  Future<void> check() async {
    _timer?.cancel();
    _remember();
    try {
      final reply = await client.ask({
        'product': product,
        'machine': machine,
        'version': version,
        'computer': computer,
        'shop': pos.text('shopName'),
        'phone': pos.text('shopPhone'),
        'has_sales': _hasSales,
      });
      status = reply.status;
      final signed = (status == 'active' || status == 'trial') && reply.licence != null;
      if (signed && licenceFits(publicKey, reply.licence!, product, machine)) {
        if (reply.licence != _licence) {
          final first = !licensed;
          pos.db.setSetting('license', reply.licence);
          if (status == 'trial' && !_everOnTrial) {
            pos.db.setSetting('trialSeen', '1');
            pos.log('app', tr('بدء الفترة التجريبية', 'Début de la période d’essai'));
          } else if (first && status == 'active') {
            pos.log('app', tr('تفعيل البرنامج على هذا الجهاز', 'Programme activé sur cet ordinateur'));
          }
        }
      } else if (status == 'active' || status == 'trial') {
        status = 'error';
      } else if (status == 'trial_ended' && _licence.isNotEmpty) {
        pos.db.setSetting('license', null);
      } else if (status == 'blocked' && _licence.isNotEmpty) {
        pos.db.setSetting('license', null);
        pos.log('app', tr('أوقف صاحب البرنامج هذا الجهاز', 'Ordinateur bloqué par l’éditeur'));
      }
    } catch (_) {
      status = 'offline';
    }
    if (_closed) return; // closed while the server was answering
    if (status == 'trial') {
      // Asks often, so the owner's approval replaces the trial soon.
      _timer = Timer(const Duration(minutes: 30), check);
    } else if (status == 'pending' || status == 'trial_ended' || status == 'offline' || status == 'error') {
      _timer = Timer(Duration(seconds: active ? 600 : 10), check);
    } else {
      _timer = Timer(const Duration(hours: 6), check);
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    _timer?.cancel();
    _tick?.cancel();
    super.dispose();
  }
}
