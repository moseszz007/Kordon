import '../vpn/box_vpn_client.dart';

/// UI-facing facade for the embedded WarpScout scanner.
class WarpScoutService {
  WarpScoutService();

  final _client = BoxVpnClient();

  Future<String?> status() => _client.warpscoutStatus();
  Future<String?> start() => _client.warpscoutStart();
  Future<String?> startSni(String snis) => _client.warpscoutStartSni(snis);
  Future<String?> stop() => _client.warpscoutStop();
  Future<String?> config(String ip, String port) =>
      _client.warpscoutConfig(ip, port);
}
