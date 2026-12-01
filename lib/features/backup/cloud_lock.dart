/// The Cloud Library settings locked with a password, so they can travel in a backup. Only when the
/// owner asks for it: a backup never holds them unlocked.
library;

import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../cloud/cloud_models.dart';

/// Shorter passwords are guessed too quickly by anyone holding the file.
const cloudPasswordLeast = 8;

/// How many times the password is mixed (more makes guessing slower).
const cloudLockRounds = 200000;

class CloudLockException implements Exception {
  const CloudLockException(this.message);
  final String message;
  @override
  String toString() => message;
}

Future<SecretKey> _key(String password, List<int> salt, int rounds) =>
    Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: rounds, bits: 256).deriveKeyFromPassword(password: password, nonce: salt);

/// [config] as a locked block (AES-256-GCM under a key made from [password]).
Future<Map<String, dynamic>> lockCloudConfig(CloudConfig config, String password, {int rounds = cloudLockRounds}) async {
  if (password.length < cloudPasswordLeast) {
    throw const CloudLockException('Use a password of at least $cloudPasswordLeast characters.');
  }
  final random = Random.secure();
  final salt = List<int>.generate(16, (_) => random.nextInt(256));
  final cipher = AesGcm.with256bits();
  final box = await cipher.encrypt(
    utf8.encode(jsonEncode({
      'account': config.accountId,
      'bucket': config.bucket,
      'url': config.publicUrl,
      'keyId': config.accessKeyId,
      'secret': config.secretKey,
    })),
    secretKey: await _key(password, salt, rounds),
  );
  return {
    'v': 1,
    'kdf': 'pbkdf2-sha256',
    'rounds': rounds,
    'salt': base64Encode(salt),
    'nonce': base64Encode(box.nonce),
    'data': base64Encode(box.cipherText),
    'mac': base64Encode(box.mac.bytes),
  };
}

/// What [lockCloudConfig] locked. Throws [CloudLockException] for a wrong password or a damaged block.
Future<CloudConfig> unlockCloudConfig(Map<String, dynamic> locked, String password) async {
  const damaged = CloudLockException('The cloud settings in this backup are damaged.');
  final List<int> salt, nonce, data, mac;
  final int rounds;
  try {
    if (locked['v'] != 1 || locked['kdf'] != 'pbkdf2-sha256') throw damaged;
    rounds = (locked['rounds'] as num).toInt();
    salt = base64Decode(locked['salt'] as String);
    nonce = base64Decode(locked['nonce'] as String);
    data = base64Decode(locked['data'] as String);
    mac = base64Decode(locked['mac'] as String);
  } catch (_) {
    throw damaged;
  }
  // A file cannot ask for endless work.
  if (rounds < 1 || rounds > 2000000) throw damaged;
  final List<int> clear;
  try {
    clear = await AesGcm.with256bits().decrypt(SecretBox(data, nonce: nonce, mac: Mac(mac)),
        secretKey: await _key(password, salt, rounds));
  } on SecretBoxAuthenticationError {
    throw const CloudLockException("That password doesn't open it.");
  } catch (_) {
    throw damaged;
  }
  final j = jsonDecode(utf8.decode(clear)) as Map<String, dynamic>;
  String text(String k) => j[k] is String ? j[k] as String : '';
  return CloudConfig(
      accountId: text('account'),
      bucket: text('bucket'),
      publicUrl: text('url'),
      accessKeyId: text('keyId'),
      secretKey: text('secret'));
}

/// Locking and unlocking away from the screen's thread (replaced in tests).
class CloudLock {
  const CloudLock();

  Future<Map<String, dynamic>> lock(CloudConfig config, String password) =>
      compute(_lockThere, (config: config, password: password));

  Future<CloudConfig> unlock(Map<String, dynamic> locked, String password) =>
      compute(_unlockThere, (locked: locked, password: password));
}

Future<Map<String, dynamic>> _lockThere(({CloudConfig config, String password}) a) => lockCloudConfig(a.config, a.password);
Future<CloudConfig> _unlockThere(({Map<String, dynamic> locked, String password}) a) => unlockCloudConfig(a.locked, a.password);

final cloudLockProvider = Provider<CloudLock>((ref) => const CloudLock());
