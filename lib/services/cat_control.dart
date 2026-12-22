/// Common surface of a catvod host, whether it runs as a desktop child process
/// ([CatHost]) or inside the Android process via JNI ([AndroidCatHost]).
///
/// [SpiderSession] only needs these four operations: both hosts answer with a
/// source HTTP port from [loadSource], and [SpiderClient] talks to that port
/// over loopback in either case. Keeping the seam here means the desktop path
/// is untouched and Android can reuse all of SpiderSession/SpiderClient.
abstract class CatControl {
  /// Starts the host (idempotent) and returns its control port.
  Future<int> start({int controlPort = 0});

  /// Loads a source bundle directory, returning the source's HTTP port.
  Future<int> loadSource(String id, String dir);

  Future<void> unloadSource(String id);

  Future<void> stop();

  bool get isRunning;
}
