import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'system_service.dart';

class RadarService {
  static final RadarService _instance = RadarService._internal();
  factory RadarService() => _instance;
  RadarService._internal();

  static const int udpPort = 45456;
  static const String discoverPacket = 'MFLIX_DISCOVER_V1';
  static const String defaultHostname = 'mphatic.local';
  static const String cloudTunnelOrigin = 'https://notak.mphathisi.com';

  String? _gatewayIp;
  String? _gatewayId;
  String? _deviceToken;
  String? _deviceId;
  String? _wifiSsid;
  bool _isOnline = false;
  bool _isCloudFallback = false;
  bool _lastAuthRejected = false;
  int _itemsCount = 0;
  int _seriesCount = 0;
  List<String> _recentHosts = [];
  DateTime _lastResumeProbe = DateTime.fromMillisecondsSinceEpoch(0);

  String? get gatewayIp => _gatewayIp;
  String? get gatewayId => _gatewayId;
  String? get deviceToken => _deviceToken;
  String? get deviceId => _deviceId;
  String? get wifiSsid => _wifiSsid;
  bool get isOnline => _isOnline;
  bool get isCloudFallback => _isCloudFallback;
  bool get lastAuthRejected => _lastAuthRejected;
  int get itemsCount => _itemsCount;
  int get seriesCount => _seriesCount;
  List<String> get recentHosts => List.unmodifiable(_recentHosts);

