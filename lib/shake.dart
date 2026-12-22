import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/node.dart';
import 'sound.dart';
import 'theme.dart';

/// Sacude la pantalla cuando llega un zumbido.
class Shake extends StatefulWidget {
  const Shake(this.node, this.child, {super.key});
  final Node node;
  final Widget child;

  @override
  State<Shake> createState() => _ShakeState();
}

class _ShakeState extends State<Shake> with SingleTickerProviderStateMixin {
  late final controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  late final StreamSubscription<Notice> subscription;

  @override
  void initState() {
    super.initState();
    subscription = widget.node.notices.where((n) => n.buzz).listen((_) {
      controller.forward(from: 0);
      playBuzz(widget.node.buzzSound);
    });
  }

  @override
  void dispose() {
    subscription.cancel();
    controller.dispose();
    super.dispose();
  }

  @override
  // Iconos oscuros en la barra del teléfono, que ahora es clara.
  Widget build(BuildContext context) => AnnotatedRegion(
    value: lightMode.value
        ? SystemUiOverlayStyle.dark
        : SystemUiOverlayStyle.light,
    child: ColoredBox(
      color: paper,
      child: AnimatedBuilder(
        animation: controller,
        child: widget.child,
        builder: (_, child) {
          // La sacudida se va apagando.
          final force = 18 * (1 - controller.value);
          final t = controller.value * pi * 2;
          return Transform.translate(
            offset: Offset(sin(t * 11) * force, cos(t * 13) * force * .6),
            child: child,
          );
        },
      ),
    ),
  );
}
