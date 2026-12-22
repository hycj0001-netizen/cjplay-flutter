/// Resolves the address of a catvod (猫源) source's own config panel.
///
/// The original 猫源 serves its management panel at `GET /website` on the
/// fastify server (the panel route group is registered with prefix `/website`;
/// the bare `/` is a 404). The扫码/Cookie login controls live inside that
/// page. The app never implements a cloud OAuth flow itself: it just opens the
/// source's panel. This file owns the only two decisions needed to do that
/// honestly -- which address is the panel, and what to say when there is no
/// running source to open.
library;

/// A panel address, or the honest reason why there is none.
class CatPanelTarget {
  const CatPanelTarget(this.uri, {this.reason});

  final Uri? uri;
  final String? reason;

  bool get ok => uri != null;
}

/// Builds the loopback panel URL for a running source port.
///
/// Returns null rather than a blank page for a missing/invalid port: opening
/// `about:blank` would look like a working panel while showing nothing.
Uri? catPanelUri(int? port) {
  if (port == null || port <= 0 || port > 65535) return null;
  // The panel group is registered under /website, so the bare root is a 404.
  return Uri.parse('http://127.0.0.1:$port/website');
}

/// Finds an already-running panel, or boots the current source once to get it.
///
/// Dependencies are passed in as narrow callbacks so this can be tested
/// without a Node runtime, a bundle download or an [AppStore].
Future<CatPanelTarget> resolveCatPanelTarget({
  required int? Function() sourcePort,
  String? Function()? loadedId,
  required String? sourceId,
  required String? subscriptionUrl,
  required Future<bool> Function(String id, String md5Url) ensureLoaded,
  String? Function()? failureMessage,
}) async {
  final running = catPanelUri(sourcePort());
  // The runtime holds one source at a time. Reuse the running panel only when
  // it belongs to the source the user actually picked, otherwise boot the
  // chosen subscription so the browser lands on that source's own panel.
  final current = loadedId?.call();
  if (running != null && (current == null || current == sourceId)) {
    return CatPanelTarget(running);
  }

  final id = sourceId;
  final url = subscriptionUrl;
  if (id == null || id.isEmpty || url == null || url.isEmpty) {
    return const CatPanelTarget(
      null,
      reason: '当前没有已加载的猫源，也没有可启动的猫源订阅；'
        '请先添加一个猫源，再打开它的配置网页。',
    );
  }

  final ok = await ensureLoaded(id, url);
  if (!ok) {
    return CatPanelTarget(
      null,
      reason: failureMessage?.call() ?? '猫源启动失败，请检查网络后重试',
    );
  }

  final booted = catPanelUri(sourcePort());
  if (booted == null) {
    return const CatPanelTarget(
      null,
      reason: '猫源已启动，但没有返回可用的配置网页地址。',
    );
  }
  return CatPanelTarget(booted);
}
