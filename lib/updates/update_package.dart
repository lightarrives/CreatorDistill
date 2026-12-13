import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:xml/xml.dart';

import 'public_key.dart';

const _cdn = 'https://file.zbwork.cn/creator-distill/desktop';
const _releases = 'https://github.com/lightarrives/CreatorDistill/releases';
const _ns = 'http://www.andymatuschak.org/xml-namespaces/sparkle';
const _limit = 1024 * 1024 * 1024;
const updateChannel = MethodChannel('CreatorDistill/updates');

/// Only the URL may change when a release is mirrored. All the fields that
/// determine which file can be installed are covered by an Ed25519 signature.
class UpdatePackage {
  const UpdatePackage._(
    this.target,
    this.version,
    this.build,
    this.size,
    this.digest,
    this.signature,
  );

  final String target, version, digest, signature;
  final int build, size;
  String get fileName =>
      'CreatorDistill_${version}_${target.replaceAll('-', '_')}.${target.startsWith('macos') ? 'dmg' : 'exe'}';
  String get github => '$_releases/download/v$version/$fileName';
  String get mirror => '$_cdn/v$version/$digest/$fileName';
  static final _version = RegExp(
    r'^(0|[1-9][0-9]{0,7})\.(0|[1-9][0-9]{0,7})\.(0|[1-9][0-9]{0,7})$',
  );

  static Future<UpdatePackage> parse(String xml, String target) async {
    if (xml.length > 65536 ||
        xml.contains('<!DOCTYPE') ||
        !const {'macos-arm64', 'macos-x64', 'windows-x64'}.contains(target)) {
      throw const FormatException('Invalid feed');
    }
    final item = XmlDocument.parse(
      xml,
    ).rootElement.findElements('channel').single.findElements('item').single;
    final file = item.findElements('enclosure').single;
    final version = item
        .findElements('shortVersionString', namespace: _ns)
        .single
        .innerText;
    final build = int.parse(
      item.findElements('version', namespace: _ns).single.innerText,
    );
    final size = int.parse(file.getAttribute('length')!);
    final sha = file.getAttribute('sha256')!;
    final signature = file.getAttribute('edSignature', namespace: _ns)!;
    final proof = file.getAttribute('proof')!;
    final pkg = UpdatePackage._(target, version, build, size, sha, signature);
    if (file.getAttribute('target') != target ||
        !_version.hasMatch(version) ||
        build < 1 ||
        size < 1 ||
        size > _limit ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(sha) ||
        !RegExp(r'^[A-Za-z0-9+/]{86}==$').hasMatch(signature) ||
        !RegExp(r'^[A-Za-z0-9+/]{86}==$').hasMatch(proof) ||
        !{pkg.github, pkg.mirror}.contains(file.getAttribute('url'))) {
      throw const FormatException('Invalid package');
    }
    final key = SimplePublicKey(
      base64Decode(updatePublicKey),
      type: KeyPairType.ed25519,
    );
    if (!await Ed25519().verify(
      utf8.encode(
        'CreatorDistill|$target|$version|$build|$size|$sha|$signature',
      ),
      signature: Signature(base64Decode(proof), publicKey: key),
    )) {
      throw const FormatException('Invalid update signature');
    }
    return pkg;
  }

  bool newerThan(String current, int number) {
    if (number <= 0 || build <= number || !_version.hasMatch(current)) {
      return false;
    }
    final a = version.split('.').map(int.parse).toList();
    final b = current.split('.').map(int.parse).toList();
    for (int i = 0; i < 3; i++) {
      if (a[i] != b[i]) return a[i] > b[i];
    }
    return true;
  }

  Future<bool> matches(File f) async =>
      await FileSystemEntity.type(f.path, followLinks: false) ==
          FileSystemEntityType.file &&
      await f.length() == size &&
      (await sha256.bind(f.openRead()).single).toString() == digest;

  // Build a minimal feed from the verified fields. No remote XML or installer
  // arguments are ever forwarded to a privileged installer.
  String localFeed(String url) =>
      '<rss version="2.0" xmlns:sparkle="$_ns"><channel><title>CreatorDistill</title>'
      '<item><title>CreatorDistill $version</title><sparkle:version>$build</sparkle:version>'
      '<sparkle:shortVersionString>$version</sparkle:shortVersionString>'
      '<enclosure url="$url" length="$size" type="application/octet-stream" '
      'sparkle:version="$build" sparkle:edSignature="$signature"/></item></channel></rss>';
}

class UpdateStore {
  HttpClient? _active;
  HttpServer? _server;

