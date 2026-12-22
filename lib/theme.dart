import 'package:flutter/material.dart';

import 'core/node.dart';

/// Con el color de perfil blanco y negro, toda la app pasa a ese estilo;
/// con cualquier otro es negra con naranja y mostaza.
final lightMode = ValueNotifier(false);
const monochromeColor = 7; // posición en [avatarColors]

Color _pick(int light, int dark) => Color(lightMode.value ? light : dark);
Color get ink => _pick(0xFF111111, 0xFFFFFFFF);
Color get paper => _pick(0xFFFFFFFF, 0xFF000000);
Color get accent => _pick(0xFF111111, 0xFFFF7A00);
Color get mustard => _pick(0xFF111111, 0xFFE1A91A);
Color get mine => _pick(0xFF111111, 0xFFB45309); // burbuja propia
Color get surface => _pick(0xFFF4F4F5, 0xFF121214);
Color get raised => _pick(0xFFE9E9EC, 0xFF1C1C20);
Color get muted => _pick(0xFF5F5F68, 0xFF9A9AA5);

ThemeData buildTheme() {
  final colors =
      ColorScheme.fromSeed(
        seedColor: accent,
        brightness: lightMode.value ? Brightness.light : Brightness.dark,
        dynamicSchemeVariant: lightMode.value
            ? DynamicSchemeVariant.monochrome
            : DynamicSchemeVariant.tonalSpot,
      ).copyWith(
        primary: accent,
        onPrimary: paper,
        secondary: mustard,
        surface: paper,
        onSurface: ink,
        surfaceContainerHighest: raised,
        onSurfaceVariant: muted,
      );
  return ThemeData(
    colorScheme: colors,
    fontFamily: 'Poppins',
    scaffoldBackgroundColor: paper,
    appBarTheme: AppBarTheme(
      backgroundColor: paper,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        fontFamily: 'Poppins',
        fontSize: 18,
        fontWeight: FontWeight.w600,
        color: ink,
      ),
    ),
    dividerTheme: DividerThemeData(color: raised, space: 1),
    dialogTheme: DialogThemeData(
      backgroundColor: lightMode.value ? paper : surface,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: lightMode.value ? ink : raised,
      contentTextStyle: const TextStyle(
        fontFamily: 'Poppins',
        color: Colors.white,
      ),
      behavior: SnackBarBehavior.floating,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: lightMode.value ? surface : raised,
      hintStyle: TextStyle(color: muted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(26),
        borderSide: BorderSide.none,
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

/// Inicial del equipo, con un punto verde cuando está conectado.
/// Opciones de perfil. El orden no debe cambiar: viaja como número.
const avatarColors = [
  [Color(0xFFFF7A00), Color(0xFFE1A91A)], // naranja y mostaza
  [Color(0xFF6D28D9), Color(0xFFC4A1F5)], // morado y lila
  [Color(0xFF1D4ED8), Color(0xFF5CD0FA)], // azul y celeste
  [Color(0xFF166534), Color(0xFF5EE08A)], // verde y verde claro
  [Color(0xFF17171A), Color(0xFF8A8A94)], // negro y gris
  [Color(0xFF7E22CE), Color(0xFFF0439C)], // morado y fucsia
  [Color(0xFFC81E1E), Color(0xFFFF8A1F)], // rojo y naranja
  [Color(0xFFFFFFFF), Color(0xFF111111)], // blanco y negro
];

/// Sobre los colores oscuros el dibujo va en blanco.
Color avatarInk(List<Color> colors) =>
    colors.first.computeLuminance() < .2 ? Colors.white : Colors.black;

/// El primero es la inicial del nombre.
const avatarIcons = <IconData?>[
  null,
  Icons.face,
  Icons.pets,
  Icons.rocket_launch,
  Icons.star,
  Icons.bolt,
  Icons.favorite,
  Icons.sports_soccer,
  Icons.music_note,
  Icons.coffee,
  Icons.computer,
  Icons.psychology,
  Icons.sports_esports,
  Icons.camera_alt,
  Icons.palette,
  Icons.local_fire_department,
];

class Avatar extends StatelessWidget {
  const Avatar(this.peer, {super.key, this.size = 46});
  final Peer peer;
  final double size;

  @override
  Widget build(BuildContext context) {
    final name = peer.name.trim();
    final colors = avatarColors[peer.color % avatarColors.length];
    return Stack(
      children: [
        Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: raised),
            gradient: LinearGradient(
              colors: colors,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: avatarIcons.elementAtOrNull(peer.icon) != null
              ? Icon(
                  avatarIcons[peer.icon],
                  color: avatarInk(colors),
                  size: size * .55,
                )
              : Text(
                  name.isEmpty ? '?' : name.characters.first.toUpperCase(),
                  style: TextStyle(
                    color: avatarInk(colors),
                    fontSize: size * .4,
                    fontWeight: FontWeight.w700,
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
                border: Border.all(color: paper, width: 2),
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
            style: TextStyle(fontSize: 13, color: muted),
          ),
        ],
      ),
    ),
  );
}
