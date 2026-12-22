import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'envelope.dart';
import 'mcp.dart';
import 'models.dart';

export 'claude_config.dart';
export 'mcp.dart';
export 'models.dart';

const discoveryPort = 53535;
const _group = '224.0.0.167';
const _chunk = 512 * 1024;
const _maxBody = _chunk + 16 * 1024;

/// Un equipo de la red: se anuncia, recibe y envía. No depende de Flutter.
class Node {
  Node._(this.dataDir, this.downloadDir, this.identity, this.name);

  /// Mi color y mi dibujo, como los verán los demás.
  int color = 0;
  int icon = 0;

  final Directory dataDir;
  Directory downloadDir;

  /// Recibir sin preguntar los archivos de equipos favoritos.
  bool autoReceive = true;
  bool keepHistory = true;

  /// Conector de Claude: apagado hasta que la persona lo active.
  bool claudeEnabled = false;
  bool claudeFiles = false;
  String claudeToken = '';

  /// Envíos seguidos de Claude desde la última vez que escribió la persona.
  int claudeTurns = 0;
  late final ClaudeBridge claude = ClaudeBridge(this);
  int _claudeWanted = claudePort;

  final _notices = StreamController<Notice>.broadcast();

  /// Novedades de otros equipos, para avisar a la persona.
  Stream<Notice> get notices => _notices.stream;
  final Identity identity;
  String name;

  final Map<String, Peer> peers = {};
  final List<Message> messages = [];
  final _changes = StreamController<void>.broadcast();
  Stream<void> get changes => _changes.stream;

  HttpServer? _server;
  RawDatagramSocket? _udp;
  Timer? _timer;
  Timer? _saveTimer;
  final _scanner = HttpClient()
    ..connectionTimeout = const Duration(milliseconds: 800);
  bool _closed = false;
  bool _scanning = false;
  int _ticks = 0;

  /// Direcciones de este equipo, para mostrarlas y saber dónde buscar.
  List<String> addresses = [];
  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  final Map<String, _Incoming> _incoming = {};

  String get id => identity.id;
  int get port => _server!.port;

  File get _stateFile => File('${dataDir.path}/state.json');

  static Future<Node> start({
    required Directory dataDir,
    required Directory downloadDir,
    required String defaultName,
    bool discovery = true,
    int claudeAt = claudePort,
    int port = discoveryPort,
  }) async {
    await dataDir.create(recursive: true);
    await downloadDir.create(recursive: true);
    final file = File('${dataDir.path}/state.json');
    Map<String, dynamic> saved = {};
    if (await file.exists()) {
      saved = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    }
    final identity = await Identity.create(
      saved['seed'] == null ? null : base64.decode(saved['seed']),
    );
    final node = Node._(
      dataDir,
      downloadDir,
      identity,
      saved['name'] ?? defaultName,
    );
    node
      ..color = saved['color'] ?? 0
      ..icon = saved['icon'] ?? 0
      ..autoReceive = saved['autoReceive'] ?? true
      ..keepHistory = saved['keepHistory'] ?? true
      ..claudeEnabled = saved['claudeEnabled'] ?? false
      ..claudeFiles = saved['claudeFiles'] ?? false
      ..claudeToken = saved['claudeToken'] ?? ''
      .._claudeWanted = claudeAt;
    if (node.claudeToken.isEmpty)
      node.claudeToken = node._newId() + node._newId();
    if (saved['folder'] != null) {
      final chosen = Directory(saved['folder']);
      if (await chosen.exists()) node.downloadDir = chosen;
    }
    for (final p in saved['peers'] ?? []) {
      final peer = Peer.fromJson(p);
      node.peers[peer.id] = peer;
    }
    for (final m in saved['messages'] ?? []) {
      node.messages.add(Message.fromJson(m));
    }
    await node._listen(port);
    if (discovery) await node._discover();
    await node._applyClaude();
    await node.save();
    return node;
  }

  Future<void> _saving = Future.value();

  /// Los guardados van en fila: dos a la vez se pisarían el archivo temporal.
  Future<void> save() {
    _saveTimer?.cancel();
    return _saving = _saving.then((_) => _write(), onError: (_) => _write());
  }

