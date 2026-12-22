import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:red_chat/core/envelope.dart';
import 'package:red_chat/core/node.dart';

Future<void> until(bool Function() ok) async {
  for (var i = 0; i < 1000 && !ok(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  expect(ok(), isTrue);
}

void main() {
  late Directory tmp;
  late Node a, b;

  Future<Node> node(String n, {String? dir}) => Node.start(
    dataDir: Directory('${tmp.path}/${dir ?? n}/data'),
    downloadDir: Directory('${tmp.path}/${dir ?? n}/down'),
    defaultName: n,
    discovery: false,
    port: 0,
  );

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('rc');
    a = await node('Ana');
    b = await node('Beto');
    await a.addByAddress('127.0.0.1', b.port);
  });

  tearDown(() async {
    await a.close();
    await b.close();
    await tmp.delete(recursive: true);
  });

  test('un equipo nuevo necesita aprobación antes de escribir', () async {
    expect(await a.sendText(b.id, 'hola'), 403);
    expect(b.messages, isEmpty);
    expect(b.pending.single.name, 'Ana');
    b.trust(a.id);
    // El primer mensaje llega solo al aceptar, sin escribirlo otra vez.
    await until(() => b.messages.length == 1 && !a.messages.single.failed);
    expect(b.messages.single.text, 'hola');
    expect(await b.sendText(a.id, 'qué tal'), 200);
    expect(a.messages.last.text, 'qué tal');
  });

  test('envía un archivo grande sin alterarlo y sin pisar otro', () async {
    await a.sendText(b.id, 'hola');
    b.trust(a.id);
    final r = Random(1);
    final bytes = List.generate(3 * 1024 * 1024 + 7, (_) => r.nextInt(256));
    final src = File('${tmp.path}/foto.bin')..writeAsBytesSync(bytes);
    File('${b.downloadDir.path}/foto.bin').writeAsStringSync('ya existía');

    expect(await a.sendFile(b.id, src.path), 200);
    final got = b.messages.last;
    await b.answerFile(got, true);
    await until(() => got.state == FileState.done);
    await until(() => a.messages.last.state == FileState.done);
    expect(got.path, endsWith('foto (1).bin'));
    expect(File(got.path!).readAsBytesSync(), bytes);
  });

  test('archivo rechazado y archivo vacío', () async {
    await a.sendText(b.id, 'hola');
    b.trust(a.id);
    final src = File('${tmp.path}/vacio.txt')..createSync();
    await a.sendFile(b.id, src.path);
    await b.answerFile(b.messages.last, false);
    await until(() => a.messages.last.state == FileState.rejected);
    await a.sendFile(b.id, src.path);
    await b.answerFile(b.messages.last, true);
    await until(() => b.messages.last.state == FileState.done);
    await until(() => a.messages.last.state == FileState.done);
  });

  test('un tercero no puede leer ni alterar un mensaje', () async {
    final x = await Identity.create(), y = await Identity.create();
    final z = await Identity.create();
    final sealed = await x.seal(y.id, {'t': 1});
    await expectLater(z.open(x.id, sealed), throwsA(anything));
    sealed[20] ^= 1;
    await expectLater(y.open(x.id, sealed), throwsA(anything));
  });

  test('conserva identidad, contactos e historial al reiniciar', () async {
    await a.sendText(b.id, 'hola');
    final id = a.id;
    await a.close();
    a = await node('otro', dir: 'Ana');
    expect(a.id, id);
    expect(a.name, 'Ana');
    expect(a.messages.single.text, 'hola');
    expect(a.peers[b.id]!.trusted, isTrue);
  });

  test('la búsqueda cubre el bloque /23', () {
    final all = Node.neighbours('192.168.0.61');
    expect(all, containsAll(['192.168.0.1', '192.168.1.20']));
    expect(all, isNot(contains('192.168.0.61')));
    expect(all.length, 507);
  });

  test('limpia nombres de archivo peligrosos', () {
    expect(Node.safeName('../../etc/passwd'), 'passwd');
    expect(Node.safeName(r'C:\x\..'), 'archivo');
    expect(Node.safeName('.oculto'), 'oculto');
  });

  test('de un favorito se recibe sin preguntar; bloqueado no entra', () async {
    await a.sendText(b.id, 'hola');
    b.setFavorite(a.id, true);
    final src = File('${tmp.path}/nota.txt')..writeAsStringSync('dato');
    await a.sendFile(b.id, src.path);
    await until(() => b.messages.last.state == FileState.done);
    expect(File(b.messages.last.path!).readAsStringSync(), 'dato');
    await until(() => a.messages.last.state == FileState.done);

    b.updateSettings(autoReceive: false);
    await a.sendFile(b.id, src.path);
    expect(b.messages.last.state, FileState.offered);

    b.block(a.id, true);
    expect(await a.sendText(b.id, 'sigo aquí'), 403);
    expect(b.pending, isEmpty);
  });
}
