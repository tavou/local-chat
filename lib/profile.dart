import 'package:flutter/material.dart';

import 'core/node.dart';
import 'theme.dart';

/// Nombre, color y dibujo con los que te ven los demás.
Future<void> editProfile(BuildContext context, Node node) async {
  final name = TextEditingController(text: node.name);
  var color = node.color;
  var icon = node.icon;
  final saved = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, update) {
        Widget option(bool selected, Widget child, VoidCallback onTap) =>
            InkWell(
              customBorder: const CircleBorder(),
              onTap: () => update(onTap),
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    width: 2,
                    color: selected ? ink : Colors.transparent,
                  ),
                ),
                child: child,
              ),
            );
        // Siempre 8 por fila, aunque la pantalla sea angosta.
        Widget grid(List<Widget> items) => Column(
          children: [
            for (var start = 0; start < items.length; start += 8)
              Row(
                children: [
                  for (var i = start; i < start + 8; i++)
                    Expanded(
                      child: i < items.length
                          ? FittedBox(fit: BoxFit.scaleDown, child: items[i])
                          : const SizedBox(),
                    ),
                ],
              ),
          ],
        );
        Peer preview(int c, int i) =>
            Peer(id: '', name: name.text, color: c, icon: i);
        return AlertDialog(
          title: const Text('Mi perfil'),
          content: SizedBox(
            width: 340,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Avatar(preview(color, icon), size: 72),
                  const SizedBox(height: 12),
                  TextField(
                    controller: name,
                    maxLength: 40,
                    decoration: const InputDecoration(labelText: 'Tu nombre'),
                    onChanged: (_) => update(() {}),
                  ),
                  grid([
                    for (var i = 0; i < avatarColors.length; i++)
                      option(
                        i == color,
                        Avatar(preview(i, icon), size: 30),
                        () => color = i,
                      ),
                  ]),
                  const Divider(),
                  grid([
                    for (var i = 0; i < avatarIcons.length; i++)
                      option(
                        i == icon,
                        Avatar(preview(color, i), size: 30),
                        () => icon = i,
                      ),
                  ]),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Guardar'),
            ),
          ],
        );
      },
    ),
  );
  if (saved != true) return;
  if (name.text.trim().isNotEmpty) node.name = name.text.trim();
  node
    ..color = color
    ..icon = icon;
  lightMode.value = color == monochromeColor;
  await node.save();
  node.announce();
}
