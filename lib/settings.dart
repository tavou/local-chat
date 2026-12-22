import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/node.dart';
import 'theme.dart';

class Settings extends StatelessWidget {
  const Settings(this.node, {super.key});
  final Node node;

  Widget section(String title, List<Widget> children) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Material(
      color: surface,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: Text(
              title,
              style: const TextStyle(
                color: mustard,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ...children,
        ],
      ),
    ),
  );

  Widget detail(String text) =>
      Text(text, style: const TextStyle(fontSize: 12, color: muted));

  Future<void> chooseFolder() async {
    final path = await FilePicker.getDirectoryPath();
    if (path != null) node.updateSettings(folder: path);
  }

  Future<void> confirmClear(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Borrar el historial?'),
        content: const Text('Los archivos recibidos no se borran.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Borrar'),
          ),
        ],
      ),
    );
    if (ok == true) node.clearHistory();
  }

  String get claudeCommand =>
      'claude mcp add --scope user --transport http local-chat '
      'http://127.0.0.1:$claudePort/mcp '
      '--header "Authorization: Bearer ${node.claudeToken}"';

  Widget claudeSection(BuildContext context) => section('Claude', [
    SwitchListTile(
      title: const Text('Conectar Claude Code'),
      subtitle: detail(
        node.claudeEnabled && !node.claude.running
            ? 'No se pudo abrir el puerto $claudePort.'
            : 'Claude podrá leer y escribir a tus contactos de confianza.',
      ),
      value: node.claudeEnabled,
      onChanged: (v) => node.setClaude(enabled: v),
    ),
    if (node.claudeEnabled) ...[
      SwitchListTile(
        title: const Text('Permitir que Claude envíe archivos'),
        subtitle: detail('Nunca archivos ocultos ni de configuración.'),
        value: node.claudeFiles,
        onChanged: (v) => node.setClaude(files: v),
      ),
      ListTile(
        title: const Text('Copiar comando de conexión'),
        subtitle: detail(
          'Pégalo una vez en la terminal. Contiene tu clave: no lo compartas.',
        ),
        trailing: const Icon(Icons.copy, color: mustard),
        onTap: () async {
          await Clipboard.setData(ClipboardData(text: claudeCommand));
          if (!context.mounted) return;
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('Comando copiado')));
        },
      ),
    ],
  ]);

  @override
  Widget build(BuildContext context) {
    // En celulares la carpeta la decide el sistema.
    final desktop = !Platform.isAndroid && !Platform.isIOS;
    return Scaffold(
      appBar: AppBar(title: const Text('Ajustes')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Live(node, (context) {
              final favorites = node.peers.values.where((p) => p.favorite);
              final blocked = node.peers.values.where((p) => p.blocked);
              return ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  section('Recibir', [
                    SwitchListTile(
                      title: const Text('Recibir de favoritos sin preguntar'),
                      subtitle: detail(
                        'Con la app abierta. Los demás siempre preguntan.',
                      ),
                      value: node.autoReceive,
                      onChanged: (v) => node.updateSettings(autoReceive: v),
                    ),
                    ListTile(
                      title: const Text('Guardar en'),
                      subtitle: detail(node.downloadDir.path),
                      trailing: desktop ? const Icon(Icons.folder_open) : null,
                      onTap: desktop ? chooseFolder : null,
                    ),
                  ]),
                  section('Favoritos', [
                    if (favorites.isEmpty)
                      ListTile(
                        title: detail(
                          'Abre un chat y toca la estrella para agregarlo.',
                        ),
                      ),
                    for (final p in favorites)
                      ListTile(
                        leading: Avatar(p, size: 36),
                        title: Text(p.name),
                        trailing: IconButton(
                          tooltip: 'Quitar de favoritos',
                          onPressed: () => node.setFavorite(p.id, false),
                          icon: const Icon(Icons.star_rounded, color: mustard),
                        ),
                      ),
                  ]),
                  // Claude Code solo existe en computadoras.
                  if (desktop) claudeSection(context),
                  section('Privacidad y seguridad', [
                    SwitchListTile(
                      title: const Text('Guardar historial'),
                      value: node.keepHistory,
                      onChanged: (v) => node.updateSettings(keepHistory: v),
                    ),
                    ListTile(
                      title: const Text('Borrar historial'),
                      trailing: const Icon(Icons.delete_outline),
                      onTap: () => confirmClear(context),
                    ),
                    ListTile(
                      title: const Text('Cifrado de extremo a extremo'),
                      subtitle: detail('Siempre activo.'),
                      trailing: const Icon(Icons.lock_outline, color: mustard),
                    ),
                    for (final p in blocked)
                      ListTile(
                        leading: const Icon(Icons.block),
                        title: Text(p.name),
                        trailing: TextButton(
                          onPressed: () => node.block(p.id, false),
                          child: const Text('Desbloquear'),
                        ),
                      ),
                  ]),
                ],
              );
            }),
          ),
        ),
      ),
    );
  }
}
