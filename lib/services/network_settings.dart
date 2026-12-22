import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

import '../models/models.dart';

/// The two settings that shape outbound HTTP during page/config browsing.
///
/// Kept as a small process-wide snapshot rather than passing [AppStore] into
/// every downloader: the callers here are plain services (config fetch, bundle
/// download, widget repo, player headers), none of which owns a widget tree.
/// `LcbApp` refreshes the snapshot from the store on load and whenever the two
/// settings change, so toggling them takes effect without a restart.
class NetworkSettings {
  NetworkSettings._();

  static bool inheritSystemProxy = false;

  static String browserUA = '';

  static void apply(AppSettings settings) {
    inheritSystemProxy = settings.inheritSystemProxy;
    browserUA = settings.browserUA;
  }

  /// Dart's `HttpClient` uses the environment proxy *by default*; turning the
  /// setting off therefore has to explicitly set `findProxy = null`, otherwise
  /// the checkbox would never change anything.
  static HttpClient createHttpClient({
    Duration? connectionTimeout,
    Map<String, String>? proxyEnvironment,
  }) {
    final client = HttpClient();
    if (connectionTimeout != null) client.connectionTimeout = connectionTimeout;
    client.findProxy = inheritSystemProxy
        ? (url) => HttpClient.findProxyFromEnvironment(
            url,
            environment: proxyEnvironment,
          )
        : null;
    return client;
  }

  /// The mature HTTP client used by the update check/download path.
  ///
  /// Dio's default native adapter creates a plain `HttpClient`, which would
  /// consult the environment proxy even when the user turned 继承系统代理 off.
  /// Supplying [createHttpClient] as the adapter factory keeps the same proxy
  /// and timeout policy as the rest of the app.
  static Dio createDio({
    Duration? connectTimeout,
    Duration? receiveTimeout,
    Duration? sendTimeout,
  }) {
    final dio = Dio(
      BaseOptions(
        connectTimeout: connectTimeout,
        receiveTimeout: receiveTimeout,
        sendTimeout: sendTimeout,
      ),
    );
    dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () =>
          createHttpClient(connectionTimeout: connectTimeout),
    );
    return dio;
  }

  /// Falls back to the caller's platform-matching default when the user has
  /// not entered a custom UA.
  static String userAgent(String fallback) {
    final custom = browserUA.trim();
    return custom.isEmpty ? fallback : custom;
  }
}