  Future<void> _write() async {
    final data = jsonEncode({
      'seed': base64.encode(await identity.seed()),
      'name': name,
      'color': color,
      'icon': icon,
      'peers': peers.values.map((p) => p.toJson()).toList(),
      'messages': keepHistory ? messages.map((m) => m.toJson()).toList() : [],
      'autoReceive': autoReceive,
      'keepHistory': keepHistory,
      'claudeEnabled': claudeEnabled,
      'claudeFiles': claudeFiles,
      'claudeToken': claudeToken,
      'folder': downloadDir.path,
    });
    final tmp = File('${_stateFile.path}.tmp');
    await tmp.writeAsString(data, flush: true);
    await tmp.rename(_stateFile.path);
  }

  void _changed({bool persist = true}) {
    if (_changes.isClosed) return;
    _changes.add(null);
    if (persist) {
      _saveTimer?.cancel();
      _saveTimer = Timer(const Duration(milliseconds: 300), save);
    }
  }

  Future<void> close() async {
    _closed = true;
    await claude.stop();
    _timer?.cancel();
    _udp?.close();
    _scanner.close(force: true);
    _client.close(force: true);
    await _server?.close(force: true);
    for (final i in _incoming.values) {
      await i.abort();
    }
    await save();
    await _changes.close();
    await _notices.close();
  }

  // ---------------------------------------------------------------- red

