import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import 'core/node.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isAndroid) {
    // Sin esto muchos Android descartan los anuncios de otros equipos.
    await const MethodChannel('red_chat/net').invokeMethod('multicastLock');
  }
  final support = await getApplicationSupportDirectory();
  final downloads = await downloadRoot();
  final node = await Node.start(
    dataDir: support,
    downloadDir: Directory('$downloads/LocalChat'),
    defaultName: Platform.isAndroid || Platform.isIOS
        ? 'Mi celular'
        : Platform.localHostname,
  );
  runApp(RedChatApp(node));
}

/// Carpeta donde quedan los archivos recibidos, según el sistema.
Future<String> downloadRoot() async {
  try {
    if (Platform.isAndroid) {
      final external = await getExternalStorageDirectory();
      if (external != null) return external.path;
    } else if (!Platform.isIOS) {
      final downloads = await getDownloadsDirectory();
      if (downloads != null) return downloads.path;
    }
    return (await getApplicationDocumentsDirectory()).path;
  } on MissingPlatformDirectoryException {
    // Algunos Linux no tienen configuradas las carpetas de usuario.
    return '${Platform.environment['HOME']}/Downloads';
  }
}

const accent = Color(0xFFFF1F8F);
const _surface = Color(0xFF121214);
const _raised = Color(0xFF1C1C20);
const _muted = Color(0xFF9A9AA5);

ThemeData buildTheme() {
  final colors =
      ColorScheme.fromSeed(
        seedColor: accent,
        brightness: Brightness.dark,
      ).copyWith(
        primary: accent,
        onPrimary: Colors.white,
        surface: Colors.black,
        surfaceContainerHighest: _raised,
        onSurfaceVariant: _muted,
      );
  return ThemeData(
    colorScheme: colors,
    fontFamily: 'Poppins',
    scaffoldBackgroundColor: Colors.black,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.black,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        fontFamily: 'Poppins',
        fontSize: 18,
        fontWeight: FontWeight.w600,
        color: Colors.white,
      ),
    ),
    dividerTheme: const DividerThemeData(color: _raised, space: 1),
    dialogTheme: const DialogThemeData(backgroundColor: _surface),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: _raised,
      contentTextStyle: TextStyle(fontFamily: 'Poppins', color: Colors.white),
      behavior: SnackBarBehavior.floating,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: _raised,
      hintStyle: const TextStyle(color: _muted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(26),
        borderSide: BorderSide.none,
      ),
    ),
  );
}

class RedChatApp extends StatelessWidget {
  const RedChatApp(this.node, {super.key});
  final Node node;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Local Chat',
    debugShowCheckedModeBanner: false,
    theme: buildTheme(),
    home: Home(node),
  );
}

/// Inicial del equipo, con un punto verde cuando está conectado.
class Avatar extends StatelessWidget {
  const Avatar(this.peer, {super.key, this.size = 46});
  final Peer peer;
  final double size;

  @override
  Widget build(BuildContext context) {
    final name = peer.name.trim();
    return Stack(
      children: [
        Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              colors: [accent, Color(0xFF7A2CF0)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Text(
            name.isEmpty ? '?' : name.characters.first.toUpperCase(),
            style: TextStyle(
              color: Colors.white,
              fontSize: size * .4,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (peer.online)
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: size * .28,
              height: size * .28,
              decoration: BoxDecoration(
                color: const Color(0xFF34D399),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.black, width: 2),
              ),
            ),
          ),
      ],
    );
  }
}

/// Pantalla vacía con icono y explicación.
class Empty extends StatelessWidget {
  const Empty(this.icon, this.title, this.detail, {super.key});
  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: accent.withValues(alpha: .12),
            ),
            child: Icon(icon, size: 40, color: accent),
          ),
          const SizedBox(height: 18),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Text(
            detail,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, color: _muted),
          ),
        ],
      ),
    ),
  );
}

/// Redibuja cuando cambia algo en el nodo.
class Live extends StatelessWidget {
  const Live(this.node, this.builder, {super.key});
  final Node node;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) => StreamBuilder<void>(
    stream: node.changes,
    builder: (context, _) => builder(context),
  );
}

class Home extends StatefulWidget {
  const Home(this.node, {super.key});
  final Node node;

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  String? selected;
  Node get node => widget.node;

