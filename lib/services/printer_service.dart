import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/sale_record.dart';

enum PrinterConnectionMode {
  usb,
  lanBridge,
  lanDirect,
}

extension PrinterConnectionModeX on PrinterConnectionMode {
  String get apiValue {
    switch (this) {
      case PrinterConnectionMode.usb:
        return 'USB';
      case PrinterConnectionMode.lanBridge:
        return 'LAN_BRIDGE';
      case PrinterConnectionMode.lanDirect:
        return 'LAN_DIRECT';
    }
  }

  String get label {
    switch (this) {
      case PrinterConnectionMode.usb:
        return 'Cáp USB';
      case PrinterConnectionMode.lanBridge:
        return 'IP Wi-Fi (:8090)';
      case PrinterConnectionMode.lanDirect:
        return 'IP LAN (:9100)';
    }
  }

  static PrinterConnectionMode fromApi(String? raw) {
    switch ((raw ?? '').toUpperCase()) {
      case 'LAN_BRIDGE':
        return PrinterConnectionMode.lanBridge;
      case 'LAN_DIRECT':
        return PrinterConnectionMode.lanDirect;
      default:
        return PrinterConnectionMode.usb;
    }
  }
}

class PaperPreset {
  final String key;
  final String label;
  final double widthMm;
  final double heightMm;
  final double contentWMm;
  final double contentHMm;
  final double defaultLeftOffsetMm;
  final double defaultFeedMm;
  final double defaultGapMm;
  final bool isLabel;

  const PaperPreset({
    required this.key,
    required this.label,
    required this.widthMm,
    required this.heightMm,
    required this.contentWMm,
    required this.contentHMm,
    required this.defaultLeftOffsetMm,
    required this.defaultFeedMm,
    required this.defaultGapMm,
    required this.isLabel,
  });

  static const Map<String, PaperPreset> all = {
    '50x30': PaperPreset(
      key: '50x30',
      label: 'Tem 50 x 30 mm (Chuẩn Sapo trà sữa)',
      widthMm: 50,
      heightMm: 30,
      contentWMm: 44,
      contentHMm: 14,
      defaultLeftOffsetMm: 22,
      defaultFeedMm: 18,
      defaultGapMm: 2,
      isLabel: true,
    ),
    '40x30': PaperPreset(
      key: '40x30',
      label: 'Tem 40 x 30 mm (Tem nhỏ)',
      widthMm: 40,
      heightMm: 30,
      contentWMm: 34,
      contentHMm: 14,
      defaultLeftOffsetMm: 27,
      defaultFeedMm: 18,
      defaultGapMm: 2,
      isLabel: true,
    ),
    '50x40': PaperPreset(
      key: '50x40',
      label: 'Tem 50 x 40 mm (Tem lớn)',
      widthMm: 50,
      heightMm: 40,
      contentWMm: 44,
      contentHMm: 24,
      defaultLeftOffsetMm: 22,
      defaultFeedMm: 18,
      defaultGapMm: 2,
      isLabel: true,
    ),
    '35x22': PaperPreset(
      key: '35x22',
      label: 'Tem 35 x 22 mm (Tem giá/mã)',
      widthMm: 35,
      heightMm: 22,
      contentWMm: 30,
      contentHMm: 10,
      defaultLeftOffsetMm: 29,
      defaultFeedMm: 14,
      defaultGapMm: 2,
      isLabel: true,
    ),
    'K58': PaperPreset(
      key: 'K58',
      label: 'Bill cuộn 58 mm (K58 liên tục)',
      widthMm: 58,
      heightMm: 45,
      contentWMm: 54,
      contentHMm: 45,
      defaultLeftOffsetMm: 14,
      defaultFeedMm: 6,
      defaultGapMm: 0,
      isLabel: false,
    ),
    'K80': PaperPreset(
      key: 'K80',
      label: 'Bill cuộn 80 mm (K80 liên tục)',
      widthMm: 72,
      heightMm: 50,
      contentWMm: 68,
      contentHMm: 50,
      defaultLeftOffsetMm: 0,
      defaultFeedMm: 6,
      defaultGapMm: 0,
      isLabel: false,
    ),
  };

