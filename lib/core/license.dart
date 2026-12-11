import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:ed25519_edwards/ed25519_edwards.dart' as ed;

/// Each till shows a machine code made from its motherboard and asks the
/// licence server for a licence. Once the owner approves it in the admin, the
/// server sends back a licence signed with its private key. The app only holds
/// the public key: it can check a licence but never make one, so reading the
/// program apart gives nothing away. A licence names one machine, so a copy on
/// another computer asks again and shows up in the admin.

/// Crockford base 32: no I, L, O or U, so nothing is read wrong over the phone.
const _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

/// This app's name on the licence server.
const licenseProduct = 'fastfood-pos';

const licenseServer = 'https://licenses.leknoucheaymen.com';

/// Public half of the server's key for [licenseProduct].
const licensePublicKey = 'Hmg0PdYxfyq23YcGVPZ/CGF7/OP2zT7qaIr9zipqtAA=';

/// Motherboard facts -> "ABCD-EFGH-JKMN-PQRS".
String machineCode(List<String> parts) {
  // Same recipe as IZI Market, so a computer shows the owner the same code in both apps.
  final hash = sha256.convert(utf8.encode('supermarket-pos/machine/${parts.join('|')}')).bytes;
  return _group(_base32(hash).substring(0, 16), 4);
}

/// The licence's contents if the server signed it, else null.
Map<String, dynamic>? readLicence(String publicKey, String licence) {
  try {
    final parts = licence.split('.');
    if (parts.length != 2) return null;
    final payload = _unb64(parts[0]);
    final signature = _unb64(parts[1]);
    final key = base64.decode(publicKey);
    if (signature.length != 64 || key.length != 32) return null;
    if (!ed.verify(ed.PublicKey(key), payload, signature)) return null;
    final data = jsonDecode(utf8.decode(payload));
    return data is Map<String, dynamic> ? data : null;
  } catch (_) {
    return null;
  }
}

/// Signed by the server, for this app and this machine.
bool licenceFits(String publicKey, String licence, String product, String machine) {
  final data = readLicence(publicKey, licence);
  return data != null && data['p'] == product && data['m'] == machine;
}

/// When a trial licence stops working; null for a licence for good.
DateTime? licenceEnd(String publicKey, String licence) {
  final x = readLicence(publicKey, licence)?['x'];
  return x is int ? DateTime.fromMillisecondsSinceEpoch(x * 1000) : null;
}

Uint8List _unb64(String s) => base64Url.decode(s.padRight((s.length + 3) ~/ 4 * 4, '='));

String _base32(List<int> bytes) {
  final b = StringBuffer();
  var bits = 0, value = 0;
  for (final byte in bytes) {
    value = (value << 8) | byte;
    bits += 8;
    while (bits >= 5) {
      b.write(_alphabet[(value >> (bits - 5)) & 31]);
      bits -= 5;
    }
    value &= (1 << bits) - 1;
  }
  return b.toString();
}

String _group(String s, int n) => [for (var i = 0; i < s.length; i += n) s.substring(i, i + n)].join('-');
