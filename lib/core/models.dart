enum FileState { offered, transferring, done, rejected, failed }

class Peer {
  Peer({
    required this.id,
    required this.name,
    this.host,
    this.port = 0,
    this.trusted = false,
    this.favorite = false,
    this.blocked = false,
    this.color = 0,
    this.icon = 0,
  });

  final String id;
  String name;

  /// Color y dibujo que eligió esa persona; 0 es el de siempre.
  int color;
  int icon;
  String? host;
  int port;
  bool trusted;

  /// Sus archivos se pueden recibir sin preguntar.
  bool favorite;
  bool blocked;
  DateTime? lastSeen;

  bool get online =>
      lastSeen != null && DateTime.now().difference(lastSeen!).inSeconds < 10;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'host': host,
    'port': port,
    'trusted': trusted,
    'favorite': favorite,
    'blocked': blocked,
    'color': color,
    'icon': icon,
  };

  factory Peer.fromJson(Map<String, dynamic> j) => Peer(
    id: j['id'],
    name: j['name'],
    host: j['host'],
    port: j['port'],
    trusted: j['trusted'],
    favorite: j['favorite'] ?? false,
    blocked: j['blocked'] ?? false,
    color: j['color'] ?? 0,
    icon: j['icon'] ?? 0,
  );
}

class Message {
  Message({
    required this.id,
    required this.peerId,
    required this.mine,
    required this.text,
    required this.time,
    this.size,
    this.path,
    this.state,
    this.failed = false,
    this.viaClaude = false,
    this.buzz = false,
  });

  final String id;
  final String peerId;
  final bool mine;

  /// Texto del mensaje, o nombre del archivo si [size] no es nulo.
  final String text;
  final DateTime time;
  final int? size;
  String? path;
  FileState? state;
  bool failed;

  /// Lo escribió Claude y no la persona.
  final bool viaClaude;

  /// Es un zumbido, no un texto.
  final bool buzz;
  int transferred = 0;

  bool get isFile => size != null;

  Map<String, dynamic> toJson() => {
    'id': id,
    'peer': peerId,
    'mine': mine,
    'text': text,
    'time': time.millisecondsSinceEpoch,
    'size': size,
    'path': path,
    'state': state?.name,
    'failed': failed,
    'claude': viaClaude,
    'buzz': buzz,
  };

  factory Message.fromJson(Map<String, dynamic> j) {
    var state = j['state'] == null ? null : FileState.values.byName(j['state']);
    // Una transferencia que quedó a medias al cerrar la app no se reanuda.
    if (state == FileState.offered || state == FileState.transferring) {
      state = FileState.failed;
    }
    return Message(
      id: j['id'],
      peerId: j['peer'],
      mine: j['mine'],
      text: j['text'],
      time: DateTime.fromMillisecondsSinceEpoch(j['time']),
      size: j['size'],
      path: j['path'],
      state: state,
      failed: j['failed'] ?? false,
      viaClaude: j['claude'] ?? false,
      buzz: j['buzz'] ?? false,
    );
  }
}
