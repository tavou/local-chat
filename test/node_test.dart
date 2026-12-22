import 'dart:convert';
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
    claudeAt: 0,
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

  Future<(int, Map<String, dynamic>)> rpc(
    String method, [
    Map<String, dynamic> params = const {},
    String? token,
    String? origin,
  ]) async {
    final client = HttpClient();
    final req = await client.post('127.0.0.1', a.claude.port, '/mcp');
    req.headers.set('authorization', 'Bearer ${token ?? a.claudeToken}');
    if (origin != null) req.headers.set('origin', origin);
    req.add(
      utf8.encode(jsonEncode({'id': 1, 'method': method, 'params': params})),
    );
    final res = await req.close();
    final body = await utf8.decodeStream(res);
    client.close();
    return (
      res.statusCode,
      body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(body) as Map<String, dynamic>,
    );
  }

  Future<(bool, String)> tool(String name, Map<String, dynamic> args) async {
    final (_, j) = await rpc('tools/call', {'name': name, 'arguments': args});
    final r = j['result'];
    return (r['isError'] as bool, r['content'][0]['text'] as String);
  }

  test(
    'Claude lee, espera y envía; con clave, límite y sin secretos',
    () async {
      await a.sendText(b.id, 'hola');
      b.trust(a.id);
      await until(() => b.messages.length == 1);
      expect(a.claude.running, isFalse);
      await a.setClaude(enabled: true);

      expect((await rpc('tools/list', {}, 'mala')).$1, 401);
      expect((await rpc('tools/list', {}, null, 'http://x.test')).$1, 403);
      final (_, list) = await rpc('tools/list');
      expect((list['result']['tools'] as List).length, 6);

      final waiting = tool('wait_for_message', {'contact': 'beto'});
      await b.sendText(a.id, 'dato de Beto');
      expect((await waiting).$2, contains('dato de Beto'));
      expect(
        (await tool('wait_for_message', {
          'contact': 'Beto',
          'timeout_seconds': 1,
        })).$2,
        'Todavía no llega nada.',
      );

      expect(
        (await tool('send_message', {'contact': 'Beto', 'text': 'ok'})).$2,
        'Entregado.',
      );
      expect(b.messages.last.viaClaude, isTrue);

      final file = File('${tmp.path}/informe.txt')..writeAsStringSync('x');
      final args = {'contact': 'Beto', 'path': file.path};
      expect((await tool('send_file', args)).$1, isTrue);
      await a.setClaude(files: true);
      final secret = File('${tmp.path}/.ssh/id')..createSync(recursive: true);
      expect(
        (await tool('send_file', {'contact': 'Beto', 'path': secret.path})).$1,
        isTrue,
      );
      final state = '${a.dataDir.path}/state.json';
      expect(
        (await tool('send_file', {'contact': 'Beto', 'path': state})).$1,
        isTrue,
      );
      expect((await tool('send_file', args)).$1, isFalse);

      a.claudeTurns = claudeTurnLimit;
      expect(
        (await tool('send_message', {'contact': 'Beto', 'text': 'más'})).$1,
        isTrue,
      );
      await a.sendText(b.id, 'sigue');
      expect(
        (await tool('send_message', {'contact': 'Beto', 'text': 'más'})).$1,
        isFalse,
      );
    },
  );

  test('el zumbido llega una vez, con pausa, y no si está bloqueado', () async {
    await a.sendText(b.id, 'hola');
    b.trust(a.id);
    await until(() => b.messages.length == 1);
    final heard = b.notices.firstWhere((n) => n.buzz);
    expect(await a.sendBuzz(b.id), 200);
    expect((await heard).body, '¡Zumbido!');
    expect(b.messages.last.buzz, isTrue);
    expect(await a.sendBuzz(b.id), 429);
    b.block(a.id, true);
    expect(await b.sendBuzz(a.id), isNot(429));
  });

  test('conectar Claude conserva la configuración que ya había', () async {
    final claude = ClaudeConfig({'CLAUDE_CONFIG_DIR': tmp.path});
    claude.file.writeAsStringSync(
      '{"tema":"oscuro","mcpServers":{"otro":{"type":"stdio"}}}',
    );
    await claude.connect('clave');
    expect(await claude.connected('clave'), isTrue);
    var saved = jsonDecode(claude.file.readAsStringSync());
    expect(saved['tema'], 'oscuro');
    expect(saved['mcpServers'].keys, containsAll(['otro', 'local-chat']));
    await claude.disconnect();
    saved = jsonDecode(claude.file.readAsStringSync());
    expect(saved['mcpServers'].keys, ['otro']);

    claude.file.writeAsStringSync('esto no es JSON');
    await expectLater(claude.connect('clave'), throwsA(anything));
    expect(claude.file.readAsStringSync(), 'esto no es JSON');
  });

  test('una reinstalación no deja el equipo repetido', () async {
    final old = Peer(id: 'viejo', name: 'Beto', trusted: true);
    a.peers[old.id] = old;
    expect(a.visiblePeers.map((p) => p.id), [b.id]);
    a.remove(old.id);
    expect(a.peers.keys, [b.id]);
  });

  test('el sonido propio solo admite WAV', () async {
    final bad = File('${tmp.path}/x.wav')
      ..writeAsStringSync('no es audio real');
    expect(await a.setBuzzSound(bad.path), isFalse);
    expect(await a.setBuzzSound('assets/buzz.wav'), isTrue);
    expect(a.buzzSound.existsSync(), isTrue);
    expect(await a.setBuzzSound(null), isTrue);
    expect(a.buzzSound.existsSync(), isFalse);
  });

  test('los equipos antiguos desaparecen de la lista', () async {
    void addPeer(String id, String name) =>
        a.peers[id] = Peer(id: id, name: name, trusted: true);
    void talked(String id, int day) => a.messages.add(
      Message(
        id: 'm$id',
        peerId: id,
        mine: true,
        text: 'hola',
        time: DateTime(2026, 1, day),
      ),
    );
    addPeer('sin-chat', 'Adolfo');
    addPeer('viejo', 'Adolfo');
    addPeer('nuevo', 'adolfo ');
    talked('viejo', 1);
    talked('nuevo', 2);
    expect(a.visiblePeers.map((p) => p.id), [b.id, 'nuevo']);
  });

  test('el color y el icono llegan al otro equipo', () async {
    a
      ..color = 3
      ..icon = 5;
    await a.sendText(b.id, 'hola');
    await until(() => b.peers[a.id]?.icon == 5);
    expect(b.peers[a.id]!.color, 3);
  });
}