  Future<void> _listen(int wanted) async {
    try {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, wanted);
    } on SocketException {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    }
    _server!.listen(_handle);
  }

  Future<void> _discover() async {
    await _refreshAddresses();
    await _openUdp();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _tick());
    announce();
    unawaited(scan());
  }

  Future<void> _tick() async {
    _ticks++;
    await _refreshAddresses();
    if (_closed) return;
    // Un envío rechazado (sin red, cambio de wifi) cierra el socket.
    if (_udp == null) await _openUdp();
    announce();
    // Saludar a los conocidos los mantiene visibles sin depender de anuncios.
    for (final p in peers.values.toList()) {
      if (p.host != null) unawaited(_hello(p.host!, p.port));
    }
    if (_ticks % 5 == 0 && !peers.values.any((p) => p.online)) {
      unawaited(scan());
    }
    _changed(persist: false);
  }

  Future<void> _openUdp() async {
    try {
      final udp = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        discoveryPort,
        reuseAddress: true,
        reusePort: !Platform.isWindows && !Platform.isAndroid,
      );
      if (_closed) return udp.close();
      udp.broadcastEnabled = true;
      try {
        udp.joinMulticast(InternetAddress(_group));
      } catch (_) {
        // Sin multidifusión queda la difusión general.
      }
      void lost() {
        udp.close();
        if (_udp == udp) _udp = null;
      }

      udp.listen(
        (event) {
          if (event != RawSocketEvent.read) return;
          final dg = udp.receive();
          if (dg != null) _onBeacon(dg);
        },
        onError: (_) => lost(),
        onDone: lost,
      );
      _udp = udp;
    } on SocketException {
      // Se reintenta en el siguiente ciclo.
    }
  }

  Future<void> _refreshAddresses() async {
    try {
      final found = await NetworkInterface.list(type: InternetAddressType.IPv4);
      addresses = [
        for (final i in found)
          // Datos móviles, VPN y redes virtuales no son la red local.
          if (!RegExp('^(rmnet|ccmni|tun|ppp|docker|br-|veth)')
              .hasMatch(i.name))
            for (final a in i.addresses)
              if (_isPrivate(a.rawAddress)) a.address,
      ];
    } catch (_) {
      // Se conserva la lista anterior.
    }
  }

  static bool _isPrivate(List<int> ip) =>
      ip[0] == 10 ||
      (ip[0] == 192 && ip[1] == 168) ||
      (ip[0] == 172 && ip[1] >= 16 && ip[1] < 32);

  /// Direcciones a probar: el bloque /23 alrededor de la propia, empezando por
  /// su /24. Muchas oficinas reparten .0.x y .1.x dentro de la misma red.
  static List<String> neighbours(String own) {
    final ip = own.split('.').map(int.parse).toList();
    return [
      for (final third in [ip[2], ip[2] ^ 1])
        for (var last = 1; last < 255; last++)
          if (third != ip[2] || last != ip[3]) '${ip[0]}.${ip[1]}.$third.$last',
    ];
  }

  /// Busca equipos preguntando uno por uno, sin difusión.
  Future<void> scan() async {
    if (_scanning) return;
    _scanning = true;
    try {
      final targets = {for (final a in addresses) ...neighbours(a)}.iterator;
      Future<void> worker() async {
        while (!_closed && targets.moveNext()) {
          await _hello(targets.current, discoveryPort);
        }
      }

      await Future.wait([for (var i = 0; i < 48; i++) worker()]);
    } finally {
      _scanning = false;
    }
  }

  /// Se presenta a una dirección; así los dos equipos quedan registrados.
  Future<void> _hello(String host, int peerPort) async {
    try {
      final req = await _scanner.post(host, peerPort, '/hi');
      req.write(jsonEncode(_card));
      final res = await req.close().timeout(const Duration(seconds: 2));
      final j = jsonDecode(await utf8.decodeStream(res));
      if (_closed || j['app'] != 'red_chat' || j['id'] == id) return;
      _seen(j['id'], j, host, j['port']);
    } catch (_) {
      // Lo normal: en esa dirección no hay nadie.
    }
  }

  Map<String, dynamic> get _card => {
    'app': 'red_chat',
    'id': id,
    'name': name,
    'port': port,
    'color': color,
    'icon': icon,
  };

  void announce() {
    final data = utf8.encode(jsonEncode(_card));
    for (final target in [_group, '255.255.255.255']) {
      try {
        _udp?.send(data, InternetAddress(target), discoveryPort);
      } catch (_) {
        // iOS puede bloquearlo si no tiene el permiso de multidifusión.
      }
    }
  }

  void _onBeacon(Datagram dg) {
    try {
      final j = jsonDecode(utf8.decode(dg.data)) as Map<String, dynamic>;
      if (j['app'] != 'red_chat' || j['id'] == id) return;
      final isNew = peers[j['id']]?.online != true;
      _seen(j['id'], j, dg.address.address, j['port']);
      // Responder directo ayuda a quien no puede recibir difusiones.
      if (isNew) {
        _udp?.send(utf8.encode(jsonEncode(_card)), dg.address, discoveryPort);
      }
    } catch (_) {
      // Paquetes ajenos o mal formados se ignoran.
    }
  }

  Peer _seen(String peerId, Map card, String host, int peerPort) {
    final peerName = card['name'] as String;
    // Llega de la red: solo se aceptan números pequeños.
    int pick(Object? v) => v is int && v >= 0 && v < 64 ? v : 0;
    final wasOnline = peers[peerId]?.online ?? false;
    final p = peers.putIfAbsent(
      peerId,
      () => Peer(id: peerId, name: _clip(peerName)),
    );
    p
      ..name = _clip(peerName)
      ..color = pick(card['color'])
      ..icon = pick(card['icon'])
      ..host = host
      ..port = peerPort
      ..lastSeen = DateTime.now();
    _changed(persist: p.trusted);
    // Al volver a la red se entrega lo que quedó esperando.
    if (!wasOnline && p.trusted) unawaited(flush(peerId));
    return p;
  }

  static String _clip(String s) => s.length > 40 ? s.substring(0, 40) : s;

  /// Conexión manual, para redes que no dejan pasar los anuncios.
  Future<Peer> addByAddress(String host, [int peerPort = discoveryPort]) async {
    final req = await _client.get(host, peerPort, '/who');
    final res = await req.close();
    final j = jsonDecode(await utf8.decodeStream(res)) as Map<String, dynamic>;
    if (j['app'] != 'red_chat' || j['id'] == id) {
      throw const FormatException('No es otro equipo de Local Chat');
    }
    return _seen(j['id'], j, host, j['port']);
  }

  // ---------------------------------------------------------- recibir

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    try {
      if (req.method == 'GET' && req.uri.path == '/who') {
        res.write(jsonEncode(_card));
      } else if (req.method == 'POST' && req.uri.path == '/hi') {
        res.statusCode = await _greeted(req);
        if (res.statusCode == 200) res.write(jsonEncode(_card));
      } else if (req.method == 'POST' && req.uri.path == '/m') {
        res.statusCode = await _receive(req);
      } else {
        res.statusCode = 404;
      }
    } catch (_) {
      res.statusCode = 400;
    }
    await res.close();
  }

  Future<int> _greeted(HttpRequest req) async {
    final body = BytesBuilder(copy: false);
    await for (final part in req) {
      body.add(part);
      if (body.length > 1024) return 413;
    }
    final j = jsonDecode(utf8.decode(body.takeBytes()));
    if (j['app'] != 'red_chat' || j['id'] == id) return 400;
    if (base64Url.decode(j['id']).length != 32) return 400;
    _seen(j['id'], j, req.connectionInfo!.remoteAddress.address, j['port']);
    return 200;
  }

  Future<int> _receive(HttpRequest req) async {
    final from = req.headers.value('x-from');
    if (from == null || base64Url.decode(from).length != 32) return 400;
    final body = BytesBuilder(copy: false);
    await for (final part in req) {
      body.add(part);
      if (body.length > _maxBody) return 413;
    }
    final (header, payload) = await identity.open(from, body.takeBytes());
    final peer = _seen(
      from,
      header,
      req.connectionInfo!.remoteAddress.address,
      header['port'],
    );
    if (peer.blocked) return 403;
    if (!peer.trusted) {
      if (!_pending.contains(from)) {
        _pending.add(from);
        _notify(Notice(from, peer.name, 'Quiere escribirte'));
        _changed(persist: false);
      }
      return 403;
    }
    switch (header['type']) {
      case 'accepted':
        unawaited(flush(from));
      case 'buzz':
        // Uno cada tanto: nadie puede dejar el equipo temblando.
        if (!_mayBuzz('de $from')) return 429;
        _add(
          Message(
            id: header['id'],
            peerId: from,
            mine: false,
            text: 'Zumbido',
            time: DateTime.now(),
            buzz: true,
          ),
        );
        _notify(Notice(from, peer.name, '¡Zumbido!', buzz: true));
      case 'msg':
        final text = Message(
          id: header['id'],
          peerId: from,
          mine: false,
          text: header['text'],
          time: DateTime.now(),
          viaClaude: header['claude'] == true,
        );
        if (_add(text)) _notify(Notice(from, peer.name, text.text));
      case 'offer':
        final size = header['size'] as int;
        if (size < 0) return 400;
        final offer = Message(
          id: header['id'],
          peerId: from,
          mine: false,
          text: safeName(header['file']),
          size: size,
          state: FileState.offered,
          time: DateTime.now(),
          viaClaude: header['claude'] == true,
        );
        if (_add(offer)) {
          _notify(Notice(from, peer.name, 'Archivo: ${offer.text}'));
          if (peer.favorite && autoReceive) {
            unawaited(answerFile(offer, true));
          }
        }
      case 'answer':
        final m = _find(from, header['id'], mine: true);
        if (m == null || m.state != FileState.offered) return 409;
        if (header['accept'] == true) {
          unawaited(_upload(peer, m));
        } else {
          m.state = FileState.rejected;
          _changed();
        }
      case 'chunk':
        return _onChunk(from, header, payload);
      default:
        return 400;
    }
    return 200;
  }

  final Set<String> _pending = {};

  /// Equipos que intentaron escribir y esperan tu aprobación.
  List<Peer> get pending => [for (final i in _pending) peers[i]!];

  void trust(String peerId) {
    final p = peers[peerId]!..trusted = true;
    _pending.remove(peerId);
    _changed();
    // Avisa para que el otro entregue lo que no pudo.
    if (p.host != null) unawaited(_post(p, {'type': 'accepted'}));
  }

  final Map<String, Future<void>> _flushing = {};

  /// Reintenta, en orden, lo enviado hoy que aún no llegó.
  Future<void> flush(
    String peerId,
  ) => _flushing[peerId] ??= _flush(peerId).whenComplete(() {
    // Sin devolver nada: devolver el futuro lo dejaría esperándose a sí mismo.
    _flushing.remove(peerId);
  });

  Future<void> _flush(String peerId) async {
    final since = DateTime.now().subtract(const Duration(days: 1));
    final waiting = [
      for (final m in messages)
        if (m.mine && m.failed && m.peerId == peerId && m.time.isAfter(since))
          m,
    ];
    for (final m in waiting) {
      if (_closed || await _deliver(peers[peerId]!, m) != 200) break;
    }
  }

  /// Envía el texto, o la oferta si es un archivo.
  Future<int> _deliver(Peer peer, Message m) async {
    if (m.isFile) {
      if (!await File(m.path!).exists()) return 0;
      m
        ..state = FileState.offered
        ..transferred = 0;
    }
    m.failed = false;
    final code = await _post(peer, {
      'id': m.id,
      'claude': m.viaClaude,
      if (m.isFile) ...{
        'type': 'offer',
        'file': m.text,
        'size': m.size,
      } else ...{
        'type': 'msg',
        'text': m.text,
      },
    });
    if (code != 200) {
      m.failed = true;
      if (m.isFile) m.state = FileState.failed;
    }
    _changed();
    return code;
  }

  /// Marcar favorito implica confiar en el equipo.
  void setFavorite(String peerId, bool value) {
    final p = peers[peerId]!;
    p.favorite = value;
    if (value) trust(peerId);
    _changed();
  }

  /// Deja de confiar: tendrá que pedir permiso otra vez.
  void revoke(String peerId) {
    peers[peerId]!
      ..trusted = false
      ..favorite = false;
    _changed();
  }

  void block(String peerId, bool value) {
    revoke(peerId);
    peers[peerId]!.blocked = value;
    _pending.remove(peerId);
    _changed();
  }

  /// Sonido elegido por la persona; si no hay, se usa el de la app.
  File get buzzSound => File('${dataDir.path}/zumbido.wav');

  /// Guarda una copia. Solo WAV, que todos los sistemas saben reproducir.
  Future<bool> setBuzzSound(String? path) async {
    if (path == null) {
      if (await buzzSound.exists()) await buzzSound.delete();
    } else {
      final source = File(path);
      if (await source.length() > 2 * 1024 * 1024) return false;
      final head = await source.openRead(0, 12).expand((b) => b).toList();
      if (head.length < 12 ||
          String.fromCharCodes(head, 0, 4) != 'RIFF' ||
          String.fromCharCodes(head, 8, 12) != 'WAVE') {
        return false;
      }
      await source.copy(buzzSound.path);
    }
    _changed(persist: false);
    return true;
  }

  /// La lista se limpia sola. Un equipo sin conexión solo aparece si es
  /// favorito o tiene conversación, y una sola vez por nombre: al reinstalar
  /// la app vuelve con identidad nueva y la anterior ya no sirve.
  List<Peer> get visiblePeers {
    String key(Peer p) => p.name.replaceAll(RegExp(r'\s'), '').toLowerCase();
    final last = <String, DateTime>{for (final m in messages) m.peerId: m.time};
    final online = {
      for (final p in peers.values)
        if (p.online && !p.blocked) key(p),
    };
    // De los desconectados queda el de la conversación más reciente.
    final offline = <String, Peer>{};
    for (final p in peers.values) {
      if (p.online || p.blocked || online.contains(key(p))) continue;
      if (!p.favorite && !last.containsKey(p.id)) continue;
      final other = offline[key(p)];
      final newer =
          other == null ||
          (last[p.id] ?? DateTime(0)).isAfter(last[other.id] ?? DateTime(0));
      if (newer) offline[key(p)] = p;
    }
    return [
      for (final p in peers.values)
        if (!p.blocked && (p.online || offline[key(p)] == p)) p,
    ];
  }

  /// Borra el equipo y su conversación. Los archivos recibidos se quedan.
  void remove(String peerId) {
    peers.remove(peerId);
    _pending.remove(peerId);
    messages.removeWhere((m) => m.peerId == peerId);
    _changed();
  }

  void clearHistory() {
    messages.removeWhere(
      (m) => m.state != FileState.transferring && m.state != FileState.offered,
    );
    _changed();
  }

  void updateSettings({bool? autoReceive, bool? keepHistory, String? folder}) {
    this.autoReceive = autoReceive ?? this.autoReceive;
    this.keepHistory = keepHistory ?? this.keepHistory;
    if (folder != null) downloadDir = Directory(folder);
    _changed();
  }

  void _notify(Notice n) {
    if (!_notices.isClosed) _notices.add(n);
  }

  Future<void> _applyClaude() async {
    if (!claudeEnabled) return claude.stop();
    try {
      await claude.start(_claudeWanted);
    } on SocketException {
      // Puerto ocupado: queda apagado y Ajustes lo muestra.
    }
  }

  Future<void> setClaude({bool? enabled, bool? files}) async {
    claudeEnabled = enabled ?? claudeEnabled;
    claudeFiles = files ?? claudeFiles;
    claudeTurns = 0;
    await _applyClaude();
    _changed();
  }

  void ignore(String peerId) {
    _pending.remove(peerId);
    _changed(persist: false);
  }

  bool _add(Message m) {
    if (messages.any((x) => x.id == m.id && x.peerId == m.peerId)) return false;
    messages.add(m);
    _changed();
    return true;
  }

  Message? _find(String peerId, String msgId, {required bool mine}) {
    for (final m in messages) {
      if (m.id == msgId && m.peerId == peerId && m.mine == mine) return m;
    }
    return null;
  }

  /// Nombre de archivo sin rutas ni caracteres que rompan algún sistema.
  static String safeName(String raw) {
    var n = raw.split(RegExp(r'[/\\]')).last;
    n = n.replaceAll(RegExp(r'[<>:"|?*\x00-\x1f]'), '_').trim();
    n = n.replaceAll(RegExp(r'^\.+|[. ]+$'), '');
    if (n.length > 150) n = n.substring(n.length - 150);
    return n.isEmpty ? 'archivo' : n;
  }

  File _freeFile(Directory dir, String fileName) {
    final dot = fileName.lastIndexOf('.');
    final base = dot > 0 ? fileName.substring(0, dot) : fileName;
    final ext = dot > 0 ? fileName.substring(dot) : '';
    var f = File('${dir.path}/$fileName');
    for (var i = 1; f.existsSync(); i++) {
      f = File('${dir.path}/$base ($i)$ext');
    }
    return f;
  }

  Future<int> _onChunk(
    String from,
    Map<String, dynamic> header,
    Uint8List data,
  ) async {
    final m = _find(from, header['id'], mine: false);
    final inc = _incoming['$from/${header['id']}'];
    if (m == null || inc == null) return 409;
    if (header['offset'] != m.transferred ||
        m.transferred + data.length > m.size!) {
      return 409;
    }
    inc.sink.add(data);
    await inc.sink.flush();
    m.transferred += data.length;
    if (m.transferred == m.size) {
      _incoming.remove('$from/${header['id']}');
      await inc.sink.close();
      final dest = _freeFile(inc.part.parent, m.text);
      await inc.part.rename(dest.path);
      m
        ..path = dest.path
        ..state = FileState.done;
      _changed();
    } else {
      _changed(persist: false);
    }
    return 200;
  }

  // ----------------------------------------------------------- enviar

  Future<int> _post(
    Peer peer,
    Map<String, dynamic> header, [
    List<int> payload = const [],
  ]) async {
    try {
      final body = await identity.seal(peer.id, {
        ...header,
        'name': name,
        'port': port,
        'color': color,
        'icon': icon,
      }, payload);
      final req = await _client.post(peer.host!, peer.port, '/m');
      req.headers.set('x-from', id);
      req.contentLength = body.length;
      req.add(body);
      final res = await req.close().timeout(const Duration(seconds: 30));
      await res.drain<void>();
      return res.statusCode;
    } catch (_) {
      return 0;
    }
  }

  String _newId() {
    final r = Random.secure();
    return base64Url.encode(List.generate(12, (_) => r.nextInt(256)));
  }

  /// Devuelve el código HTTP: 200 entregado, 403 falta que te acepten.
  static const buzzPause = Duration(seconds: 10);
  final Map<String, DateTime> _buzzed = {};

  bool _mayBuzz(String key) {
    final last = _buzzed[key];
    final now = DateTime.now();
    if (last != null && now.difference(last) < buzzPause) return false;
    _buzzed[key] = now;
    return true;
  }

  /// No queda en espera: un zumbido atrasado no sirve.
  Future<int> sendBuzz(String peerId) async {
    final peer = peers[peerId]!..trusted = true;
    if (!_mayBuzz('a $peerId')) return 429;
    final id = _newId();
    final code = await _post(peer, {'type': 'buzz', 'id': id});
    if (code == 200) {
      _add(
        Message(
          id: id,
          peerId: peerId,
          mine: true,
          text: 'Zumbido',
          time: DateTime.now(),
          buzz: true,
        ),
      );
    } else {
      _buzzed.remove('a $peerId');
    }
    return code;
  }

  Future<int> sendText(
    String peerId,
    String text, {
    bool viaClaude = false,
  }) async {
    if (!viaClaude) claudeTurns = 0;
    final peer = peers[peerId]!..trusted = true;
    final m = Message(
      id: _newId(),
      peerId: peerId,
      mine: true,
      text: text,
      time: DateTime.now(),
      viaClaude: viaClaude,
    );
    await flush(peerId);
    _add(m);
    return _deliver(peer, m);
  }

  Future<int> sendFile(
    String peerId,
    String path, {
    bool viaClaude = false,
  }) async {
    if (!viaClaude) claudeTurns = 0;
    final peer = peers[peerId]!..trusted = true;
    final m = Message(
      id: _newId(),
      peerId: peerId,
      mine: true,
      text: safeName(path),
      size: await File(path).length(),
      path: path,
      state: FileState.offered,
      time: DateTime.now(),
      viaClaude: viaClaude,
    );
    await flush(peerId);
    _add(m);
    return _deliver(peer, m);
  }

  Future<void> answerFile(Message m, bool accept) async {
    if (m.mine || m.state != FileState.offered) return;
    final peer = peers[m.peerId]!;
    final key = '${m.peerId}/${m.id}';
    if (accept) {
      m.state = FileState.transferring;
      // El identificador viene del otro equipo: no se usa como nombre.
      final part = File('${downloadDir.path}/.${_newId()}.part');
      _incoming[key] = _Incoming(part, part.openWrite());
    } else {
      m.state = FileState.rejected;
    }
    _changed();
    final code = await _post(peer, {
      'type': 'answer',
      'id': m.id,
      'accept': accept,
    });
    if (accept && code != 200) {
      await _incoming.remove(key)?.abort();
      m.state = FileState.failed;
      _changed();
    } else if (accept && m.size == 0) {
      await _onChunk(m.peerId, {'id': m.id, 'offset': 0}, Uint8List(0));
    }
  }

  Future<void> _upload(Peer peer, Message m) async {
    m.state = FileState.transferring;
    _changed();
    RandomAccessFile? file;
    try {
      file = await File(m.path!).open();
      while (m.transferred < m.size!) {
        final data = await file.read(min(_chunk, m.size! - m.transferred));
        if (data.isEmpty) break;
        final code = await _post(peer, {
          'type': 'chunk',
          'id': m.id,
          'offset': m.transferred,
        }, data);
        if (code != 200) break;
        m.transferred += data.length;
        _changed(persist: false);
      }
    } catch (_) {
      // Se marca como fallido abajo.
    } finally {
      await file?.close();
    }
    m.state = m.transferred == m.size ? FileState.done : FileState.failed;
    _changed();
  }
}

class Notice {
  Notice(this.peerId, this.title, this.body, {this.buzz = false});
  final bool buzz;
  final String peerId;
  final String title;
  final String body;
}

class _Incoming {
  _Incoming(this.part, this.sink);
  final File part;
  final IOSink sink;

  Future<void> abort() async {
    try {
      await sink.close();
      await part.delete();
    } catch (_) {}
  }
}
