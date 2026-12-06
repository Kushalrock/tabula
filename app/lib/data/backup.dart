// Backups and moving data between private mode and a server. One JSON format for everything:
//   { app: "tabula", v: 1, exported_at, entities: { <entity>: [records with id and updated_at] } }
// (the same as GET /api/export/json and POST /api/import on the server). A backup file is that JSON
// encrypted with a password the user picks: AES-256-GCM, key from PBKDF2-HMAC-SHA256, salt and nonce in
// the file's header:
//   { app: "tabula", v: 1, encrypted: { cipher, kdf, iterations, salt, nonce }, data: base64(ciphertext+tag) }
// Restoring merges by id with the newer `updated_at` winning (Store.merge), so nothing is ever duplicated.

import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import '../schema/entities.g.dart' show entityNames;
import 'store.dart';

class BackupError implements Exception {
  final String message;
  BackupError(this.message);
  @override
  String toString() => message;
}

const backupApp = 'tabula';
const backupVersion = 1;
const _iterations = 210000;

/// Everything on this phone as the export JSON.
Map<String, dynamic> exportJson(Store store, [DateTime? now]) => {
      'app': backupApp,
      'v': backupVersion,
      'exported_at': (now ?? DateTime.now()).toUtc().toIso8601String(),
      'entities': store.allRecords(),
    };

/// True when the file is an encrypted backup (needs the password).
bool isEncrypted(Map<String, dynamic> file) => file['encrypted'] is Map;

/// Reads a file's bytes as JSON and checks it is a Tabula file.
Map<String, dynamic> readFile(List<int> bytes) {
  Object? j;
  try {
    j = jsonDecode(utf8.decode(bytes));
  } catch (_) {
    throw BackupError('This is not a Tabula file.');
  }
  if (j is! Map || j['app'] != backupApp) throw BackupError('This is not a Tabula file.');
  final v = j['v'];
  if (v is! int || v > backupVersion) throw BackupError('This file is from a newer Tabula. Update the app first.');
  return j.cast<String, dynamic>();
}

/// The records in an (unencrypted) export, by entity. Unknown entities are left out.
Map<String, List<Map<String, dynamic>>> recordsOf(Map<String, dynamic> file) {
  final ents = file['entities'];
  if (ents is! Map) throw BackupError('This file has no records.');
  return {
    for (final MapEntry(:key, :value) in ents.entries)
      if (entityNames.contains(key) && value is List) key as String: [for (final r in value) if (r is Map) r.cast<String, dynamic>()],
  };
}

/// Encrypts the export JSON with `password`. Slow on purpose (key stretching), so it runs off the UI thread.
Future<Uint8List> encryptBackup(Map<String, dynamic> export, String password) {
  final plain = jsonEncode(export);
  final rnd = Random.secure();
  final salt = Uint8List.fromList(List.generate(16, (_) => rnd.nextInt(256)));
  final nonce = Uint8List.fromList(List.generate(12, (_) => rnd.nextInt(256)));
  return Isolate.run(() {
    final key = _key(password, salt, _iterations);
    final data = _gcm(true, key, nonce).process(Uint8List.fromList(utf8.encode(plain)));
    final file = {
      'app': backupApp,
      'v': backupVersion,
      'encrypted': {
        'cipher': 'AES-256-GCM', 'kdf': 'PBKDF2-HMAC-SHA256', 'iterations': _iterations,
        'salt': base64.encode(salt), 'nonce': base64.encode(nonce),
      },
      'data': base64.encode(data),
    };
    return Uint8List.fromList(utf8.encode(jsonEncode(file)));
  });
}

/// Opens an encrypted backup. Throws [BackupError] on a wrong password or a damaged file.
Future<Map<String, dynamic>> decryptBackup(Map<String, dynamic> file, String password) async {
  final h = (file['encrypted'] as Map).cast<String, dynamic>();
  if (h['cipher'] != 'AES-256-GCM' || h['kdf'] != 'PBKDF2-HMAC-SHA256') throw BackupError('This backup uses a format this app does not know.');
  final Uint8List salt, nonce, data;
  final iterations = h['iterations'];
  try {
    salt = base64.decode(h['salt'] as String);
    nonce = base64.decode(h['nonce'] as String);
    data = base64.decode(file['data'] as String);
  } catch (_) {
    throw BackupError('This backup is damaged.');
  }
  if (iterations is! int || iterations < 1) throw BackupError('This backup is damaged.');
  final plain = await Isolate.run(() {
    try {
      return utf8.decode(_gcm(false, _key(password, salt, iterations), nonce).process(data));
    } catch (_) {
      return null;
    }
  });
  if (plain == null) throw BackupError('Wrong password, or the file is damaged.');
  return readFile(utf8.encode(plain));
}

Uint8List _key(String password, Uint8List salt, int iterations) {
  final d = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))..init(Pbkdf2Parameters(salt, iterations, 32));
  return d.process(Uint8List.fromList(utf8.encode(password)));
}

GCMBlockCipher _gcm(bool encrypt, Uint8List key, Uint8List nonce) =>
    GCMBlockCipher(AESEngine())..init(encrypt, AEADParameters(KeyParameter(key), 128, nonce, Uint8List(0)));

/// File name for a backup or export made today.
String backupFileName({required bool encrypted, DateTime? now}) {
  final d = (now ?? DateTime.now()).toIso8601String().substring(0, 10);
  return encrypted ? 'tabula-backup-$d.json' : 'tabula-export-$d.json';
}
