import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Cifrado de extremo a extremo entre dos equipos.
///
/// Cada equipo tiene un par de claves X25519. La clave compartida solo la
/// pueden calcular los dos extremos, así que un mensaje que se descifra bien
/// prueba quién lo envió.
class Identity {
  Identity._(this._pair, this.publicKey);

  final SimpleKeyPair _pair;
  final Uint8List publicKey;
  final Map<String, SecretKey> _cache = {};

  static final _x = X25519();
  static final _aead = Chacha20.poly1305Aead();

  String get id => base64Url.encode(publicKey);

  static Future<Identity> create([List<int>? seed]) async {
    final pair = seed == null
        ? await _x.newKeyPair()
        : await _x.newKeyPairFromSeed(seed);
    final pub = await pair.extractPublicKey();
    return Identity._(pair, Uint8List.fromList(pub.bytes));
  }

  Future<List<int>> seed() => _pair.extractPrivateKeyBytes();

  Future<SecretKey> _key(String peerId) async {
    final cached = _cache[peerId];
    if (cached != null) return cached;
    final shared = await _x.sharedSecretKey(
      keyPair: _pair,
      remotePublicKey: SimplePublicKey(
        base64Url.decode(peerId),
        type: KeyPairType.x25519,
      ),
    );
    final key = await Hkdf(
      hmac: Hmac.sha256(),
      outputLength: 32,
    ).deriveKey(secretKey: shared, info: utf8.encode('red_chat/1'));
    return _cache[peerId] = key;
  }

  /// El destinatario va autenticado para que nadie pueda reflejar un mensaje.
  Future<Uint8List> seal(
    String peerId,
    Map<String, dynamic> header, [
    List<int> payload = const [],
  ]) async {
    final head = utf8.encode(jsonEncode(header));
    final plain = BytesBuilder(copy: false)
      ..add((ByteData(4)..setUint32(0, head.length)).buffer.asUint8List())
      ..add(head)
      ..add(payload);
    final box = await _aead.encrypt(
      plain.takeBytes(),
      secretKey: await _key(peerId),
      aad: base64Url.decode(peerId),
    );
    return box.concatenation();
  }

  Future<(Map<String, dynamic>, Uint8List)> open(
    String peerId,
    Uint8List data,
  ) async {
    final plain = Uint8List.fromList(
      await _aead.decrypt(
        SecretBox.fromConcatenation(data, nonceLength: 12, macLength: 16),
        secretKey: await _key(peerId),
        aad: publicKey,
      ),
    );
    final n = ByteData.sublistView(plain, 0, 4).getUint32(0);
    final header = jsonDecode(
      utf8.decode(plain.sublist(4, 4 + n)),
    ) as Map<String, dynamic>;
    return (header, Uint8List.sublistView(plain, 4 + n));
  }

  /// Código de 6 cifras igual en ambos equipos, para comprobarlo a la vista.
  Future<String> code(String peerId) async {
    final ids = [id, peerId]..sort();
    final h = await Sha256().hash(utf8.encode(ids.join()));
    final n = (h.bytes[0] << 16 | h.bytes[1] << 8 | h.bytes[2]) % 1000000;
    return n.toString().padLeft(6, '0');
  }
}
