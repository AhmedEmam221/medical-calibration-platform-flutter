import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sqflite/sqflite.dart';

import 'model.dart';

class Vault {
  static const secure = FlutterSecureStorage();
  final cipher = AesGcm.with256bits();
  final Database db;
  final SecretKey key;
  Vault(this.db, this.key);
  static Future<Vault> open() async {
    var secret = await secure.read(key: 'vault.v1');
    if (secret == null) {
      secret = base64Encode(
        await (await AesGcm.with256bits().newSecretKey()).extractBytes(),
      );
      await secure.write(key: 'vault.v1', value: secret);
    }
    final db = await openDatabase(
      'field.db',
      version: 1,
      onCreate: (d, _) => d.execute(
        'CREATE TABLE records(scope TEXT PRIMARY KEY, body BLOB NOT NULL)',
      ),
    );
    return Vault(db, SecretKey(base64Decode(secret)));
  }

  Future<Json> read(String scope) async {
    final result = await db.query(
      'records',
      where: 'scope=?',
      whereArgs: [scope],
    );
    if (result.isEmpty) return {};
    final box = SecretBox.fromConcatenation(
      result.single['body'] as Uint8List,
      nonceLength: 12,
      macLength: 16,
    );
    return jsonDecode(
      utf8.decode(
        await cipher.decrypt(box, secretKey: key, aad: utf8.encode(scope)),
      ),
    );
  }

  Future<void> tail = Future.value();
  // Snapshot before yielding. Serialize writes so a slower encryption cannot undo a newer edit.
  Future<void> write(String scope, Json state) {
    final data = utf8.encode(jsonEncode(state));
    final future = tail.then((_) async {
      final box = await cipher.encrypt(
        data,
        secretKey: key,
        aad: utf8.encode(scope),
      );
      await db.transaction(
        (tx) => tx.insert('records', {
          'scope': scope,
          'body': box.concatenation(),
        }, conflictAlgorithm: ConflictAlgorithm.replace),
      );
    });
    tail = future.catchError((Object _) {});
    return future;
  }
}