  Future<String?> ask(String title, String initial, String hint) {
    var value = initial;
    return showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: TextFormField(
          initialValue: initial,
          autofocus: true,
          decoration: InputDecoration(hintText: hint),
          onChanged: (v) => value = v,
          onFieldSubmitted: (v) => Navigator.pop(c, v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, value.trim()),
            child: const Text('Aceptar'),
          ),
        ],
      ),
    );
  }

  Future<void> rename() async {
    final v = await ask('Tu nombre en la red', node.name, 'Nombre');
    if (v == null || v.isEmpty) return;
    node.name = v;
    await node.save();
    node.announce();
    setState(() {});
  }

  Future<void> connect() async {
    final v = await ask('Conectar por IP', '', '192.168.1.20');
    if (v == null || v.isEmpty) return;
    try {
      final p = await node.addByAddress(v);
      if (mounted) setState(() => selected = p.id);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('No encontré Local Chat en $v')));
    }
  }

  void open(Peer p, bool wide) {
    if (wide) {
      setState(() => selected = p.id);
    } else {
      Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => Chat(node, p.id)),
      );
    }
  }

  /// Tu nombre y tu IP, arriba de la lista.
  Widget myCard() => Container(
    margin: const EdgeInsets.fromLTRB(12, 4, 12, 12),
    padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
    decoration: BoxDecoration(
      color: _surface,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                node.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              SelectableText(
                node.addresses.isEmpty
                    ? 'Sin red local. Conéctate a un wifi.'
                    : 'Mi IP: ${node.addresses.join(', ')}',
                style: const TextStyle(fontSize: 12, color: _muted),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Cambiar mi nombre',
          onPressed: rename,
          icon: const Icon(Icons.edit_outlined, size: 20),
        ),
      ],
    ),
  );

  Widget tile(Peer p, bool wide) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    child: ListTile(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      selected: wide && p.id == selected,
      selectedTileColor: _raised,
      selectedColor: Colors.white,
      leading: Avatar(p),
      title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w500)),
      subtitle: Text(
        p.online ? p.host ?? '' : 'Sin conexión reciente',
        style: const TextStyle(fontSize: 12, color: _muted),
      ),
      onTap: () => open(p, wide),
    ),
  );

  Widget list(bool wide) => Scaffold(
    appBar: AppBar(
      title: const Text.rich(
        TextSpan(
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          children: [
            TextSpan(text: 'Local'),
            TextSpan(
              text: ' Chat',
              style: TextStyle(color: accent),
            ),
          ],
        ),
      ),
      actions: [
        IconButton(
          tooltip: 'Conectar por IP',
          onPressed: connect,
          icon: const Icon(Icons.add_link),
        ),
        const SizedBox(width: 4),
      ],
    ),
    body: SafeArea(
      child: Live(node, (context) {
        final peers = node.peers.values.toList()
          ..sort(
            (a, b) => a.online == b.online
                ? a.name.compareTo(b.name)
                : (a.online ? -1 : 1),
          );
        return Column(
          children: [
            myCard(),
            for (final p in node.pending) _Request(node, p),
            Expanded(
              child: peers.isEmpty
                  ? const Empty(
                      Icons.wifi_tethering,
                      'Buscando equipos…',
                      'Abre Local Chat en otro equipo de la misma red.',
                    )
                  : ListView(children: [for (final p in peers) tile(p, wide)]),
            ),
          ],
        );
      }),
    ),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      if (size.maxWidth < 700) return list(false);
      return Row(
        children: [
          SizedBox(width: 300, child: list(true)),
          const VerticalDivider(width: 1),
          Expanded(
            child: selected == null
                ? const Scaffold(
                    body: Empty(
                      Icons.forum_outlined,
                      'Elige un equipo',
                      'Tus mensajes y archivos no salen de tu red.',
                    ),
                  )
                // Mensajero propio para que los avisos no salgan duplicados.
                : ScaffoldMessenger(
                    key: ValueKey(selected),
                    child: Chat(node, selected!),
                  ),
          ),
        ],
      );
    },
  );
}

