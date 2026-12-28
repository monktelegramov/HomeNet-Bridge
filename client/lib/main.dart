import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'bridge.dart';
import 'design.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(App(await Profiles.open()));
}

class App extends StatelessWidget {
  final Profiles store;
  const App(this.store, {super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'HomeNet Bridge',
    theme: theme(),
    debugShowCheckedModeBanner: false,
    home: Home(store),
  );
}

const pages = [
  'Обзор',
  'Трафик',
  'Устройства',
  'Настройки',
  'Диагностика',
  'О проекте',
];
const icons = [
  Icons.space_dashboard_outlined,
  Icons.insights,
  Icons.devices_outlined,
  Icons.tune,
  Icons.monitor_heart_outlined,
  Icons.info_outline,
];

class Home extends StatefulWidget {
  final Profiles store;
  const Home(this.store, {super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int page = 0, failures = 0;
  late Data? p = widget.store.all().firstOrNull;
  final code = TextEditingController(),
      name = TextEditingController(text: Platform.operatingSystem),
      routes = TextEditingController();
  String? ip, message, health;
  bool busy = false, polling = false, want = false;
  Data? status;
  DateTime? last, started, retry;
  final down = <double>[], up = <double>[];
  bool get online => status?['up'] == true;
  bool get confirmed =>
      online &&
      (status?['handshake'] ?? 0) >
          DateTime.now().millisecondsSinceEpoch ~/ 1000 - 180;
  late Timer timer;
  @override
  void initState() {
    super.initState();
    if (p == null) {
      page = -1;
    } else {
      tick();
    }
    timer = Timer.periodic(const Duration(seconds: 2), (_) => tick());
  }

  @override
  void dispose() {
    timer.cancel();
    code.dispose();
    name.dispose();
    routes.dispose();
    super.dispose();
  }

  void go(int i) {
    setState(() {
      page = i;
      message = null;
      if (i == 3) routes.text = (p?['routes'] as List? ?? []).join(', ');
    });
  }

  void reset() {
    status = null;
    started = last = null;
    ip = health = null;
    down.clear();
    up.clear();
    want = false;
    failures = 0;
    retry = null;
  }

  Future<void> run(Future<void> Function() f) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await f();
    } catch (e) {
      message = e is FormatException
          ? 'Проверьте формат приглашения или маршруты'
          : e is HandshakeException
          ? 'Сертификат сервера не совпал с приглашением'
          : e is SocketException || e is TimeoutException
          ? 'Сервер недоступен. Проверьте сеть и порты.'
          : e.toString().startsWith('Exception:')
          ? e.toString().substring(11)
          : 'Операция не выполнена. Проверьте разрешения и настройки VPN.';
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
        });
      }
    }
  }

  Future<void> tick() async {
    if (p == null || busy || polling) return;
    polling = true;
    final id = p!['id'];
    try {
      final s = await native('status', id);
      if (!mounted || busy || id != p?['id']) return;
      final now = DateTime.now();
      if (s['up'] == true) {
        final dt = last == null ? 0 : now.difference(last!).inMilliseconds;
        if (online && dt > 0) {
          for (final k in ['rx', 'tx']) {
            final a = k == 'rx' ? down : up;
            if (s[k] != null && status?[k] != null) {
              a.add(max(0.0, (s[k] - status![k]) * 1000 / dt));
              if (a.length > 60) a.removeAt(0);
            }
          }
        }
        if (!online) ip = null;
        want = true;
        failures = 0;
        started ??= p!['since'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(p!['since']);
      } else {
        if (online) ip = null;
        started = null;
        down.clear();
        up.clear();
      }
      setState(() {
        last = now;
        status = s;
      });
      if (!online &&
          want &&
          p!['auto'] == true &&
          (retry == null || now.isAfter(retry!))) {
        retry = now.add(Duration(seconds: min(60, 4 << min(4, failures++))));
        await run(start);
      }
    } catch (_) {
      if (mounted && !busy) {
        setState(() {
          status = null;
        });
      }
    } finally {
      polling = false;
    }
  }

  Future<void> start() async {
    final d = p!;
    await native('start', d['id'], configuration(d));
    started = DateTime.now();
    d['since'] = started!.millisecondsSinceEpoch;
    widget.store.save(d);
    want = true;
    ip = null;
    status = await native('status', d['id']);
  }

  Future<void> toggle() async {
    if (p == null) {
      go(6);
      return;
    }
    if (online || want) {
      want = false;
      await native('stop', p!['id']);
      reset();
      status = {'up': false};
    } else {
      await start();
    }
  }

  Future<void> checkIP() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Проверить внешний IP?'),
        content: const Text(
          'Сервис api64.ipify.org увидит ваш текущий IP-адрес. В раздельном режиме запрос может пройти мимо VPN.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Проверить'),
          ),
        ],
      ),
    );
    if (ok == true) ip = await externalIP();
  }

  Widget action(String text, IconData icon, Future<void> Function() onTap) =>
      FilledButton.icon(
        onPressed: busy ? null : () => run(onTap),
        icon: Icon(icon),
        label: Text(text),
      );
  Widget get meters => Row(
    children: [
      meter(true, status?['rx'], down),
      const SizedBox(width: 12),
      meter(false, status?['tx'], up),
    ],
  );
  Widget get address => box(
    Row(
      children: [
        const Icon(Icons.language, color: mint),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              label('Внешний IP'),
              SelectableText(ip ?? 'Не проверен'),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Проверить IP',
          onPressed: busy ? null : () => run(checkIP),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
  );
  String get state => p == null
      ? 'Добавьте сервер'
      : status == null
      ? 'Состояние неизвестно'
      : confirmed
      ? 'Есть рукопожатие'
      : online
      ? 'Интерфейс активен'
      : want
      ? 'Связь потеряна'
      : 'Отключено';
  String get duration => started == null || !online
      ? '—'
      : DateTime.now().difference(started!).toString().split('.').first;
  List<Widget> body() {
    switch (page) {
      case -1:
        return [
          const SizedBox(height: 32),
          Center(
            child: CustomPaint(
              painter: Orbit(true),
              child: const SizedBox.square(
                dimension: 245,
                child: Icon(Icons.home_outlined, size: 92, color: mint),
              ),
            ),
          ),
          const SizedBox(height: 30),
          const Text(
            'Домашняя сеть.\nГде бы вы ни были.',
            style: TextStyle(
              fontSize: 32,
              height: 1.16,
              fontWeight: FontWeight.w700,
              letterSpacing: -1,
            ),
          ),
          const SizedBox(height: 16),
          label(
            'Подключите это устройство к своему серверу через WireGuard. Для первого входа понадобится приглашение с домашнего компьютера.',
          ),
          const SizedBox(height: 28),
          action('Добавить сервер', Icons.add_link, () async => go(6)),
          TextButton(
            onPressed: () => go(0),
            child: const Text('Перейти к обзору'),
          ),
        ];
      case 6:
        return [
          title('Новый сервер'),
          const SizedBox(height: 16),
          label(
            'Используйте только код, полученный от владельца вашего сервера. Приглашение действует один раз.',
          ),
          const SizedBox(height: 18),
          if (!Platform.isWindows) ...[
            action('Сканировать QR', Icons.qr_code_scanner, () async {
              final result = await Navigator.push<String>(
                context,
                MaterialPageRoute(builder: (_) => const Scan()),
              );
              if (result != null) code.text = result;
            }),
            const SizedBox(height: 16),
          ],
          TextField(
            controller: code,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(labelText: 'Код приглашения'),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: name,
            maxLength: 48,
            decoration: const InputDecoration(labelText: 'Имя устройства'),
          ),
          const SizedBox(height: 16),
          action('Сопрячь устройство', Icons.link, () async {
            if (name.text.trim().isEmpty) {
              throw Exception('Укажите имя устройства');
            }
            p = await enroll(code.text.trim(), name.text.trim(), widget.store);
            reset();
            code.clear();
            go(0);
          }),
          TextButton(onPressed: () => go(2), child: const Text('Назад')),
        ];
      case 1:
        return [
          meters,
          address,
          box(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                label('Длительность сеанса'),
                title(duration),
                const SizedBox(height: 12),
                label(
                  'График показывает последние 60 замеров. Объём трафика отсчитывается с момента запуска интерфейса.',
                ),
              ],
            ),
          ),
        ];
      case 2:
        return [
          for (final d in widget.store.all())
            box(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    d['name'],
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  label('${d["device"]} · ${d["address"]}'),
                  label(
                    d['since'] == null
                        ? 'Ещё не запускалось'
                        : 'Последний запуск · ${DateTime.fromMillisecondsSinceEpoch(d["since"]).toString().split(".")[0]}',
                  ),
                  Wrap(
                    children: [
                      TextButton(
                        onPressed: busy || online || want
                            ? null
                            : () => setState(() {
                                reset();
                                p = d;
                                widget.store.save(d);
                                go(0);
                              }),
                        child: Text(
                          p?['id'] == d['id'] ? 'Выбрано' : 'Выбрать',
                        ),
                      ),
                      TextButton(
                        onPressed: busy || online || want
                            ? null
                            : () => run(() async {
                                final ok = await showDialog<bool>(
                                  context: context,
                                  builder: (c) => AlertDialog(
                                    title: const Text(
                                      'Удалить локальный ключ?',
                                    ),
                                    content: const Text(
                                      'Для повторного доступа потребуется новое приглашение. Отзовите доступ отдельно на сервере.',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(c, false),
                                        child: const Text('Отмена'),
                                      ),
                                      TextButton(
                                        onPressed: () => Navigator.pop(c, true),
                                        child: const Text('Удалить'),
                                      ),
                                    ],
                                  ),
                                );
                                if (ok != true) return;
                                await native('delete', d['id']);
                                widget.store.remove(d['id']);
                                reset();
                                p = widget.store.all().firstOrNull;
                              }),
                        child: const Text('Удалить'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          if (!online && !want)
            action('Добавить сервер', Icons.add, () async => go(6)),
          const SizedBox(height: 12),
          label(
            'Здесь хранятся профили этого устройства. Полным списком и отзывом доступа управляет владелец сервера.',
          ),
        ];
      case 3:
        if (p == null) return [label('Сначала добавьте домашний сервер')];
        return [
          box(
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Переподключение'),
              subtitle: label(
                'При остановке интерфейса, пока приложение работает',
              ),
              value: p!['auto'],
              onChanged: (v) => setState(() {
                p!['auto'] = v;
                widget.store.save(p!);
              }),
            ),
          ),
          label(
            'Раздельные маршруты пропускают остальной трафик вне VPN. Адрес DNS добавляется автоматически.',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: routes,
            enabled: !online && !want,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Маршруты CIDR через запятую',
            ),
          ),
          TextButton(
            onPressed: online || want
                ? null
                : () => routes.text = '0.0.0.0/0, ::/0',
            child: const Text('Весь трафик IPv4 и IPv6'),
          ),
          if (!online && !want)
            action('Сохранить', Icons.done, () async {
              final updated = {
                ...p!,
                'routes': routes.text.split(',').map((x) => x.trim()).toList(),
              };
              configuration(updated);
              widget.store.save(updated);
              p = updated;
              message = 'Настройки сохранены';
            })
          else
            label('Отключитесь для изменения маршрутов.'),
        ];
      case 4:
        return [
          box(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                title(state),
                label('UDP · ${p?["endpoint"] ?? "—"}'),
                label('DNS · ${p?["dns"] ?? "—"}'),
                label(
                  'Последнее рукопожатие · ${(status?["handshake"] ?? 0) == 0 ? "—" : DateTime.fromMillisecondsSinceEpoch(status!["handshake"] * 1000)}',
                ),
              ],
            ),
          ),
          if (p != null) ...[
            action('Проверить HTTPS', Icons.network_check, () async {
              health = null;
              await contact(p!);
              health = 'Сертификат подтверждён, сервер отвечает';
            }),
            const SizedBox(height: 12),
            label(
              health ?? 'HTTPS проверяет доступность регистрации. Для проверки VPN нужны рукопожатие и тест маршрутов.',
            ),
            const SizedBox(height: 16),
          ],
          address,
        ];
      case 5:
        return [
          box(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                title('HomeNet Bridge'),
                label('0.1.0 • Предварительная версия'),
                const SizedBox(height: 16),
                const Text(
                  'Доступ к собственной домашней сети через WireGuard. Доступность зависит от оператора, маршрутизатора и настроек сервера.',
                ),
                TextButton(
                  onPressed: () => showLicensePage(
                    context: context,
                    applicationName: 'HomeNet Bridge',
                  ),
                  child: const Text('Лицензии библиотек'),
                ),
              ],
            ),
          ),
        ];
      default:
        return [
          Center(
            child: Text(
              p?['name'] ?? 'Домашний сервер',
              style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 6),
          Center(
            child: Text(
              state,
              style: TextStyle(color: confirmed ? mint : muted),
            ),
          ),
          Center(
            child: CustomPaint(
              painter: Orbit(online),
              child: SizedBox.square(
                dimension: 254,
                child: Center(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 350),
                    width: 150,
                    height: 150,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: online ? panel : mint,
                      border: Border.all(color: mint, width: 2),
                      boxShadow: [
                        BoxShadow(
                          color: mint.withValues(alpha: .17),
                          blurRadius: 34,
                        ),
                      ],
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: busy ? null : () => run(toggle),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              p == null ? Icons.add : Icons.power_settings_new,
                              size: 48,
                              color: online ? mint : bg,
                            ),
                            Text(
                              p == null
                                  ? 'Добавить'
                                  : online || want
                                  ? 'Disconnect'
                                  : 'Connect',
                              style: TextStyle(
                                color: online ? mint : bg,
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Center(child: label('Сеанс   $duration')),
          const SizedBox(height: 18),
          meters,
          address,
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 830;
    final nav = SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          const SizedBox(height: 22),
          for (int i = 0; i < pages.length; i++)
            ListTile(
              leading: Icon(icons[i]),
              title: Text(pages[i]),
              selected: page == i,
              selectedTileColor: mint.withValues(alpha: .08),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              onTap: busy
                  ? null
                  : () {
                      if (!wide) Navigator.pop(context);
                      go(i);
                    },
            ),
        ],
      ),
    );
    return Scaffold(
      drawer: wide ? null : Drawer(child: nav),
      appBar: AppBar(
        backgroundColor: bg,
        title: const FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.hub_outlined, color: mint),
              SizedBox(width: 10),
              Text(
                'HomeNet',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
              ),
              Text(' Bridge', style: TextStyle(color: mint, fontSize: 19)),
            ],
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Диагностика',
            onPressed: busy ? null : () => go(4),
            icon: const Icon(Icons.monitor_heart_outlined),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: Row(
          children: [
            if (wide) SizedBox(width: 238, child: nav),
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: ListView(
                      key: ValueKey(page),
                      padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
                      children: [
                        if (page > 0 && page < 6) ...[
                          title(pages[page]),
                          const SizedBox(height: 22),
                        ],
                        if (busy) const LinearProgressIndicator(),
                        if (message != null) box(Text(message!)),
                        ...body(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class Scan extends StatefulWidget {
  const Scan({super.key});
  @override
  State<Scan> createState() => _ScanState();
}

class _ScanState extends State<Scan> {
  bool sent = false;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('QR-код сервера')),
    body: MobileScanner(
      onDetect: (c) {
        final s = c.barcodes.firstOrNull?.rawValue;
        if (!sent && s != null) {
          sent = true;
          Navigator.pop(context, s);
        }
      },
    ),
  );
}
