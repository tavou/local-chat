import 'dart:convert';
import 'dart:io';

import 'mcp.dart';

/// Registra el conector en la configuración de Claude de esta computadora,
/// la misma que usan la app de escritorio (pestaña Code) y la terminal.
class ClaudeConfig {
  ClaudeConfig([Map<String, String>? environment])
    : _env = environment ?? Platform.environment;

  final Map<String, String> _env;
  static const name = 'local-chat';

  File get file {
    final dir =
        _env['CLAUDE_CONFIG_DIR'] ??
        _env[Platform.isWindows ? 'USERPROFILE' : 'HOME'];
    if (dir == null) throw const FileSystemException('Sin carpeta personal');
    return File('$dir${Platform.pathSeparator}.claude.json');
  }

  Future<Map<String, dynamic>> _read() async {
    if (!await file.exists()) return {};
    final text = await file.readAsString();
    // Si no se entiende, se lanza el error: mejor no tocar que romperlo.
    return text.trim().isEmpty ? {} : jsonDecode(text) as Map<String, dynamic>;
  }

  Future<bool> connected(String token) async {
    try {
      final entry = (await _read())['mcpServers']?[name];
      return entry?['headers']?['Authorization'] == 'Bearer $token';
    } catch (_) {
      return false;
    }
  }

  Future<void> connect(String token, [int port = claudePort]) =>
      _edit((servers) {
        servers[name] = {
          'type': 'http',
          'url': 'http://127.0.0.1:$port/mcp',
          'headers': {'Authorization': 'Bearer $token'},
        };
      });

  Future<void> disconnect() async {
    if (await file.exists()) await _edit((servers) => servers.remove(name));
  }

  /// Cambia solo nuestra entrada y conserva todo lo demás.
  Future<void> _edit(void Function(Map<String, dynamic>) change) async {
    final config = await _read();
    final servers = Map<String, dynamic>.from(config['mcpServers'] ?? {});
    change(servers);
    config['mcpServers'] = servers;
    final target = await file.exists()
        ? File(await file.resolveSymbolicLinks())
        : file;
    final tmp = File('${target.path}.local-chat.tmp');
    await tmp.create();
    // Contiene claves: solo su dueño puede leerlo.
    if (!Platform.isWindows) await Process.run('chmod', ['600', tmp.path]);
    await tmp.writeAsString(
      const JsonEncoder.withIndent('  ').convert(config),
      flush: true,
    );
    await tmp.rename(target.path);
  }
}