  static PaperPreset resolve(String key) => all[key] ?? all['50x30']!;
}

class PrinterHardwareSpecs {
  static const String feedDescription =
      'Quãng đường motor kéo giấy tiến thêm sau khi in xong mỗi tem để đi qua khe hở giữa 2 tem (Gap) và đưa đường rãnh xé ra đúng mép dao cắt.';

  final int dpi;
  final double headWidthMm;
  final double contentWMm;
  final double contentHMm;
  final double leftOffsetMm;
  final double feedMm;
  final bool useDefaultFeed;
  final double gapMm;
  final String maxSpeed;

  const PrinterHardwareSpecs({
    required this.dpi,
    required this.headWidthMm,
    required this.contentWMm,
    required this.contentHMm,
    required this.leftOffsetMm,
    required this.feedMm,
    this.useDefaultFeed = false,
    required this.gapMm,
    required this.maxSpeed,
  });

  int get dotsPerMm {
    final d = (dpi / 25.4).round();
    return d < 4 ? 4 : d;
  }

  Map<String, dynamic> toJson() => {
        'schemaVersion': 18,
        'dpi': dpi,
        'headWidthMm': headWidthMm,
        'contentWMm': contentWMm,
        'contentHMm': contentHMm,
        'leftOffsetMm': leftOffsetMm,
        'feedMm': feedMm,
        'useDefaultFeed': useDefaultFeed,
        'gapMm': gapMm,
        'maxSpeed': maxSpeed,
      };

  factory PrinterHardwareSpecs.fromJson(Map<String, dynamic> json) {
    return PrinterHardwareSpecs(
      dpi: (json['dpi'] as num?)?.toInt().clamp(100, 600) ?? 203,
      headWidthMm: (json['headWidthMm'] as num?)?.toDouble().clamp(20, 120) ?? 80,
      contentWMm: (json['contentWMm'] as num?)?.toDouble().clamp(15, 80) ?? 44,
      contentHMm: (json['contentHMm'] as num?)?.toDouble().clamp(10, 150) ?? 14,
      leftOffsetMm: (json['leftOffsetMm'] as num?)?.toDouble().clamp(0, 35) ?? 22,
      feedMm: (json['feedMm'] as num?)?.toDouble().clamp(0, 50) ?? 18,
      useDefaultFeed: json['useDefaultFeed'] == true,
      gapMm: (json['gapMm'] as num?)?.toDouble().clamp(0, 20) ?? 2,
      maxSpeed: (json['maxSpeed']?.toString().trim().isNotEmpty ?? false)
          ? json['maxSpeed'].toString().trim()
          : '125 - 150 mm/s',
    );
  }
}

class PaperGeometry {
  final PaperPreset preset;
  final int dpi;
  final int dotsPerMm;
  final double headWidthMm;
  final String maxSpeed;
  final double contentWMm;
  final double contentHMm;
  final double leftOffsetMm;
  final double feedMm;
  final double defaultFeedMm;
  final bool useDefaultFeed;
  final double gapMm;
  final int contentWidthDots;
  final int contentHeightDots;
  final int offsetDots;
  final int feedDots;

  const PaperGeometry({
    required this.preset,
    required this.dpi,
    required this.dotsPerMm,
    required this.headWidthMm,
    required this.maxSpeed,
    required this.contentWMm,
    required this.contentHMm,
    required this.leftOffsetMm,
    required this.feedMm,
    required this.defaultFeedMm,
    required this.useDefaultFeed,
    required this.gapMm,
    required this.contentWidthDots,
    required this.contentHeightDots,
    required this.offsetDots,
    required this.feedDots,
  });

  static int _round8(double val) {
    final rounded = (val.round() ~/ 8) * 8;
    return rounded < 8 ? 8 : rounded;
  }

