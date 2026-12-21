import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';

const _target = 'win32-x64';
const _limit = 128 * 1024 * 1024;

Future<Uint8List> _download(String version) async {
  final url = Uri.https(
    'github.com',
    '/jianLicio/multiscreen-preview-sdk/releases/download/v$version/multiscreen-preview-$_target.zip',
  );
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final response = await (await client.getUrl(url))
        .close()
        .timeout(const Duration(seconds: 45));
    if (response.statusCode != 200 || response.contentLength > _limit) {
      throw StateError(
        'Cannot download Multiscreen Preview v$version (HTTP ${response.statusCode}).',
      );
    }
    final data = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(const Duration(seconds: 30))) {
      if (data.length + chunk.length > _limit)
        throw StateError('Runtime archive too large.');
      data.add(chunk);
    }
    return data.takeBytes();
  } finally {
    client.close(force: true);
  }
}

Future<Directory> installRuntime(String? archivePath) async {
  if (Abi.current() != Abi.windowsX64) {
    throw UnsupportedError('This release requires Windows x64.');
  }
  final library = await Isolate.resolvePackageUri(
    Uri.parse('package:multiscreen_preview/multiscreen_preview.dart'),
  );
  final manifest = jsonDecode(
    await File.fromUri(library!.resolve('../tool/runtime.json')).readAsString(),
  );
  final hash = manifest['targets'][_target] as String;
  if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(hash))
    throw FormatException('Invalid runtime checksum.');
  final home = Platform.environment['USERPROFILE'];
  if (home == null || home.isEmpty)
    throw StateError('Missing Windows user profile.');
  final cache = Directory('$home/.multiscreen-preview/runtime');
  final target = Directory('${cache.path}/$hash');
  bool ready() => [
    'configure.exe',
    'node.exe',
    'engine.jsc',
    'start.cjs',
    'multiscreen_preview.vsix',
  ].every((name) => File('${target.path}/$name').existsSync());
  if (archivePath == null && ready()) return target;

  final bytes = archivePath == null
      ? await _download(manifest['version'] as String)
      : await File(archivePath).readAsBytes();
  if (sha256.convert(bytes).toString() != hash) {
    throw StateError('Runtime checksum mismatch. Nothing was installed.');
  }
  if (ready()) return target;
  await cache.create(recursive: true);
  final temp = await cache.createTemp('install-');
  try {
    final archive = ZipDecoder().decodeBytes(bytes, verify: true);
    for (final file in archive) {
      if (!file.isFile ||
          file.isSymbolicLink ||
          !file.name
              .split('/')
              .every(
                (part) =>
                    RegExp(r'^[a-zA-Z0-9_][a-zA-Z0-9_.-]*$').hasMatch(part),
              )) {
        throw FormatException('Invalid runtime file name.');
      }
      final output = File('${temp.path}/${file.name}');
      await output.parent.create(recursive: true);
      await output.writeAsBytes(file.content, flush: true);
    }
    try {
      await temp.rename(target.path);
    } on FileSystemException {
      if (!ready()) rethrow; // Another project may have finished first.
    }
  } finally {
    if (await temp.exists()) await temp.delete(recursive: true);
  }
  return target;
}

Future<void> main(List<String> args) async {
  try {
    final archive = args
        .where((arg) => arg.startsWith('--archive='))
        .firstOrNull;
    final runtime = await installRuntime(
      archive?.substring('--archive='.length),
    );
    final process = await Process.start('${runtime.path}/configure.exe', [
      if (args.contains('--no-vscode')) '--no-vscode',
    ], mode: ProcessStartMode.inheritStdio);
    exitCode = await process.exitCode;
  } catch (error) {
    stderr.writeln('Multiscreen Preview setup failed. $error');
    exitCode = 1;
  }
}
