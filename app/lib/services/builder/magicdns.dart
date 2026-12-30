/// MagicDNS: resolves a fixed list of service domains through a user-editable
/// DNS server (default https://dns.magicdns.ru/dns-query).
///
/// The domain list ships with the app ([kMagicDnsDomains]); only the DNS URL
/// is configurable in Settings. The server object is built in the sing-box
/// DNS server format for the URL scheme: https (DoH), tls (DoT), quic (DoQ),
/// udp or tcp.
library;

import 'magicdns_domains.dart';

export 'magicdns_domains.dart' show kMagicDnsDomains;

const String kMagicDnsTag = 'magicdns';
const String kMagicDnsDefaultUrl = 'https://dns.magicdns.ru/dns-query';

/// Builds a sing-box `dns.servers[]` object for [rawUrl], or null when the URL
/// is malformed.
Map<String, dynamic>? magicDnsServerForUrl(String? rawUrl) {
  var raw = (rawUrl ?? '').trim();
  if (raw.isEmpty) raw = kMagicDnsDefaultUrl;
  if (!raw.contains('://')) raw = 'https://$raw';
  final uri = Uri.tryParse(raw);
  if (uri == null || uri.host.isEmpty) return null;
  final scheme = uri.scheme.toLowerCase();
  var port = uri.hasPort ? uri.port : 0;
  final host = uri.host;
  final tls = <String, dynamic>{'enabled': true, 'server_name': host};
  final server = <String, dynamic>{'tag': kMagicDnsTag, 'server': host};
  switch (scheme) {
    case 'https':
      if (port == 0) port = 443;
      final path = uri.path.isEmpty ? '/dns-query' : uri.path;
      server['type'] = 'https';
      server['server_port'] = port;
      server['path'] = path;
      server['tls'] = tls;
    case 'tls':
      if (port == 0) port = 853;
      server['type'] = 'tls';
      server['server_port'] = port;
      server['tls'] = tls;
    case 'quic':
      if (port == 0) port = 853;
      server['type'] = 'quic';
      server['server_port'] = port;
      server['tls'] = tls;
    case 'udp':
    case 'tcp':
      if (port == 0) port = 53;
      server['type'] = scheme;
      server['server_port'] = port;
    default:
      return null;
  }
  return server;
}

/// Injects (or replaces) the `magicdns` server and the `domain_suffix` rule
/// for [kMagicDnsDomains] into the built sing-box config map.
///
/// [rawUrl] empty or invalid falls back to [kMagicDnsDefaultUrl].
void applyMagicDns(Map<String, dynamic> config, String? rawUrl) {
  final server = magicDnsServerForUrl(rawUrl) ??
      magicDnsServerForUrl(kMagicDnsDefaultUrl);
  if (server == null) return;

  final outbounds = config['outbounds'];
  if (outbounds is List &&
      outbounds.any((o) => o is Map && o['tag'] == 'direct-out')) {
    server['detour'] = 'direct-out';
  }

  final dnsRaw = config['dns'];
  final dns = dnsRaw is Map
      ? Map<String, dynamic>.from(dnsRaw)
      : <String, dynamic>{};

  final serversRaw = dns['servers'];
  final servers = serversRaw is List
      ? List<dynamic>.from(serversRaw)
      : <dynamic>[];
  servers.removeWhere((s) => s is Map && s['tag'] == kMagicDnsTag);
  servers.add(server);
  dns['servers'] = servers;

  final rulesRaw = dns['rules'];
  final rules =
      rulesRaw is List ? List<dynamic>.from(rulesRaw) : <dynamic>[];
  rules.removeWhere((r) => r is Map && r['server'] == kMagicDnsTag);
  rules.insert(0, <String, dynamic>{
    'domain_suffix': kMagicDnsDomains,
    'server': kMagicDnsTag,
  });
  dns['rules'] = rules;

  config['dns'] = dns;
}
