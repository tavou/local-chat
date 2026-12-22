# Local Chat

Chat y envío de archivos entre equipos de la misma red local, sin servidor.

## Descargar
- [Android](https://github.com/tavou/local-chat/releases/latest/download/LocalChat-android.apk)
- [Windows](https://github.com/tavou/local-chat/releases/latest/download/LocalChat-windows.zip)
- [Mac](https://github.com/tavou/local-chat/releases/latest/download/LocalChat-mac.zip)
- [Linux](https://github.com/tavou/local-chat/releases/latest/download/LocalChat-linux.tar.gz)

## Instalar
**Android:** abre el archivo descargado y permite "instalar apps desconocidas" cuando lo pida.
Para actualizar, desinstala antes la versión anterior.

**Windows:** clic derecho en el zip > Propiedades > marca "Desbloquear" > Aceptar.
Luego "Extraer todo" y abre `local_chat.exe` (no lo saques de la carpeta).
Si aparece SmartScreen: "Más información" > "Ejecutar de todas formas".
En el firewall, permite las redes privadas.

**Mac:** abre el zip y arrastra la app a Aplicaciones. Ábrela una vez; si se bloquea, ve a
Ajustes del Sistema > Privacidad y seguridad > "Abrir igualmente". Permite el acceso a la red local.

**Linux:** `mkdir localchat && tar -xzf LocalChat-linux.tar.gz -C localchat && ./localchat/local_chat`

**iPhone:** todavía no hay instalador.

## Uso
1. Abre la app en dos equipos conectados a la misma red. Arriba aparece tu IP.
2. Elige el otro equipo y escribe. La primera vez, el otro debe aceptarte.
3. Si no aparece, usa "Conectar por IP". Puerto: TCP y UDP 53535.

En Windows, permite la app en el firewall para redes privadas.

## Favoritos y seguridad
- La estrella de un chat marca el equipo como favorito: sus archivos se reciben sin preguntar
  (se puede apagar en Ajustes).
- En el menú del chat puedes dejar de confiar o bloquear un equipo.

## Compilar
    flutter test
    flutter run

Cada sistema se compila en su propia máquina. `.github/workflows/build.yml`
genera Android, Windows, macOS y Linux desde GitHub Actions.

iPhone: hace falta un Mac con Xcode y una cuenta de Apple. La detección
automática requiere además el permiso de multidifusión de Apple; sin él,
usa "Conectar por IP".

## Pendiente
- Chats en grupo.
- Conector MCP para que dos Claude se envíen mensajes.
- Recibir con la app en segundo plano en celulares.