  Future<void> clearToken() async {
    _deviceToken = null;
    _lastAuthRejected = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('mflix_device_token');
    } catch (_) {}
  }

  String _originFor(String hostOrOrigin) {
    final h = hostOrOrigin.trim().replaceAll(RegExp(r'/+$'), '');
    if (h.startsWith('http://') || h.startsWith('https://')) {
      return h;
    }
    return 'http://$h';
  }

  final _statusController = StreamController<bool>.broadcast();
  Stream<bool> get onStatusChange => _statusController.stream;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _gatewayIp = prefs.getString('mflix_gateway_ip') ?? '192.168.0.10';
    _gatewayId = prefs.getString('mflix_gateway_id');
    _deviceToken = prefs.getString('mflix_device_token');
    _deviceId = prefs.getString('mflix_device_id');
    _recentHosts = List<String>.from(prefs.getStringList('mflix_recent_hosts') ?? const []);

    if (_deviceId == null || _deviceId!.isEmpty) {
      final rand = Random().nextInt(999999);
      _deviceId = 'mflix_a17_${DateTime.now().millisecondsSinceEpoch}_$rand';
      await prefs.setString('mflix_device_id', _deviceId!);
    }

    // Run radar discovery in background
    await discoverGateway();
  }

  Future<bool> discoverGateway() async {
    _isCloudFallback = false;

    // Tier 1a: Offline Direct (Saved LAN IP, Mint Direct AP, USB Tether, Default, mDNS)
    final saved = (_gatewayIp != null &&
            _gatewayIp!.isNotEmpty &&
            !_gatewayIp!.contains('notak.mphathisi.com'))
        ? _gatewayIp!
        : null;
    final initialCandidates = <String>{
      ?saved,
      ..._recentHosts.where((h) => h.isNotEmpty && !h.contains('notak.mphathisi.com')),
      '10.42.0.1',
      '192.168.42.129',
      '192.168.0.10',
      defaultHostname,
    };
    final probeResults = await Future.wait(
      initialCandidates.map((c) async {
        final data = await _pingBeaconData(c);
        return data != null ? MapEntry(c, data) : null;
      }),
    );
    for (final hit in probeResults) {
      if (hit != null) {
        _applyBeaconData(hit.key, hit.value);
        final prefs = await SharedPreferences.getInstance();
        if (_gatewayIp != null && _gatewayIp!.isNotEmpty) {
          await prefs.setString('mflix_gateway_ip', _gatewayIp!);
          await _rememberHost(_gatewayIp!);
        }
        _isCloudFallback = false;
        _isOnline = true;
        _statusController.add(true);
        return true;
      }
    }

    // Tier 1b: UDP Broadcast Radar on port 45456
    final udpFoundIp = await _udpBroadcastDiscover();
    if (udpFoundIp != null && await _pingGateway(udpFoundIp)) {
      _gatewayIp = udpFoundIp;
      _isCloudFallback = false;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('mflix_gateway_ip', udpFoundIp);
      await _rememberHost(udpFoundIp);
      _isOnline = true;
      _statusController.add(true);
      return true;
    }

    // Tier 1c: Fast subnet scan around local device IPs
    final subnetIp = await _fastSubnetScan();
    if (subnetIp != null) {
      _gatewayIp = subnetIp;
      _isCloudFallback = false;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('mflix_gateway_ip', subnetIp);
      await _rememberHost(subnetIp);
      _isOnline = true;
      _statusController.add(true);
      return true;
    }

    // Tier 2 & 3: Authenticated 1 KB LAN Rendezvous -> Visible Cloud Fallback (Pre-paired Only)
    if (_deviceToken != null && _deviceToken!.isNotEmpty) {
      final cloudData = await _pingBeaconData(cloudTunnelOrigin);
      if (cloudData != null) {
        final rendezvousIp = (cloudData['lan_ip'] ?? '').toString().trim();
        if (rendezvousIp.isNotEmpty &&
            !rendezvousIp.startsWith('127.') &&
            await _pingGateway(rendezvousIp)) {
          _gatewayIp = rendezvousIp;
          _isCloudFallback = false;
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('mflix_gateway_ip', rendezvousIp);
          await _rememberHost(rendezvousIp);
          _isOnline = true;
          _statusController.add(true);
          return true;
        }

        // Severe fallback active — do not overwrite saved LAN IP
        _gatewayIp = cloudTunnelOrigin;
        _isCloudFallback = true;
        _isOnline = true;
        _statusController.add(true);
        return true;
      }
    }

    _isOnline = false;
    _isCloudFallback = false;
    _statusController.add(false);
    return false;
  }

  Future<Map<String, dynamic>?> _pingBeaconData(String hostOrOrigin) async {
    try {
      final origin = _originFor(hostOrOrigin);
      final uri = Uri.parse('$origin/mflix/mobile_api.php?action=beacon');
      final headers = <String, String>{};
      if (_deviceToken != null && _deviceToken!.isNotEmpty) {
        headers['X-MFlix-Token'] = _deviceToken!;
      }
      if (_deviceId != null && _deviceId!.isNotEmpty) {
        headers['X-Device-Id'] = _deviceId!;
      }
      final resp = await http
          .get(uri, headers: headers)
          .timeout(const Duration(milliseconds: 2600));
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body);
        if (data is Map<String, dynamic> && data['service'] == 'MFLIX_GATEWAY_V1') {
          return data;
        }
      }
    } catch (_) {}
    return null;
  }

  void _applyBeaconData(String host, Map<String, dynamic> data) {
    _gatewayId = data['gateway_id']?.toString();
    final ssid = (data['wifi_ssid'] ?? '').toString().trim();
    if (ssid.isNotEmpty) _wifiSsid = ssid;
    _itemsCount = (data['items_count'] as num?)?.toInt() ?? 0;
    _seriesCount = (data['series_count'] as num?)?.toInt() ?? 0;
    final lanIp = data['lan_ip']?.toString() ?? '';
    if (lanIp.isNotEmpty && !lanIp.startsWith('127.') && !host.contains('notak.mphathisi.com')) {
      _gatewayIp = lanIp;
    } else if (!host.contains('notak.mphathisi.com')) {
      _gatewayIp = host;
    }
  }

  Future<bool> _pingGateway(String host) async {
    final data = await _pingBeaconData(host);
    if (data == null) return false;
    _applyBeaconData(host, data);
    return true;
  }

  Future<String?> _udpBroadcastDiscover() async {
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;

      final completer = Completer<String?>();
      final timer = Timer(const Duration(milliseconds: 2000), () {
        if (!completer.isCompleted) completer.complete(null);
      });

      socket.listen((RawSocketEvent event) {
        if (event == RawSocketEvent.read) {
          final datagram = socket?.receive();
          if (datagram != null) {
            try {
              final msg = utf8.decode(datagram.data);
              final data = jsonDecode(msg);
              if (data['service'] == 'MFLIX_GATEWAY_V1') {
                final lanIp = data['lan_ip']?.toString() ?? datagram.address.address;
                timer.cancel();
                if (!completer.isCompleted) completer.complete(lanIp);
              }
            } catch (_) {}
          }
        }
      });

      final bytes = utf8.encode(discoverPacket);
      final targets = <String>{'255.255.255.255'};
      try {
        final deviceIps = await SystemService.getLocalIps();
        for (final ip in deviceIps) {
          final parts = ip.split('.');
          if (parts.length == 4) {
            targets.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
          }
        }
      } catch (_) {}

      void sendAll() {
        for (final t in targets) {
          try {
            socket?.send(bytes, InternetAddress(t), udpPort);
          } catch (_) {}
        }
      }

      sendAll();
      Timer(const Duration(milliseconds: 240), () {
        if (!completer.isCompleted) sendAll();
      });

      final result = await completer.future;
      socket.close();
      return result;
    } catch (_) {
      socket?.close();
      return null;
    }
  }

  Future<String?> _fastSubnetScan() async {
    final deviceIps = await SystemService.getLocalIps();
    final subnets = <String>{};

    for (final ip in deviceIps) {
      final parts = ip.split('.');
      if (parts.length == 4) {
        subnets.add('${parts[0]}.${parts[1]}.${parts[2]}.');
      }
    }
    // Add default fallbacks
    subnets.addAll(['192.168.0.', '192.168.1.', '192.168.43.']);

    for (final subnet in subnets) {
      final priorityHosts = [10, 1, 2, 3, 4, 5, 100, 101, 150];
      final hits = await Future.wait(
        priorityHosts.map((last) async {
          final ip = '$subnet$last';
          final data = await _pingBeaconData(ip);
          return data != null ? MapEntry(ip, data) : null;
        }),
      );
      for (final h in hits) {
        if (h != null) {
          _applyBeaconData(h.key, h.value);
          return _gatewayIp ?? h.key;
        }
      }
    }
    return null;
  }

  Future<void> _rememberHost(String host) async {
    final clean = host.trim().replaceAll(RegExp(r'^https?://'), '').replaceAll(RegExp(r'/.*$'), '');
    if (clean.isEmpty || clean.contains('notak.mphathisi.com') || clean.startsWith('127.')) return;
    _recentHosts = [clean, ..._recentHosts.where((h) => h != clean)].take(6).toList();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('mflix_recent_hosts', _recentHosts);
    } catch (_) {}
  }

  Future<void> silentReconnectOnResume() async {
    final now = DateTime.now();
    if (now.difference(_lastResumeProbe).inSeconds < 4) return;
    _lastResumeProbe = now;
    if (!_isOnline || _isCloudFallback) {
      await discoverGateway();
    } else if (_gatewayIp != null && _gatewayIp!.isNotEmpty) {
      final ok = await _pingGateway(_gatewayIp!);
      if (!ok) {
        await discoverGateway();
      }
    }
  }

  static Map<String, String>? parsePairInput(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    if (trimmed.contains('://')) {
      final uri = Uri.tryParse(trimmed);
      if (uri != null) {
        final scheme = uri.scheme.toLowerCase();
        if (scheme == 'mflix' || scheme == 'gateway' || scheme == 'mboard' || scheme == 'mshare' || scheme == 'mread' || scheme == 'mspot') {
          final host = (uri.queryParameters['h'] ?? uri.queryParameters['host'] ?? '').trim();
          if (host.isEmpty) return null;
          final hp = (uri.queryParameters['hp'] ?? '').trim();
          final ticket = (uri.queryParameters['q'] ?? uri.queryParameters['ticket'] ?? '').trim();
          final hostWithPort = (hp.isNotEmpty && hp != '80' && !host.contains(':')) ? '$host:$hp' : host;
          return {
            'host': hostWithPort,
            'ticket': ticket,
          };
        }
        if ((scheme == 'http' || scheme == 'https') && uri.host.isNotEmpty) {
          final hostWithPort = (uri.hasPort && uri.port != 80 && uri.port != 443)
              ? '${uri.host}:${uri.port}'
              : uri.host;
          return {
            'host': scheme == 'https' ? 'https://$hostWithPort' : hostWithPort,
            'ticket': (uri.queryParameters['q'] ?? uri.queryParameters['ticket'] ?? '').trim(),
          };
        }
      }
    }

    // Bare IP or hostname[:port]
    final bare = trimmed.split('/').first.trim();
    final validHost = RegExp(r'^[a-zA-Z0-9._-]+(:\d{1,5})?$');
    if (validHost.hasMatch(bare) && bare.contains('.')) {
      return {'host': bare, 'ticket': ''};
    }
    return null;
  }

  Future<Map<String, dynamic>> pairFromQr(
    String raw, {
    String deviceName = 'Galaxy A17',
    String deviceModel = 'Samsung Galaxy',
  }) async {
    final parsed = parsePairInput(raw);
    if (parsed == null) {
      return {'ok': false, 'error': 'Unrecognized QR code or IP address'};
    }
    final host = parsed['host']!;
    final ticket = parsed['ticket'] ?? '';
    final origin = _originFor(host);

    if (_deviceId == null || _deviceId!.isEmpty) {
      final prefs = await SharedPreferences.getInstance();
      final rand = Random().nextInt(999999);
      _deviceId = 'mflix_a17_${DateTime.now().millisecondsSinceEpoch}_$rand';
      await prefs.setString('mflix_device_id', _deviceId!);
    }

    if (ticket.isNotEmpty) {
      try {
        final uri = Uri.parse('$origin/mflix/mobile_api.php?action=qr_pair');
        final resp = await http.post(
          uri,
          body: {
            'ticket': ticket,
            'device_id': _deviceId!,
            'device_name': deviceName,
            'device_model': deviceModel,
          },
        ).timeout(const Duration(seconds: 6));

        final data = jsonDecode(resp.body);
        if (resp.statusCode == 200 && data is Map<String, dynamic> && data['ok'] == true) {
          _deviceToken = data['token']?.toString();
          _gatewayId = data['gateway_id']?.toString();
          final lanIp = (data['lan_ip'] ?? '').toString().trim();
          _gatewayIp = (lanIp.isNotEmpty && !lanIp.startsWith('127.')) ? lanIp : host;
          _wifiSsid = data['wifi_ssid']?.toString();
          _isCloudFallback = false;
          _isOnline = true;

          final prefs = await SharedPreferences.getInstance();
          if (_deviceToken != null && _deviceToken!.isNotEmpty) {
            await prefs.setString('mflix_device_token', _deviceToken!);
          }
          await prefs.setString('mflix_gateway_id', _gatewayId ?? '');
          await prefs.setString('mflix_gateway_ip', _gatewayIp!);
          await _rememberHost(_gatewayIp!);
          _statusController.add(true);
          return {'ok': true, 'paired': true, 'host': _gatewayIp};
        }
        return {
          'ok': false,
          'error': (data is Map ? data['error']?.toString() : null) ?? 'QR ticket rejected (HTTP ${resp.statusCode})',
        };
      } catch (e) {
        return {'ok': false, 'error': 'Cannot reach $host over Wi-Fi. Check same network.'};
      }
    }

    // No signed ticket: direct LAN probe & re-bind host
    final reachable = await _pingGateway(host);
    if (!reachable) {
      return {'ok': false, 'error': 'MFlix Gateway unreachable at $host'};
    }
    _isCloudFallback = false;
    _isOnline = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('mflix_gateway_ip', _gatewayIp ?? host);
    await _rememberHost(_gatewayIp ?? host);
    _statusController.add(true);

    final hasToken = _deviceToken != null && _deviceToken!.isNotEmpty;
    return {
      'ok': true,
      'paired': hasToken,
      'host': _gatewayIp ?? host,
      if (!hasToken) 'message': 'Connected to ${_gatewayIp ?? host}! Enter password or scan PC QR to pair.',
    };
  }

  Future<Map<String, dynamic>> pairDevice({
    required String password,
    String deviceName = 'Galaxy A17',
    String deviceModel = 'Samsung Galaxy',
  }) async {
    if (_gatewayIp == null || _isCloudFallback) {
      await discoverGateway();
      if (!_isOnline || _isCloudFallback) {
        return {
          'ok': false,
          'error': 'Pairing is strictly Local Wi-Fi / LAN only. Connect to same Wi-Fi once to pair.'
        };
      }
    }

    try {
      final origin = _originFor(_gatewayIp!);
      final uri = Uri.parse('$origin/mflix/mobile_api.php?action=pair');
      final resp = await http.post(
        uri,
        body: {
          'password': password,
          'device_id': _deviceId ?? 'mflix_client',
          'device_name': deviceName,
          'device_model': deviceModel,
        },
      ).timeout(const Duration(seconds: 5));

      final data = jsonDecode(resp.body);
      if (resp.statusCode == 200 && data['ok'] == true) {
        _deviceToken = data['token'];
        _gatewayId = data['gateway_id'];
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('mflix_device_token', _deviceToken!);
        await prefs.setString('mflix_gateway_id', _gatewayId ?? '');
        await prefs.setString('mflix_gateway_ip', _gatewayIp!);
        await _rememberHost(_gatewayIp!);
        _isOnline = true;
        _statusController.add(true);
        return {'ok': true};
      } else {
        return {'ok': false, 'error': data['error'] ?? 'Pairing rejected by gateway'};
      }
    } catch (e) {
      return {'ok': false, 'error': 'Connection timeout: $e'};
    }
  }

  Future<Map<String, dynamic>?> fetchCatalog() async {
    _lastAuthRejected = false;
    if (_gatewayIp == null || _deviceToken == null) return null;
    try {
      final origin = _originFor(_gatewayIp!);
      final uri = Uri.parse('$origin/mflix/mobile_api.php?action=catalog');
      final resp = await http.get(
        uri,
        headers: {
          'X-MFlix-Token': _deviceToken!,
          'X-Device-Id': _deviceId ?? '',
        },
      ).timeout(const Duration(seconds: 8));

      if (resp.statusCode == 401) {
        _lastAuthRejected = true;
        return null;
      }
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body);
        if (data['ok'] == true) {
          _isOnline = true;
          return data;
        }
      }
    } catch (_) {
      _isOnline = false;
      _isCloudFallback = false;
      _statusController.add(false);
    }
    return null;
  }

  Future<void> syncProgress({
    required int movieId,
    required double position,
    required double duration,
  }) async {
    if (_gatewayIp == null || _deviceToken == null) return;
    try {
      final origin = _originFor(_gatewayIp!);
      final uri = Uri.parse('$origin/mflix/mobile_api.php?action=progress');
      await http.post(
        uri,
        headers: {
          'X-MFlix-Token': _deviceToken!,
          'X-Device-Id': _deviceId ?? '',
        },
        body: {
          'movie_id': movieId.toString(),
          'position': position.toStringAsFixed(1),
          'duration': duration.toStringAsFixed(1),
        },
      ).timeout(const Duration(seconds: 4));
    } catch (_) {}
  }

  String getStreamUrl(int movieId, {bool compat = false}) {
    final origin = _originFor(_gatewayIp ?? '192.168.0.10');
    final token = _deviceToken ?? '';
    final devId = _deviceId ?? '';
    final compatParam = compat ? '&compat=1' : '';
    return '$origin/mflix/mobile_api.php?action=stream&id=$movieId$compatParam&token=$token&device_id=$devId';
  }

  String getDownloadUrl(int movieId) {
    final origin = _originFor(_gatewayIp ?? '192.168.0.10');
    final token = _deviceToken ?? '';
    final devId = _deviceId ?? '';
    return '$origin/mflix/mobile_api.php?action=download&id=$movieId&token=$token&device_id=$devId';
  }

  String getPosterUrl(int movieId, {String type = 'poster'}) {
    final origin = _originFor(_gatewayIp ?? '192.168.0.10');
    final token = _deviceToken ?? '';
    final devId = _deviceId ?? '';
    return '$origin/mflix/mobile_api.php?action=thumb&id=$movieId&type=$type&format=png&token=$token&device_id=$devId';
  }
}