  static PaperGeometry compute(
    String paperKey, {
    PrinterHardwareSpecs? customSpecs,
  }) {
    final dpi = (customSpecs?.dpi ?? 203).clamp(100, 600);
    final dotsPerMm = (dpi / 25.4).round().clamp(4, 24);
    final headWidthMm = (customSpecs?.headWidthMm ?? 80).clamp(20.0, 120.0);
    final maxSpeed = customSpecs?.maxSpeed.trim().isNotEmpty == true
        ? customSpecs!.maxSpeed.trim()
        : '125 - 150 mm/s';

    final preset = PaperPreset.resolve(paperKey);
    final contentWMm = (customSpecs?.contentWMm ?? preset.contentWMm).clamp(15.0, 80.0);
    final contentHMm = (customSpecs?.contentHMm ?? preset.contentHMm).clamp(10.0, 150.0);
    final leftOffsetMm =
        (customSpecs?.leftOffsetMm ?? preset.defaultLeftOffsetMm).clamp(0.0, 35.0);
    final gapMm = (customSpecs?.gapMm ?? preset.defaultGapMm).clamp(0.0, 20.0);

    final rawDefaultFeed = preset.isLabel
        ? (preset.heightMm - contentHMm) + gapMm
        : preset.defaultFeedMm;
    final defaultFeedMm = preset.isLabel && rawDefaultFeed < 2.0 ? 2.0 : rawDefaultFeed;

    final bool useDefaultFeed;
    final double feedMm;
    if (customSpecs == null || customSpecs.useDefaultFeed) {
      feedMm = defaultFeedMm;
      useDefaultFeed = true;
    } else {
      feedMm = customSpecs.feedMm.clamp(0.0, 50.0);
      useDefaultFeed = (feedMm - defaultFeedMm).abs() < 0.05;
    }

    final contentW = _round8(contentWMm * dotsPerMm).clamp(120, 640);
    final contentH = _round8(contentHMm * dotsPerMm).clamp(80, 1200);
    final offsetDots =
        (((leftOffsetMm * dotsPerMm).round() ~/ 8) * 8).clamp(0, 320);
    final feedDots = (feedMm * dotsPerMm).round().clamp(0, 500);

    return PaperGeometry(
      preset: preset,
      dpi: dpi,
      dotsPerMm: dotsPerMm,
      headWidthMm: headWidthMm,
      maxSpeed: maxSpeed,
      contentWMm: contentWMm,
      contentHMm: contentHMm,
      leftOffsetMm: leftOffsetMm,
      feedMm: feedMm,
      defaultFeedMm: defaultFeedMm,
      useDefaultFeed: useDefaultFeed,
      gapMm: gapMm,
      contentWidthDots: contentW,
      contentHeightDots: contentH,
      offsetDots: offsetDots,
      feedDots: feedDots,
    );
  }
}

class PrinterConfig {
  final PrinterConnectionMode connectionMode;
  final String lanIp;
  final int lanPort;
  final String command; // ESCPOS | TSPL
  final String paperSize;
  final PrinterHardwareSpecs? customSpecs;
  final bool autoPrint;

  const PrinterConfig({
    this.connectionMode = PrinterConnectionMode.lanDirect,
    this.lanIp = '192.168.1.111',
    this.lanPort = 9100,
    this.command = 'ESCPOS',
    this.paperSize = '50x30',
    this.customSpecs,
    this.autoPrint = true,
  });

  String get bridgeBaseUrl {
    if (connectionMode == PrinterConnectionMode.lanBridge &&
        lanIp.trim().isNotEmpty) {
      return 'http://${lanIp.trim()}:$lanPort';
    }
    return 'http://localhost:8090';
  }

  Uri get statusEndpoint => Uri.parse(
        '$bridgeBaseUrl/api/printer/status'
        '?mode=${connectionMode.apiValue}'
        '&lanIp=${Uri.encodeQueryComponent(lanIp.trim())}'
        '&lanPort=$lanPort',
      );

