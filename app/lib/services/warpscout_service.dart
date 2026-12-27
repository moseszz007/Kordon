import '../vpn/box_vpn_client.dart';

/// UI-facing facade for the embedded WarpScout scanner.
class WarpScoutService {
  WarpScoutService();

  final _client = BoxVpnClient();

  Future<String?> status() => _client.warpscoutStatus();
  Future<String?> start({String? options}) =>
      _client.warpscoutStart(options: options);
  Future<String?> startSni(String snis, {String? options}) =>
      _client.warpscoutStartSni(snis, options: options);
  Future<String?> stop() => _client.warpscoutStop();
  Future<String?> config(String ip, String port, {String? options}) =>
      _client.warpscoutConfig(ip, port, options: options);
}
