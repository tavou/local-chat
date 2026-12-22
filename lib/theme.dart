import 'package:flutter/material.dart';

import 'core/node.dart';

const accent = Color(0xFFFF7A00); // naranja
const mustard = Color(0xFFE1A91A); // amarillo mostaza
const mine = Color(0xFFB45309); // burbuja propia
const surface = Color(0xFF121214);
const raised = Color(0xFF1C1C20);
const muted = Color(0xFF9A9AA5);

ThemeData buildTheme() {
  final colors =
      ColorScheme.fromSeed(
        seedColor: accent,
        brightness: Brightness.dark,
      ).copyWith(
        primary: accent,
        onPrimary: Colors.black,
        secondary: mustard,
        surface: Colors.black,
        surfaceContainerHighest: raised,
        onSurfaceVariant: muted,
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
    dividerTheme: const DividerThemeData(color: raised, space: 1),
    dialogTheme: const DialogThemeData(backgroundColor: surface),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: raised,
      contentTextStyle: TextStyle(fontFamily: 'Poppins', color: Colors.white),
      behavior: SnackBarBehavior.floating,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: raised,
      hintStyle: const TextStyle(color: muted),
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
              colors: [accent, mustard],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Text(
            name.isEmpty ? '?' : name.characters.first.toUpperCase(),
            style: TextStyle(
              color: Colors.black,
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
            style: const TextStyle(fontSize: 13, color: muted),
          ),
        ],
      ),
    ),
  );
}
