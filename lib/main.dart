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
    downloadDir: Directory('$downloads/RedChat'),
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

class RedChatApp extends StatelessWidget {
  const RedChatApp(this.node, {super.key});
  final Node node;

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness b) => ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal, brightness: b),
    );
    return MaterialApp(
      title: 'Red Chat',
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      home: Home(node),
    );
  }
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
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('No encontré Red Chat en $v')));
    }
  }

  Widget list(bool wide) => Scaffold(
    appBar: AppBar(
      title: Text(node.name),
      actions: [
        IconButton(
          tooltip: 'Cambiar mi nombre',
          onPressed: rename,
          icon: const Icon(Icons.edit),
        ),
        IconButton(
          tooltip: 'Conectar por IP',
          onPressed: connect,
          icon: const Icon(Icons.add_link),
        ),
      ],
    ),
    body: Live(node, (context) {
      final peers = node.peers.values.toList()
        ..sort(
          (a, b) => a.online == b.online
              ? a.name.compareTo(b.name)
              : (a.online ? -1 : 1),
        );
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: SelectableText(
              node.addresses.isEmpty
                  ? 'Sin red local. Conéctate a un wifi.'
                  : 'Mi IP: ${node.addresses.join(', ')}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          for (final p in node.pending) _Request(node, p),
          Expanded(
            child: peers.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Buscando equipos…\nAbre Red Chat en otro equipo de la misma red.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView(
                    children: [
                      for (final p in peers)
                        ListTile(
                          selected: wide && p.id == selected,
                          leading: Badge(
                            backgroundColor: p.online
                                ? Colors.green
                                : Colors.grey,
                            child: const Icon(Icons.devices),
                          ),
                          title: Text(p.name),
                          subtitle: Text(
                            p.online ? p.host ?? '' : 'Sin conexión reciente',
                          ),
                          onTap: () {
                            if (wide) {
                              setState(() => selected = p.id);
                            } else {
                              Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) => Chat(node, p.id),
                                ),
                              );
                            }
                          },
                        ),
                    ],
                  ),
          ),
        ],
      );
    }),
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
                    body: Center(child: Text('Elige un equipo para conversar')),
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
    margin: const EdgeInsets.all(8),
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
    final colors = Theme.of(context).colorScheme;
    return Align(
      alignment: m.mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 420),
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: m.mine
              ? colors.primaryContainer
              : colors.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (m.isFile) ...file(m) else SelectableText(m.text),
            const SizedBox(height: 4),
            Text(
              '${TimeOfDay.fromDateTime(m.time).format(context)}'
              '${m.failed ? ' · no entregado' : ''}',
              style: Theme.of(context).textTheme.labelSmall,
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
          const Icon(Icons.insert_drive_file),
          const SizedBox(width: 8),
          Flexible(child: Text(m.text)),
        ],
      ),
      Text('$status · $mb MB'),
      if (m.state == FileState.transferring)
        LinearProgressIndicator(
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
          child: const Text('Abrir'),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(peer.name),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 16),
          child: FutureBuilder(
            future: node.identity.code(peer.id),
            builder: (_, s) => Text('Código: ${s.data ?? ''}'),
          ),
        ),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: Live(node, (context) {
              final mine = node.messages
                  .where((m) => m.peerId == widget.peerId)
                  .toList();
              return ListView.builder(
                reverse: true,
                itemCount: mine.length,
                itemBuilder: (_, i) => bubble(mine[mine.length - 1 - i]),
              );
            }),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Enviar archivo',
                  onPressed: attach,
                  icon: const Icon(Icons.attach_file),
                ),
                Expanded(
                  child: TextField(
                    controller: input,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => send(),
                    decoration: const InputDecoration(
                      hintText: 'Escribe un mensaje',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Enviar',
                  onPressed: send,
                  icon: const Icon(Icons.send),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
