import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'core/node.dart';

/// Avisa de lo que llega cuando la app no está a la vista.
Future<void> startNotifications(Node node) async {
  final plugin = FlutterLocalNotificationsPlugin();
  try {
    await plugin.initialize(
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