class _Request extends StatelessWidget {
  const _Request(this.node, this.peer);
  final Node node;
  final Peer peer;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
    color: _surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: const BorderSide(color: accent),
    ),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${peer.name} (${peer.host}) quiere escribirte'),
          FutureBuilder(
            future: node.identity.code(peer.id),
            builder: (_, s) => Text(
              'Código: ${s.data ?? ''}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => node.ignore(peer.id),
                child: const Text('Ignorar'),
              ),
              FilledButton(
                onPressed: () => node.trust(peer.id),
                child: const Text('Aceptar'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class Chat extends StatefulWidget {
  const Chat(this.node, this.peerId, {super.key});
  final Node node;
  final String peerId;

  @override
  State<Chat> createState() => _ChatState();
}

class _ChatState extends State<Chat> {
  final input = TextEditingController();
  Node get node => widget.node;
  Peer get peer => node.peers[widget.peerId]!;

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void report(int code) {
    if (code == 200 || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          code == 403
              ? '${peer.name} debe aceptarte. Vuelve a enviar cuando lo haga.'
              : 'No se pudo entregar a ${peer.name}.',
        ),
      ),
    );
  }

  Future<void> send() async {
    final text = input.text.trim();
    if (text.isEmpty) return;
    input.clear();
    report(await node.sendText(widget.peerId, text));
  }

  Future<void> attach() async {
    final files = await FilePicker.pickFiles();
    // De uno en uno para no saturar la red.
    for (final f in files) {
      if (f.path != null) report(await node.sendFile(widget.peerId, f.path!));
    }
  }

  Widget bubble(Message m) {
    const big = Radius.circular(20), small = Radius.circular(6);
    return Align(
      alignment: m.mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 420),
        margin: EdgeInsets.fromLTRB(m.mine ? 56 : 14, 3, m.mine ? 14 : 56, 3),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
        decoration: BoxDecoration(
          color: m.mine ? const Color(0xFFC2136E) : _raised,
          borderRadius: BorderRadius.only(
            topLeft: big,
            topRight: big,
            bottomLeft: m.mine ? big : small,
            bottomRight: m.mine ? small : big,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (m.isFile) ...file(m) else SelectableText(m.text),
            const SizedBox(height: 2),
            Text(
              '${TimeOfDay.fromDateTime(m.time).format(context)}'
              '${m.failed ? ' · no entregado' : ''}',
              style: const TextStyle(fontSize: 11, color: Colors.white70),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> file(Message m) {
    final mb = (m.size! / (1024 * 1024)).toStringAsFixed(1);
    final status = switch (m.state!) {
      FileState.offered =>
        m.mine ? 'Esperando que lo acepten' : 'Quiere enviarte',
      FileState.transferring => m.mine ? 'Enviando' : 'Recibiendo',
      FileState.done => m.mine ? 'Enviado' : 'Guardado',
      FileState.rejected => 'Rechazado',
      FileState.failed => 'Falló la transferencia',
    };
    return [
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.insert_drive_file_outlined),
          const SizedBox(width: 8),
          Flexible(child: Text(m.text)),
        ],
      ),
      Text('$status · $mb MB'),
      if (m.state == FileState.transferring)
        LinearProgressIndicator(
          color: Colors.white,
          backgroundColor: Colors.white24,
          value: m.size == 0 ? 0 : m.transferred / m.size!,
        ),
      if (!m.mine && m.state == FileState.offered)
        Wrap(
          spacing: 8,
          children: [
            FilledButton(
              onPressed: () => node.answerFile(m, true),
              child: const Text('Recibir'),
            ),
            TextButton(
              onPressed: () => node.answerFile(m, false),
              child: const Text('Rechazar'),
            ),
          ],
        ),
      if (!m.mine && m.state == FileState.done)
        TextButton(
          onPressed: () => OpenFilex.open(m.path!),
          style: TextButton.styleFrom(foregroundColor: Colors.white),
          child: const Text('Abrir'),
        ),
    ];
  }

  Widget header() => Row(
    children: [
      Avatar(peer, size: 40),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(peer.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            FutureBuilder(
              future: node.identity.code(peer.id),
              builder: (_, s) => Text(
                '${peer.online ? 'En línea' : 'Desconectado'}'
                ' · Código ${s.data ?? ''}',
                style: const TextStyle(
                  fontSize: 12,
                  color: _muted,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ),
          ],
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(titleSpacing: 8, title: Live(node, (_) => header())),
    body: SafeArea(
      child: Column(
        children: [
          const Divider(),
          Expanded(
            child: Live(node, (context) {
              final mine = node.messages
                  .where((m) => m.peerId == widget.peerId)
                  .toList();
              if (mine.isEmpty) {
                return Empty(
                  Icons.waving_hand_outlined,
                  'Di hola',
                  'Escribe a ${peer.name} o envíale un archivo.',
                );
              }
              return ListView.builder(
                padding: const EdgeInsets.symmetric(vertical: 10),
                reverse: true,
                itemCount: mine.length,
                itemBuilder: (_, i) => bubble(mine[mine.length - 1 - i]),
              );
            }),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: 'Enviar archivo',
                  onPressed: attach,
                  icon: const Icon(Icons.attach_file),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: TextField(
                    controller: input,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => send(),
                    decoration: const InputDecoration(
                      hintText: 'Escribe un mensaje',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  tooltip: 'Enviar',
                  onPressed: send,
                  icon: const Icon(Icons.send_rounded),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
