import 'dart:io';

/// Probes `127.0.0.1:$port` for a listening HTTP socket.
///
/// Used by the plugin start-up poll to tell "the host is up" from "still
/// booting". A refused connection and a 404 both answer the same question, so
/// any answer means the port is open and only a transport failure means it is
/// not.
///
/// Two bugs this closes:
///
/// * The client was closed on the success path only, so every refused
///   connection leaked one client and its socket -- 30 polls per start.
/// * Only the connect was bounded. `request.close()` waits for the response,
///   so a port that accepts the connection but never speaks HTTP (a half-up
///   emulator, or some other service on 5568) hung the poll forever instead of
///   being reported as "not up yet". The whole probe is now bounded by
///   [timeout], and `close(force: true)` in the `finally` tears down whatever
///   the timed-out attempt left behind.
///
/// [createClient] is a test seam, so the failure path can be watched.
Future<bool> probeLocalPort(
  int port, {
  HttpClient Function()? createClient,
  Duration timeout = const Duration(seconds: 3),
}) async {
  final client = (createClient ?? HttpClient.new)();
  try {
    return await _probe(client, port).timeout(timeout);
  } on Object {
    return false;
  } finally {
    // force: a timed-out response is never read, so a graceful close would
    // keep its socket alive until the body is drained.
    client.close(force: true);
  }
}

Future<bool> _probe(HttpClient client, int port) async {
  // Loopback by address, never a name lookup: this runs while the device is
  // still booting and must not depend on DNS.
  client.connectionTimeout = const Duration(seconds: 2);
  final request = await client.get(
    InternetAddress.loopbackIPv4.address,
    port,
    '/',
  );
  // 404 / 200 都算服务在监听；连接失败会抛。
  await request.close();
  return true;
}
