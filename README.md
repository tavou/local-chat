# Red Chat

Chat y envío de archivos entre equipos de la misma red local, sin servidor.

## Uso
1. Abre la app en dos equipos conectados a la misma red.
2. Elige el otro equipo y escribe. La primera vez, el otro debe aceptarte.
3. Si no aparece, usa "Conectar por IP". Puerto: TCP y UDP 53535.

En Windows, permite la app en el firewall para redes privadas.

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
