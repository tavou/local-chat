import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:window_manager/window_manager.dart';

import 'core/node.dart';

/// Chat que la persona pidió abrir al tocar un aviso.
final openChat = ValueNotifier<String?>(null);

bool get _desktop => Platform.isLinux || Platform.isWindows || Platform.isMacOS;

Future<void> _bringToFront(String? peerId) async {
  if (_desktop) {
    if (await windowManager.isMinimized()) await windowManager.restore();
    await windowManager.show();
    await windowManager.focus();
  }
  openChat.value = peerId;
}

/// Avisa de lo que llega cuando la app no está a la vista.
Future<void> startNotifications(Node node) async {
  final plugin = FlutterLocalNotificationsPlugin();
  if (_desktop) await windowManager.ensureInitialized();
  try {
    await plugin.initialize(
      onDidReceiveNotificationResponse: (r) => _bringToFront(r.payload),
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_chat'),
        iOS: DarwinInitializationSettings(),
        macOS: DarwinInitializationSettings(),
        linux: LinuxInitializationSettings(defaultActionName: 'Abrir'),
        windows: WindowsInitializationSettings(
          appName: 'Local Chat',
          appUserModelId: 'RedLocal.LocalChat.App.1',
          guid: '7b0f3c52-9a1e-4d6b-8c47-2f5a1e9d3b64',
        ),
      ),
    );
    if (Platform.isAndroid) {
      await plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
    }
  } catch (e) {
    // Sin servicio de avisos la app sigue funcionando.
    debugPrint('Sin notificaciones: $e');
    return;
  }

  node.notices.listen((n) async {
    final state = WidgetsBinding.instance.lifecycleState;
    if (state == null || state == AppLifecycleState.resumed) return;
    try {
      await plugin.show(
        id: n.peerId.hashCode & 0x7fffffff,
        title: n.title,
        body: n.body,
        payload: n.peerId,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'mensajes',
            'Mensajes y archivos',
            importance: Importance.high,
            priority: Priority.high,
          ),
        ),
      );
    } catch (e) {
      debugPrint('No se pudo avisar: $e');
    }
  });
}
