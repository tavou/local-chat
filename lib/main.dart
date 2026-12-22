import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import 'core/node.dart';
import 'notify.dart';
import 'profile.dart';
import 'shake.dart';
import 'settings.dart';
import 'theme.dart';

export 'theme.dart';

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
  lightMode.value = node.color == monochromeColor;
  await startNotifications(node);
  runApp(LocalChatApp(node));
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

class LocalChatApp extends StatelessWidget {
  const LocalChatApp(this.node, {super.key});
  final Node node;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: lightMode,
    builder: (context, _, _) => MaterialApp(
      title: 'Local Chat',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: Home(node),
      builder: (_, child) => Shake(node, child!),
    ),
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
  StreamSubscription<void>? changes;

  @override
  void initState() {
    super.initState();
    openChat.addListener(openFromNotice);
    changes = node.changes.listen((_) {
      if (selected != null && !node.peers.containsKey(selected)) {
        setState(() => selected = null);
      }
    });
  }

  @override
  void dispose() {
    openChat.removeListener(openFromNotice);
    changes?.cancel();
    super.dispose();
  }

  void openFromNotice() {
    final id = openChat.value;
    openChat.value = null;
    final p = node.peers[id];
    if (p == null || !mounted) return;
    Navigator.popUntil(context, (route) => route.isFirst);
    open(p, MediaQuery.sizeOf(context).width >= 700);
    // Las solicitudes pendientes se aceptan desde la lista.
    if (!p.trusted && MediaQuery.sizeOf(context).width < 700) {
      Navigator.popUntil(context, (route) => route.isFirst);
    }
  }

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
    await editProfile(context, node);
    if (mounted) setState(() {});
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
      color: surface,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Row(
      children: [
        GestureDetector(
          onTap: rename,
          child: Avatar(
            Peer(id: '', name: node.name, color: node.color, icon: node.icon),
            size: 40,
          ),
        ),
        const SizedBox(width: 12),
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
                style: TextStyle(fontSize: 12, color: muted),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Editar mi perfil',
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
      selectedTileColor: raised,
      selectedColor: ink,
      leading: Avatar(p),
      trailing: p.favorite
          ? Icon(Icons.star_rounded, color: mustard, size: 20)
          : null,
      title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w500)),
      subtitle: Text(
        p.online ? p.host ?? '' : 'Sin conexión reciente',
        style: TextStyle(fontSize: 12, color: muted),
      ),
      onTap: () => open(p, wide),
    ),
  );

  Widget list(bool wide) => Scaffold(
    appBar: AppBar(
      title: Text.rich(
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
        IconButton(
          tooltip: 'Ajustes',
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => Settings(node)),
          ),
          icon: const Icon(Icons.settings_outlined),
        ),
        const SizedBox(width: 4),
      ],
    ),
    body: SafeArea(
      child: Live(node, (context) {
        final peers = node.visiblePeers
          ..sort((a, b) {
            if (a.favorite != b.favorite) return a.favorite ? -1 : 1;
            if (a.online != b.online) return a.online ? -1 : 1;
            return a.name.compareTo(b.name);
          });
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
            child: selected == null || !node.peers.containsKey(selected)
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
    color: surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: BorderSide(color: accent),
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
  Peer get peer =>
      node.peers[widget.peerId] ?? Peer(id: widget.peerId, name: '');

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
              ? '${peer.name} debe aceptarte. Se enviará solo cuando lo haga.'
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

  void warn(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> buzz() async {
    final code = await node.sendBuzz(widget.peerId);
    if (code == 429) {
      warn('Espera unos segundos antes de otro zumbido.');
    } else if (code == 403) {
      warn('${peer.name} debe aceptarte primero.');
    } else if (code != 200) {
      warn('No se pudo enviar el zumbido a ${peer.name}.');
    }
  }

  Future<void> attach() async {
    try {
      final files = await FilePicker.pickFiles();
      // De uno en uno para no saturar la red.
      for (final f in files) {
        final path = f.path;
        if (path == null) {
          warn('No se pudo leer ${f.name}. Cópialo al equipo e inténtalo.');
          continue;
        }
        report(await node.sendFile(widget.peerId, path));
      }
    } catch (e) {
      warn('No se pudo enviar el archivo: $e');
    }
  }

  Widget bubble(Message m) {
    const big = Radius.circular(20), small = Radius.circular(6);
    final color = m.mine ? Colors.white : ink;
    return Align(
      alignment: m.mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 420),
        margin: EdgeInsets.fromLTRB(m.mine ? 56 : 14, 3, m.mine ? 14 : 56, 3),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
        decoration: BoxDecoration(
          color: m.mine ? mine : raised,
          borderRadius: BorderRadius.only(
            topLeft: big,
            topRight: big,
            bottomLeft: m.mine ? big : small,
            bottomRight: m.mine ? small : big,
          ),
        ),
        child: DefaultTextStyle.merge(
          style: TextStyle(color: color),
          child: IconTheme.merge(
            data: IconThemeData(color: color),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (m.buzz)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.vibration),
                      const SizedBox(width: 8),
                      Text(
                        m.mine ? 'Enviaste un zumbido' : '¡Zumbido!',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ],
                  )
                else if (m.isFile)
                  ...file(m)
                else
                  SelectableText(m.text, style: TextStyle(color: color)),
                const SizedBox(height: 2),
                Text(
                  '${m.viaClaude ? 'Claude · ' : ''}'
                  '${TimeOfDay.fromDateTime(m.time).format(context)}'
                  '${m.failed ? ' · pendiente' : ''}',
                  style: TextStyle(
                    fontSize: 11,
                    color: color.withValues(alpha: .7),
                  ),
                ),
              ],
            ),
          ),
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
          color: m.mine ? Colors.white : ink,
          backgroundColor: muted.withValues(alpha: .3),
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
          style: TextButton.styleFrom(foregroundColor: ink),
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
                style: TextStyle(
                  fontSize: 12,
                  color: muted,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ),
          ],
        ),
      ),
    ],
  );

  List<Widget> actions() => [
    IconButton(
      tooltip: peer.favorite ? 'Quitar de favoritos' : 'Marcar como favorito',
      onPressed: () => node.setFavorite(widget.peerId, !peer.favorite),
      icon: Icon(
        peer.favorite ? Icons.star_rounded : Icons.star_outline_rounded,
        color: peer.favorite ? mustard : null,
      ),
    ),
    PopupMenuButton<void>(
      color: raised,
      itemBuilder: (_) => [
        PopupMenuItem(
          onTap: () => node.revoke(widget.peerId),
          child: const Text('Dejar de confiar'),
        ),
        PopupMenuItem(
          onTap: () {
            if (Navigator.canPop(context)) Navigator.pop(context);
            node.remove(widget.peerId);
          },
          child: const Text('Eliminar equipo y chat'),
        ),
        PopupMenuItem(
          onTap: () {
            node.block(widget.peerId, true);
            if (Navigator.canPop(context)) Navigator.pop(context);
          },
          child: const Text('Bloquear equipo'),
        ),
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      titleSpacing: 8,
      title: Live(node, (_) => header()),
      actions: [Live(node, (_) => Row(children: actions()))],
    ),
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
                IconButton(
                  tooltip: 'Enviar zumbido',
                  onPressed: buzz,
                  icon: Icon(Icons.vibration, color: mustard),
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
