import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:sqlite3/sqlite3.dart';

typedef Data = Map<String, dynamic>;
const channel = MethodChannel('net.homenetbridge/v1');
String newId() => List.generate(
  16,
  (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
).join();

class Profiles {
  final Database db;
  Profiles(this.db) {
    db.execute(
      'CREATE TABLE IF NOT EXISTS profiles(id TEXT PRIMARY KEY, body TEXT NOT NULL)',
    );
  }
  static Future<Profiles> open() async {
    final dir = Platform.isWindows
        ? '${Platform.environment["LOCALAPPDATA"]}\\HomeNetBridge'
        : (await channel.invokeMethod<String>('directory'))!;
    await Directory(dir).create(recursive: true);
    return Profiles(sqlite3.open('$dir/profiles.db'));
  }

  List<Data> all() => [
    for (final row in db.select(
      'SELECT body FROM profiles ORDER BY rowid DESC',
    ))
      jsonDecode(row['body']) as Data,
  ];
  void save(Data d) => db.execute(
    'INSERT OR REPLACE INTO profiles VALUES(?,?)',
    [d['id'], jsonEncode(d)],
  );
  void remove(String id) => db.execute('DELETE FROM profiles WHERE id=?', [id]);
}

Future<Data> native(String op, String id, [String? config]) async {
  final args = {'op': op, 'id': id, 'config': ?config};
  if (!Platform.isWindows) {
    return Map<String, dynamic>.from(
      (await channel.invokeMapMethod(op, args))!,
    );
  }
  final file = File(Platform.resolvedExecutable).parent.path;
  final proc = await Process.start('$file\\bridge-native.exe', []);
  final output = proc.stdout.transform(utf8.decoder).join();
  final errors = proc.stderr.drain<void>();
  proc.stdin.add(utf8.encode(jsonEncode(args)));
  await proc.stdin.close();
  final code = await proc.exitCode.timeout(
    const Duration(seconds: 35),
    onTimeout: () {
      proc.kill();
      return -1;
    },
  );
  await errors;
  if (code != 0) {
    throw Exception('Проверьте установку WireGuard и права администратора');
  }
  return jsonDecode(await output) as Data;
}

bool validHost(String s) =>
    s.isNotEmpty &&
    s.length <= 253 &&
    (InternetAddress.tryParse(s) != null && !s.contains('%') ||
        RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9.-]*$').hasMatch(s));
bool cidr(String s) {
  final a = s.split('/');
  if (a.length != 2 || s.contains('%')) return false;
  final ip = InternetAddress.tryParse(a.first);
  final n = int.tryParse(a.last);
  return ip != null &&
      n != null &&
      n >= 0 &&
      n <= ip.rawAddress.length * 8 &&
      n.toString() == a.last;
}

bool keyValid(String k) =>
    RegExp(r'^[A-Za-z0-9+/]{43}=$').hasMatch(k) &&
    base64Decode(k).any((b) => b != 0);
Data invite(String s) {
  final d = jsonDecode(s) as Data;
  if (d['v'] != 1 ||
      !validHost(d['host']) ||
      d['port'] is! int ||
      d['port'] < 1 ||
      d['port'] > 65535 ||
      !RegExp(r'^[0-9a-f]{64}$').hasMatch(d['pin']) ||
      !RegExp(r'^[\w-]{43}$').hasMatch(d['token'])) {
    throw const FormatException('Неверное приглашение');
  }
  return d;
}

String configuration(Data d) {
  final ep = d['endpoint'] as String;
  final idx = ep.lastIndexOf(':');
  final host = ep.substring(0, idx);
  final port = int.parse(ep.substring(idx + 1));
  final routes = List<String>.from(d['routes']);
  final dns = d['dns'] as String;
  final addresses = (d['address'] as String)
      .split(',')
      .map((s) => s.trim())
      .toList();
  if (port < 1 ||
      port > 65535 ||
      !validHost(
        host.startsWith('[') && host.endsWith(']')
            ? host.substring(1, host.length - 1)
            : host,
      ) ||
      !keyValid(d['serverKey']) ||
      !addresses.every(cidr) ||
      addresses.isEmpty ||
      InternetAddress.tryParse(dns)?.type != InternetAddressType.IPv4 ||
      routes.isEmpty ||
      !routes.every(cidr) ||
      ep.contains(RegExp(r'\s'))) {
    throw const FormatException('Некорректный профиль');
  }
  if (!routes.contains('0.0.0.0/0') && !routes.contains('$dns/32')) {
    routes.add('$dns/32');
  }
  return '[Interface]\nAddress = ${addresses.join(", ")}\nDNS = $dns\n\n[Peer]\nPublicKey = ${d["serverKey"]}\nEndpoint = $ep\nAllowedIPs = ${routes.join(", ")}\nPersistentKeepalive = 25\n';
}

Future<Data> contact(Data d, [Data? payload]) async {
  final client = HttpClient(context: SecurityContext(withTrustedRoots: false))
    ..connectionTimeout = const Duration(seconds: 7)
    ..findProxy = (_) => 'DIRECT';
  client.badCertificateCallback = (cert, h, p) =>
      sha256.convert(cert.der).toString() == d['pin'];
  try {
    final uri = Uri(
      scheme: 'https',
      host: d['host'],
      port: d['port'],
      path: payload == null ? '/health' : '/v1/enroll',
    );
    final req = await client
        .openUrl(payload == null ? 'GET' : 'POST', uri)
        .timeout(const Duration(seconds: 9));
    req.followRedirects = false;
    if (payload != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(payload));
    }
    final res = await req.close().timeout(const Duration(seconds: 12));
    if (res.certificate == null ||
        sha256.convert(res.certificate!.der).toString() != d['pin']) {
      throw const HandshakeException();
    }
    if (res.statusCode == 204 && payload == null) return {};
    if (res.statusCode != 200) {
      throw Exception('Сервер отклонил запрос (HTTP ${res.statusCode})');
    }
    final body = await res
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 5));
    return jsonDecode(body) as Data;
  } finally {
    client.close(force: true);
  }
}

Future<Data> enroll(String code, String name, Profiles store) async {
  final d = invite(code);
  final id = newId();
  final key = (await native('create', id))['key'];
  try {
    final response = await contact(d, {
      'token': d['token'],
      'name': name,
      'key': key,
    });
    final p = <String, dynamic>{
      'host': d['host'],
      'pin': d['pin'],
      'port': d['port'],
      'name': response['name'],
      'address': response['address'],
      'dns': response['dns'],
      'serverKey': response['serverKey'],
      'endpoint': response['endpoint'],
      'routes': response['routes'],
      'id': id,
      'device': name,
      'key': key,
      'auto': false,
    };
    configuration(p);
    store.save(p);
    return p;
  } catch (_) {
    await native('delete', id);
    rethrow;
  }
}

Future<String> externalIP() async {
  final client = HttpClient()..findProxy = (_) => 'DIRECT';
  try {
    final req = await client
        .getUrl(Uri.https('api64.ipify.org', '/'))
        .timeout(const Duration(seconds: 6));
    req.followRedirects = false;
    final res = await req.close().timeout(const Duration(seconds: 6));
    final ip = await res
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 5));
    return InternetAddress.tryParse(ip.trim())!.address;
  } finally {
    client.close(force: true);
  }
}