  PaperGeometry get geometry => PaperGeometry.compute(
        paperSize,
        customSpecs: customSpecs,
      );

  String get endpointDisplay {
    switch (connectionMode) {
      case PrinterConnectionMode.usb:
        return r'USB\VID_0FE6&PID_811E';
      case PrinterConnectionMode.lanBridge:
        return 'http://${lanIp.trim().isEmpty ? "192.168.1.86" : lanIp.trim()}:$lanPort';
      case PrinterConnectionMode.lanDirect:
        return 'tcp://${lanIp.trim().isEmpty ? "192.168.1.100" : lanIp.trim()}:$lanPort';
    }
  }

  PrinterConfig copyWith({
    PrinterConnectionMode? connectionMode,
    String? lanIp,
    int? lanPort,
    String? command,
    String? paperSize,
    PrinterHardwareSpecs? customSpecs,
    bool clearCustomSpecs = false,
    bool? autoPrint,
  }) {
    return PrinterConfig(
      connectionMode: connectionMode ?? this.connectionMode,
      lanIp: lanIp ?? this.lanIp,
      lanPort: lanPort ?? this.lanPort,
      command: command ?? this.command,
      paperSize: paperSize ?? this.paperSize,
      customSpecs: clearCustomSpecs ? null : (customSpecs ?? this.customSpecs),
      autoPrint: autoPrint ?? this.autoPrint,
    );
  }

  Map<String, dynamic> toJson() => {
        'connectionMode': connectionMode.apiValue,
        'lanIp': lanIp,
        'lanPort': lanPort,
        'command': command,
        'paperSize': paperSize,
        if (customSpecs != null) 'customSpecs': customSpecs!.toJson(),
        'autoPrint': autoPrint,
      };

  factory PrinterConfig.fromJson(Map<String, dynamic> json) {
    final paperKey = json['paperSize']?.toString() ?? '50x30';
    final preset = PaperPreset.resolve(paperKey);
    final mode =
        PrinterConnectionModeX.fromApi(json['connectionMode']?.toString());
    final rawPort = json['lanPort'];
    final parsedPort = rawPort is num
        ? rawPort.toInt()
        : int.tryParse(rawPort?.toString() ?? '');
    final rawSpecs = json['customSpecs'];
    return PrinterConfig(
      connectionMode: mode,
      lanIp: (json['lanIp']?.toString().trim().isNotEmpty ?? false)
          ? json['lanIp'].toString().trim()
          : (mode == PrinterConnectionMode.lanDirect
              ? '192.168.1.111'
              : '192.168.1.86'),
      lanPort: (parsedPort != null && parsedPort > 0 && parsedPort <= 65535)
          ? parsedPort
          : (mode == PrinterConnectionMode.lanDirect ? 9100 : 8090),
      command: json['command']?.toString().toUpperCase() == 'TSPL'
          ? 'TSPL'
          : 'ESCPOS',
      paperSize: preset.key,
      customSpecs: rawSpecs is Map<String, dynamic>
          ? PrinterHardwareSpecs.fromJson(rawSpecs)
          : null,
      autoPrint: json['autoPrint'] != false,
    );
  }
}

class PrinterService extends ChangeNotifier {
  static const String _storageKey = 'pos_printer_config_v3';
  static const String _lastAccountKey = 'pos_printer_last_account_v1';
  static final PrinterService instance = PrinterService();

  PrinterConfig _config = const PrinterConfig();
  String _currentAccountUsername = 'admin';
  bool _connected = false;
  String _printerModel = 'ANTECH AP3120USE';
  String _devicePath = '';
  String _lastStatus = '';
  List<String> _localLanIps = const [];

  PrinterConfig get config => _config;
  String get currentAccountUsername => _currentAccountUsername;
  bool get connected => _connected;
  String get printerModel => _printerModel;
  String get devicePath => _devicePath;
  String get lastStatus => _lastStatus;
  List<String> get localLanIps => _localLanIps;