  Future<T> _get<T>(
    String url,
    Future<T> Function(HttpClientResponse) body,
  ) async {
    final client =
        _active = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client
          .getUrl(Uri.parse(url))
          .timeout(const Duration(seconds: 10));
      request.headers.set('Accept-Encoding', 'identity');
      final response = await request.close().timeout(
            const Duration(seconds: 15),
          );
      if (response.statusCode != 200 ||
          response.redirects.any(
            (r) => r.location.hasScheme && r.location.scheme != 'https',
          )) {
        throw HttpException('HTTP ${response.statusCode}');
      }
      return await body(response);
    } finally {
      client.close(force: true);
      if (identical(client, _active)) _active = null;
    }
  }

  Future<UpdatePackage> latest(String target) async {
    final name = 'appcast-$target.xml';
    for (final root in [_cdn, '$_releases/latest/download']) {
      try {
        return await _get(
          '$root/$name?t=${DateTime.now().millisecondsSinceEpoch}',
          (r) async {
            final bytes = <int>[];
            await for (final chunk in r.timeout(const Duration(seconds: 8))) {
              if (bytes.length + chunk.length > 65536) {
                throw const FormatException('Feed too long');
              }
              bytes.addAll(chunk);
            }
            return UpdatePackage.parse(utf8.decode(bytes), target);
          },
        );
      } catch (_) {
        if (root != _cdn) rethrow;
      }
    }
    throw StateError('No feed');
  }

  Future<Directory> directory() async {
    final root = await getApplicationSupportDirectory();
    return Directory(
      '${root.path}/CreatorDistillUpdates',
    ).create(recursive: true);
  }

  Future<File?> cached(UpdatePackage pkg) async {
    final dir = await directory();
    final f = File('${dir.path}/${pkg.fileName}');
    return await pkg.matches(f) ? f : null;
  }

  Future<File> download(UpdatePackage pkg, void Function(int) progress) async {
    final dir = await directory();
    final file = File('${dir.path}/${pkg.fileName}');
    if (await pkg.matches(file)) return file;
    final tmp = await dir.createTemp('fetch-');
    try {
      final partial = File('${tmp.path}/download');
      for (final url in [pkg.mirror, pkg.github]) {
        try {
          await _get(url, (response) async {
            if (response.contentLength != -1 &&
                response.contentLength != pkg.size) {
              throw const FormatException('Wrong size');
            }
            final out = await partial.open(mode: FileMode.write);
            int count = 0;
            try {
              await for (final bytes in response.timeout(
                const Duration(seconds: 30),
              )) {
                count += bytes.length;
                if (count > pkg.size) throw const FormatException('Too large');
                await out.writeFrom(bytes);
                progress(count);
              }
            } finally {
              await out.close();
            }
          });
          if (!await pkg.matches(partial)) {
            throw const FormatException('Integrity check failed');
          }
          return await partial.rename(file.path);
        } catch (_) {
          if (url == pkg.github) rethrow;
          progress(0);
        }
      }
      throw StateError('No source');
    } finally {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    }
  }

  Future<void> cleanInstalled(String version) async {
    final dir = await directory();
    await for (final f in dir.list(followLinks: false)) {
      final name = f.uri.pathSegments.last;
      if (f is File &&
          name.startsWith('CreatorDistill_${version}_') &&
          (name.endsWith('.dmg') || name.endsWith('.exe'))) {
        await f.delete();
      }
    }
  }

  Future<void> install(UpdatePackage pkg, File file) async {
    if (!await pkg.matches(file)) {
      throw const FormatException('Installer changed');
    }
    if (Platform.isWindows) {
      if (await updateChannel.invokeMethod<bool>('install', {
            'path': file.absolute.path,
            'sha256': pkg.digest,
          }) !=
          true) {
        throw StateError('Windows installer unavailable');
      }
      return;
    }
    if (!Platform.isMacOS) throw UnsupportedError('Unsupported platform');
    // Sparkle verifies the DMG signature again before replacing the app.
    // Serve only this verified file, with a single-use random loopback prefix.
    await _server?.close(force: true);
    final server = _server = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    final rng = Random.secure();
    final prefix =
        '/${base64Url.encode(List.generate(24, (_) => rng.nextInt(256)))}';
    final origin = 'http://127.0.0.1:${server.port}';
    final installer = '$prefix/${pkg.fileName}';
    final feed = '$prefix/appcast.xml';
    server.listen((req) async {
      final res = req.response;
      try {
        if (!{'GET', 'HEAD'}.contains(req.method)) {
          res.statusCode = 405;
        } else if (req.uri.path == feed) {
          res.headers.contentType = ContentType(
            'application',
            'xml',
            charset: 'utf-8',
          );
          res.write(pkg.localFeed('$origin$installer'));
        } else if (req.uri.path == installer) {
          res.contentLength = pkg.size;
          res.headers.contentType = ContentType.binary;
          if (req.method == 'GET') await res.addStream(file.openRead());
        } else {
          res.statusCode = 404;
        }
        await res.close();
      } on IOException {
        /* Sparkle reports any aborted transfer. */
      }
    });
    try {
      final ok = await updateChannel
          .invokeMethod<bool>('install', '$origin$feed')
          .timeout(const Duration(minutes: 3));
      if (ok != true) throw StateError('Unable to start Sparkle');
    } finally {
      await server.close(force: true);
    }
  }

  void close() {
    _active?.close(force: true);
    _server?.close(force: true);
  }
}
