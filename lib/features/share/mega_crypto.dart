/// MEGA's encryption, as its public folders use it: AES-128 on single blocks (a node's key), CBC with a zero start (a node's
/// name), and CTR (a file's bytes, from any place in the file so a copy can go on from where it stopped).
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/block/aes.dart';
import 'package:pointycastle/api.dart' show KeyParameter;

/// MEGA's base64: URL-safe, without `=`, sometimes with `,` in it.
Uint8List megaB64(String s) {
  final t = s.replaceAll(',', '').replaceAll('-', '+').replaceAll('_', '/');
  return base64.decode(t + '=' * ((4 - t.length % 4) % 4));
}

String megaB64Encode(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

AESEngine _aes(Uint8List key, bool encrypt) => AESEngine()..init(encrypt, KeyParameter(key));

Uint8List _ecb(Uint8List key, Uint8List data, bool encrypt) {
  if (data.length % 16 != 0) throw const FormatException('not whole blocks');
  final aes = _aes(key, encrypt);
  final out = Uint8List(data.length);
  for (var i = 0; i < data.length; i += 16) {
    aes.processBlock(data, i, out, i);
  }
  return out;
}

Uint8List megaEcbDecrypt(Uint8List key, Uint8List data) => _ecb(key, data, false);
Uint8List megaEcbEncrypt(Uint8List key, Uint8List data) => _ecb(key, data, true);

/// CBC with a zero start and no padding (MEGA pads a name with zeros).
Uint8List megaCbcDecrypt(Uint8List key, Uint8List data) {
  if (data.length % 16 != 0) throw const FormatException('not whole blocks');
  final aes = _aes(key, false);
  final out = Uint8List(data.length);
  for (var i = 0; i < data.length; i += 16) {
    aes.processBlock(data, i, out, i);
    for (var j = 0; j < 16; j++) {
      out[i + j] ^= i == 0 ? 0 : data[i - 16 + j];
    }
  }
  return out;
}

Uint8List megaCbcEncrypt(Uint8List key, Uint8List data) {
  if (data.length % 16 != 0) throw const FormatException('not whole blocks');
  final aes = _aes(key, true);
  final out = Uint8List(data.length);
  final block = Uint8List(16);
  for (var i = 0; i < data.length; i += 16) {
    for (var j = 0; j < 16; j++) {
      block[j] = data[i + j] ^ (i == 0 ? 0 : out[i - 16 + j]);
    }
    aes.processBlock(block, 0, out, i);
  }
  return out;
}

/// AES-CTR over a file's bytes, starting at [offset]: the counter is the file's 8-byte [iv] then the block number (big-endian).
/// The same call encrypts and decrypts.
class MegaCtr {
  MegaCtr(Uint8List key, Uint8List iv, int offset)
      : _engine = _aes(key, true),
        _block = offset ~/ 16,
        _used = offset % 16 {
    _counter.setRange(0, 8, iv);
    _next();
  }

  final AESEngine _engine;
  final _counter = Uint8List(16);
  final _stream = Uint8List(16);
  int _block;
  int _used;

  void _next() {
    var b = _block;
    for (var i = 15; i >= 8; i--) {
      _counter[i] = b & 0xff;
      b >>= 8;
    }
    _engine.processBlock(_counter, 0, _stream, 0);
  }

  Uint8List process(List<int> data) {
    final out = Uint8List(data.length);
    for (var i = 0; i < data.length; i++) {
      if (_used == 16) {
        _block++;
        _used = 0;
        _next();
      }
      out[i] = data[i] ^ _stream[_used++];
    }
    return out;
  }
}