  static String _accountStorageKey(String username) {
    final clean = username.trim().toLowerCase();
    return 'pos_printer_config_user_${clean.isEmpty ? "admin" : clean}';
  }

  Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    _currentAccountUsername =
        (prefs.getString(_lastAccountKey)?.trim().toLowerCase().isNotEmpty ??
                false)
            ? prefs.getString(_lastAccountKey)!.trim().toLowerCase()
            : 'admin';
    final raw = prefs.getString(_accountStorageKey(_currentAccountUsername)) ??
        prefs.getString(_storageKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        _config = PrinterConfig.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
      } catch (_) {}
    }
    await refreshLocalLanIps();
    notifyListeners();
  }

  List<String> _syncCandidateBaseUrls() {
    final urls = <String>[];
    void addBase(String base) {
      if (base.isNotEmpty && !urls.contains(base)) {
        urls.add(base);
      }
    }

    if (_config.connectionMode == PrinterConnectionMode.lanBridge &&
        _config.lanIp.trim().isNotEmpty) {
      addBase('http://${_config.lanIp.trim()}:${_config.lanPort}');
    }
    for (final ip in _localLanIps) {
      if (ip.trim().isNotEmpty) {
        addBase('http://${ip.trim()}:8090');
      }
    }
    addBase('http://192.168.1.86:8090');
    addBase('http://localhost:8090');
    return urls;
  }

  Future<void> loadSettingsForAccount(
    String username, {
    bool syncRemote = true,
  }) async {
    final cleanUser =
        username.trim().toLowerCase().isEmpty ? 'admin' : username.trim().toLowerCase();
    _currentAccountUsername = cleanUser;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_lastAccountKey, cleanUser);

    final acctRaw = prefs.getString(_accountStorageKey(cleanUser));
    if (acctRaw != null && acctRaw.isNotEmpty) {
      try {
        _config = PrinterConfig.fromJson(
          jsonDecode(acctRaw) as Map<String, dynamic>,
        );
        await prefs.setString(_storageKey, jsonEncode(_config.toJson()));
        notifyListeners();
      } catch (_) {}
    } else {
      _config = const PrinterConfig();
      notifyListeners();
    }

    if (!syncRemote) return;
    for (final base in _syncCandidateBaseUrls()) {
      final client = HttpClient()
        ..connectionTimeout = const Duration(milliseconds: 1500);
      try {
        final uri = Uri.parse(
          '$base/api/account/settings?username=${Uri.encodeQueryComponent(cleanUser)}',
        );
        final req = await client.getUrl(uri);
        final res = await req.close().timeout(const Duration(milliseconds: 1800));
        if (res.statusCode != 200) continue;
        final body = await res.transform(utf8.decoder).join();
        final data = jsonDecode(body) as Map<String, dynamic>;
        if (data['ok'] == true && data['printer'] is Map<String, dynamic>) {
          _config = PrinterConfig.fromJson(
            data['printer'] as Map<String, dynamic>,
          );
          final encoded = jsonEncode(_config.toJson());
          await prefs.setString(_accountStorageKey(cleanUser), encoded);
          await prefs.setString(_storageKey, encoded);
          notifyListeners();
          return;
        }
      } catch (_) {
      } finally {
        client.close(force: true);
      }
    }
  }

  Future<void> _syncConfigToServer(PrinterConfig next) async {
    final encoded = jsonEncode({
      'username': _currentAccountUsername,
      'printer': next.toJson(),
    });
    for (final base in _syncCandidateBaseUrls()) {
      final client = HttpClient()
        ..connectionTimeout = const Duration(milliseconds: 1500);
      try {
        final uri = Uri.parse('$base/api/account/settings');
        final req = await client.postUrl(uri);
        req.headers.contentType = ContentType.json;
        req.add(utf8.encode(encoded));
        final res = await req.close().timeout(const Duration(milliseconds: 1800));
        if (res.statusCode == 200) {
          return;
        }
      } catch (_) {
      } finally {
        client.close(force: true);
      }
    }
  }

  Future<void> updateConfig(PrinterConfig next) async {
    _config = next;
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(next.toJson());
    await prefs.setString(_storageKey, encoded);
    await prefs.setString(_accountStorageKey(_currentAccountUsername), encoded);
    await prefs.setString(_lastAccountKey, _currentAccountUsername);
    notifyListeners();
    unawaited(_syncConfigToServer(next));
  }

  Future<void> refreshLocalLanIps() async {
    if (kIsWeb) return;
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      final found = <String>[];
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback && !found.contains(addr.address)) {
            found.add(addr.address);
          }
        }
      }
      if (found.isNotEmpty) {
        _localLanIps = found;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<bool> checkStatus() async {
    if (_config.connectionMode == PrinterConnectionMode.lanDirect) {
      final host = _config.lanIp.trim();
      if (host.isEmpty) {
        _connected = false;
        _lastStatus = 'Chưa nhập địa chỉ IP của máy in LAN';
        notifyListeners();
        return false;
      }
      final sw = Stopwatch()..start();
      try {
        final socket = await Socket.connect(
          host,
          _config.lanPort,
          timeout: const Duration(seconds: 2),
        );
        await socket.close();
        sw.stop();
        _connected = true;
        _lastStatus =
            'Đã kết nối TCP $host:${_config.lanPort} (${sw.elapsedMilliseconds} ms)';
      } catch (e) {
        _connected = false;
        _lastStatus = 'Không kết nối được TCP $host:${_config.lanPort}: $e';
      }
      notifyListeners();
      return _connected;
    }

    final sw = Stopwatch()..start();
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 3);
    try {
      final req = await client.getUrl(_config.statusEndpoint);
      final res = await req.close().timeout(const Duration(seconds: 3));
      final body = await res.transform(utf8.decoder).join();
      final data = jsonDecode(body) as Map<String, dynamic>;
      sw.stop();
      _connected = data['connected'] == true;
      _printerModel = data['printerModel']?.toString() ?? 'ANTECH AP3120USE';
      _devicePath = data['devicePath']?.toString() ?? '';
      final serverIps = (data['localLanIps'] as List<dynamic>?)
          ?.map((e) => e.toString())
          .where((e) => e.isNotEmpty)
          .toList();
      if (serverIps != null && serverIps.isNotEmpty) {
        _localLanIps = serverIps;
      }
      if (_config.connectionMode == PrinterConnectionMode.lanBridge) {
        _lastStatus = _connected
            ? 'Đã kết nối Wi-Fi LAN (${_config.lanIp}:${_config.lanPort}) (${sw.elapsedMilliseconds} ms)'
            : 'Đã tới server Wi-Fi ${_config.lanIp}:${_config.lanPort} nhưng máy in USB tắt';
      } else {
        _lastStatus = _connected
            ? 'Đã kết nối USB trực tiếp (${sw.elapsedMilliseconds} ms)'
            : 'Không tìm thấy máy in USB trên máy chủ';
      }
    } catch (_) {
      _connected = false;
      _devicePath = '';
      _lastStatus = _config.connectionMode == PrinterConnectionMode.lanBridge
          ? 'Không kết nối được ${_config.bridgeBaseUrl}. Kiểm tra cùng Wi-Fi & port ${_config.lanPort}.'
          : 'Chưa kết nối tới print server ${_config.bridgeBaseUrl}';
    } finally {
      client.close(force: true);
    }
    notifyListeners();
    return _connected;
  }

  Future<bool> printSaleRecords(
    List<SaleRecord> records, {
    String? forceCommand,
  }) async {
    if (records.isEmpty) return false;
    final cmd = forceCommand ?? _config.command;

    if (_config.connectionMode == PrinterConnectionMode.lanDirect) {
      return _printOverTcp(records, cmd);
    }

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 4);
    try {
      final uri = Uri.parse('${_config.bridgeBaseUrl}/api/printer/print');
      final req = await client.postUrl(uri);
      req.headers.contentType = ContentType.json;
      req.add(
        utf8.encode(
          jsonEncode({
            'connectionMode': _config.connectionMode.apiValue,
            'lanIp': _config.lanIp,
            'lanPort': _config.lanPort,
            'command': cmd,
            'paperSize': _config.paperSize,
            if (_config.customSpecs != null)
              'customSpecs': _config.customSpecs!.toJson(),
            'orders': records.map((r) => r.toJson()).toList(),
          }),
        ),
      );
      final res = await req.close().timeout(const Duration(seconds: 6));
      final body = await res.transform(utf8.decoder).join();
      final data = jsonDecode(body) as Map<String, dynamic>;
      if (res.statusCode >= 400 || data['ok'] != true) {
        _lastStatus = data['error']?.toString() ?? 'HTTP ${res.statusCode}';
        notifyListeners();
        return false;
      }
      _connected = true;
      _lastStatus =
          'Đã in ${data['ticketsPrinted']} tem ${_config.paperSize} (${data['bytesWritten']} bytes)';
      notifyListeners();
      return true;
    } catch (e) {
      _lastStatus = 'Lỗi in qua ${_config.bridgeBaseUrl}: $e';
      notifyListeners();
      return false;
    } finally {
      client.close(force: true);
    }
  }

  Future<bool> feedLabel() async {
    if (_config.connectionMode == PrinterConnectionMode.lanDirect) {
      try {
        final socket = await Socket.connect(
          _config.lanIp.trim(),
          _config.lanPort,
          timeout: const Duration(seconds: 3),
        );
        final geom = _config.geometry;
        if (_config.command == 'TSPL') {
          socket.add(
            ascii.encode(
              'SIZE ${geom.preset.widthMm} mm,${geom.preset.heightMm} mm\r\n'
              'GAP ${geom.gapMm.round()} mm,0 mm\r\n'
              'FORMFEED\r\n',
            ),
          );
        } else if (geom.preset.isLabel) {
          socket.add([0x1B, 0x40, 0x1D, 0x0C]);
        } else {
          final pitchDots =
              (geom.contentHeightDots + geom.feedDots).clamp(16, 480);
          socket.add([0x1B, 0x40, 0x1B, 0x4A, pitchDots > 255 ? 255 : pitchDots]);
        }
        await socket.flush();
        await socket.close();
        _lastStatus = 'Đã đẩy 1 tem ${_config.paperSize} qua TCP LAN';
        notifyListeners();
        return true;
      } catch (e) {
        _lastStatus = 'Lỗi đẩy giấy TCP: $e';
        notifyListeners();
        return false;
      }
    }

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 3);
    try {
      final uri = Uri.parse('${_config.bridgeBaseUrl}/api/printer/feed');
      final req = await client.postUrl(uri);
      req.headers.contentType = ContentType.json;
      req.add(
        utf8.encode(
          jsonEncode({
            'connectionMode': _config.connectionMode.apiValue,
            'lanIp': _config.lanIp,
            'lanPort': _config.lanPort,
            'command': _config.command,
            'paperSize': _config.paperSize,
            if (_config.customSpecs != null)
              'customSpecs': _config.customSpecs!.toJson(),
          }),
        ),
      );
      final res = await req.close().timeout(const Duration(seconds: 4));
      final body = await res.transform(utf8.decoder).join();
      final data = jsonDecode(body) as Map<String, dynamic>;
      if (res.statusCode >= 400 || data['ok'] != true) {
        _lastStatus = data['error']?.toString() ?? 'HTTP ${res.statusCode}';
        notifyListeners();
        return false;
      }
      _lastStatus = 'Đã đẩy 1 bước giấy ${_config.paperSize}';
      notifyListeners();
      return true;
    } catch (e) {
      _lastStatus = 'Lỗi đẩy giấy: $e';
      notifyListeners();
      return false;
    } finally {
      client.close(force: true);
    }
  }

  Future<bool> testPrint({String? command}) {
    final sample = SaleRecord(
      id: 'test-print',
      createdAt: DateTime.now(),
      drinkName: 'Cà phê kem buôn mê',
      size: 'M',
      sugarLevel: '70%',
      iceLevel: 'Ít đá',
      toppings: const ['Kem Muối'],
      quantity: 1,
      totalAmount: 34000,
      customerName: 'Anh Minh',
      paymentMethod: PaymentMethod.transfer,
    );
    return printSaleRecords([sample], forceCommand: command);
  }

  Future<bool> _printOverTcp(List<SaleRecord> records, String cmd) async {
    final host = _config.lanIp.trim();
    if (host.isEmpty) {
      _lastStatus = 'Chưa nhập IP máy in mạng LAN';
      notifyListeners();
      return false;
    }
    final currencyFmt =
        NumberFormat.currency(locale: 'vi_VN', symbol: 'd', decimalDigits: 0);
    final timeFmt = DateFormat('HH:mm dd/MM');
    try {
      final socket = await Socket.connect(
        host,
        _config.lanPort,
        timeout: const Duration(seconds: 3),
      );
      final totalCups = records.length;
      for (var i = 0; i < totalCups; i++) {
        final rec = records[i];
        final pmTag = rec.isTransfer ? '[CK]' : '[TM]';
        final cust =
            rec.customerName.trim().isEmpty ? 'Khach le' : rec.customerName.trim();
        final cupSuffix = totalCups > 1 ? ' Ly ${i + 1}/$totalCups' : '';
        final header = 'CA CE  ${timeFmt.format(rec.createdAt)}$cupSuffix';
        if (cmd == 'TSPL') {
          final geom = _config.geometry;
          final tspl = 'SIZE ${geom.preset.widthMm} mm,${geom.preset.heightMm} mm\r\n'
              'GAP ${geom.gapMm.round()} mm,0 mm\r\n'
              'DIRECTION 1\r\nCLS\r\n'
              'TEXT 16,12,"2",0,1,1,"$header"\r\n'
              'TEXT 16,44,"2",0,1,1,"Khach: $cust $pmTag"\r\n'
              'TEXT 16,78,"3",0,1,1,"${rec.quantity}x ${rec.drinkName} (${rec.size})"\r\n'
              'TEXT 16,120,"2",0,1,1,"${rec.sugarLevel} - ${rec.iceLevel}"\r\n'
              'TEXT 16,164,"2",0,1,1,"TONG: ${currencyFmt.format(rec.totalAmount)}"\r\n'
              'PRINT 1,1\r\n';
          socket.add(utf8.encode(tspl));
        } else {
          final bytes = <int>[
            0x1B, 0x40, // ESC @ init
            ...utf8.encode('$header\n'),
            ...utf8.encode('--------------------------------\n'),
            ...utf8.encode('Khach: $cust $pmTag\n'),
            ...utf8.encode('${rec.quantity}x ${rec.drinkName} (${rec.size})\n'),
            ...utf8.encode('${rec.sugarLevel} / ${rec.iceLevel}\n'),
            if (rec.toppings.isNotEmpty)
              ...utf8.encode('+ ${rec.toppings.join(", ")}\n'),
            ...utf8.encode('--------------------------------\n'),
            ...utf8.encode('TONG: ${currencyFmt.format(rec.totalAmount)}\n'),
            if (PaperPreset.resolve(_config.paperSize).isLabel) ...[
              0x1D,
              0x0C,
            ] else ...[
              0x1B,
              0x4A,
              56,
            ],
          ];
          socket.add(bytes);
        }
      }
      await socket.flush();
      await socket.close();
      _connected = true;
      _lastStatus = 'Đã gửi ${records.length} tem qua TCP $host:${_config.lanPort}';
      notifyListeners();
      return true;
    } catch (e) {
      _connected = false;
      _lastStatus = 'Lỗi gửi TCP $host:${_config.lanPort}: $e';
      notifyListeners();
      return false;
    }
  }
}
