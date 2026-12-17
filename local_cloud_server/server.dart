import 'dart:io';

/// Lightweight local HTTP mock server for testing Snap Nadeen cloud filters
/// from both Android Emulator (10.0.2.2:8000) and real phones on Wi-Fi.
Future<void> main(List<String> args) async {
  final port = args.isNotEmpty ? int.tryParse(args.first) ?? 8000 : 8000;
  final rootDir = File.fromUri(Platform.script).parent;

  final server = await HttpServer.bind(InternetAddress.anyIPv4, port);
  stdout.writeln('Snap Nadeen Local Cloud Server running on port $port');
  stdout.writeln('  Localhost: http://127.0.0.1:$port/filters.json');
  stdout.writeln('  Emulator : http://10.0.2.2:$port/filters.json');
  stdout.writeln('  Serving  : ${rootDir.path}');

  await for (final request in server) {
    final res = request.response;
    res.headers.set('Access-Control-Allow-Origin', '*');
    res.headers.set('Cache-Control', 'no-cache');

    final rawPath = request.uri.path == '/' ? '/filters.json' : request.uri.path;
    final sanitized = rawPath
        .split('/')
        .where((s) => s.isNotEmpty && s != '..')
        .join(Platform.pathSeparator);

    final targetFile = File('${rootDir.path}${Platform.pathSeparator}$sanitized');
    stdout.writeln('[${DateTime.now().toIso8601String()}] ${request.method} $rawPath');

    if (await targetFile.exists()) {
      final lower = targetFile.path.toLowerCase();
      if (lower.endsWith('.json')) {
        res.headers.contentType = ContentType.json;
      } else if (lower.endsWith('.png')) {
        res.headers.contentType = ContentType('image', 'png');
      } else if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) {
        res.headers.contentType = ContentType('image', 'jpeg');
      }
      await res.addStream(targetFile.openRead());
    } else {
      res.statusCode = HttpStatus.notFound;
      res.write('Not Found: $rawPath');
    }
    await res.close();
  }
}
