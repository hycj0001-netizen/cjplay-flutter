import 'dart:async';

import '../models/models.dart';
import 'source_catalogue.dart';
import 'source_host.dart';
import 'spider_client.dart';
import 'tvbox_source.dart';

/// Why a TVBox source produced no rails, in the user's words.
///
/// The blanket 「这个源这次没答上来」 covered two different problems: the 8s
/// budget expired (the source is slow or blocked -- retrying later or another
/// network helps) and the compat host refused or dropped the call (the
/// environment itself needs a look). Naming which one it was is the whole
/// point of the failure branch, so the reason is carried through instead of
/// being folded back into one sentence.
String tvboxHomeFailure(
  Object? error, {
  String siteName = '',
  Duration budget = TvBoxCatalogue.pageTimeout,
}) {
  final reason = switch (error) {
    TimeoutException() => '在 ${_budgetText(budget)}内没有响应',
    SourceHostException(:final message) => message,
    // An unparsed body, a crashed spider and a null answer stay unnamed: the
    // text would be noise, and 「没答上来」 is already accurate for them.
    _ => null,
  };
  if (reason == null) return '这个源这次没答上来';
  return siteName.isEmpty ? reason : '$siteName $reason';
}

String _budgetText(Duration budget) => budget.inSeconds >= 1
    ? '${budget.inSeconds} 秒'
    : '${budget.inMilliseconds} 毫秒';

/// Turns a TVBox source into the rails the home page draws.
///
/// The original asks the spider for its categories once, then fetches a
/// category only when the user opens it. Our home has no tabs, so it shows
/// rails from several categories at once -- but fetching all of them up front
/// made the first paint wait for every category in one serial worker. This
/// class keeps the category list and a cursor: [load] takes the first few, and
/// [loadMore] takes the next batch when the page scrolls to the bottom. One
/// instance belongs to one source+site; the store keeps it so [loadMore]
/// continues where [load] left off.
///
/// Calls are timed one by one from when they are actually sent: a serial host
/// (the Node `.js` site host, the TVBox compat guest) answers in FIFO order,
/// so sending five categories at once used to make the last ones expire while
/// still queued behind the first ones, silently dropping their rails. Serial
/// hosts now get one call at a time, and every settled category is reported
/// through `onProgress` so the page can paint the early rails instead of
/// waiting for the slowest one.
class TvBoxCatalogue {
  TvBoxCatalogue(this.source, {this.siteName = ''});

  final TvBoxSource source;

  /// The site the rails came from, printed when there are none, so the page can
  /// say 「某某」的分类下没片单 instead of blaming the app.
  final String siteName;

  /// Rails shown, matching [SourceCatalogue.maxSections].
  static const maxSections = 20;

  /// Titles per rail, matching [SourceCatalogue.maxItemsPerSection].
  static const maxItemsPerSection = 24;

  /// Categories fetched for the first paint. Enough to fill a phone screen and
  /// give the hero carousel titles, without making the user wait for all of
  /// them the way the old up-front fan-out did.
  static const firstBatch = 5;

  /// Categories appended each time the page reaches the bottom.
  static const nextBatch = 4;

  /// A one-shot `home` call that stalls must not hold the front page.
  static const pageTimeout = Duration(seconds: 8);

  /// A category page is richer than the category list and the source parses
  /// it itself; on a slow network or a compat guest one call can take several
  /// seconds. Earlier rails are already on screen, so give each call room to
  /// finish instead of turning a slow answer into a missing rail.
  ///
  /// Hosts with a native bridge budget of their own override
  /// [SourceHost.categoryCallTimeout]; this is the default for the rest.
  static const categoryTimeout = Duration(seconds: 15);

  /// Upper bound for one serial batch. A serial host finishes calls in order,
  /// so a stalled source would otherwise hold the batch open for one timeout
  /// per category. When this expires the categories not yet sent are left for
  /// the next [loadMore], and the rails already fetched stay on screen.
  static const serialBatchBudget = Duration(seconds: 30);

  /// How many times one category is attempted before it is left out: the
  /// first pass plus one retry, so a transient timeout does not punch a hole
  /// in the home page.
  static const maxAttempts = 2;

  /// One category and what came back for it.
  final List<_CategorySlot> _slots = [];
  bool _hasSlots = false;
  int _cursor = 0;

  /// First error behind the categories of the batch the current [load] is
  /// running: keeps 「没答上来」 from masquerading as 「分类下没有片单」 when
  /// the calls actually died (host refused, budget expired).
  Object? _pageFailure;

  /// Bumped for every batch and by [cancel]. Work from an older generation
  /// stops dispatching further calls, so a source/site switch cannot leave a
  /// trail of queued requests on a serial host.
  int _generation = 0;

  /// True when the last batch timed out or ran out of [serialBatchBudget].
  bool _stalled = false;

  /// True when [loadMore] still has categories left to fetch.
  bool get hasMore => _hasSlots && _cursor < _slots.length;

  /// Whether the last batch stalled on the source rather than finishing its
  /// work: the page should not keep auto-pulling more batches into a hang.
  bool get lastBatchStalled => _stalled;

  /// Abandons whatever this feed is still fetching. The store calls this when
  /// it replaces the feed for a new source or site.
  void cancel() {
    _generation++;
  }

  /// First page: ask the source for its categories once, then fetch only the
  /// first [count] of them. [onProgress] receives every rail settled so far,
  /// in category order, as each category finishes.
  Future<CatalogueFeed> load({
    int count = firstBatch,
    void Function(List<HomeSection> sections)? onProgress,
    Duration? batchBudget,
  }) async {
    final generation = ++_generation;
    // "No answer" and "answered with no categories" are different. A config
    // panel source (and any source whose category list is temporarily empty)
    // legitimately answers `class: []`; treating that as a failed refresh made
    // the home page flash 「这次没答上来 / 重试」 on every revisit even though
    // nothing was broken. Only a null answer or a host error is a failure.
    Object? failure;
    final home = await _guard<SpiderHome?>(
      () => source.homeFull(),
      null,
      onError: (error) => failure = error,
    );
    if (generation != _generation) {
      return CatalogueFeed(sections: const [], siteName: siteName);
    }
    if (home == null) {
      return CatalogueFeed.failure(
        tvboxHomeFailure(failure, siteName: siteName),
        siteName: siteName,
      );
    }
    final classes = home.classes;
    if (classes.isEmpty) {
      _slots.clear();
      _hasSlots = true;
      _cursor = 0;
      return CatalogueFeed(
        sections: const [],
        siteName: siteName,
        note: '这个源没有返回分类',
      );
    }
    final picked = classes.take(maxSections).toList(growable: false);
    _slots
      ..clear()
      ..addAll([
        for (var i = 0; i < picked.length; i++) _CategorySlot(i, picked[i]),
      ]);
    _hasSlots = true;
    _cursor = 0;
    final feed = await _takeNext(
      count,
      generation: generation,
      onProgress: onProgress,
      batchBudget: batchBudget,
    );
    if (generation != _generation) {
      return CatalogueFeed(sections: const [], siteName: siteName);
    }
    // An empty first batch is a real answer worth naming: without it the page
    // just looks blank and the user cannot tell the source from the app. When
    // the calls died rather than answered, say that instead -- 「分类下暂时没有
    // 片单」 would send the user looking for content that was never fetched.
    if (feed.sections.isEmpty) {
      final failed = _pageFailure;
      return CatalogueFeed(
        sections: const [],
        siteName: siteName,
        error: failed != null
            ? tvboxHomeFailure(
                failed,
                siteName: siteName,
                budget: source.host.categoryCallTimeout,
              )
            : '$siteName 的前 ${_slots.length} 个分类下暂时没有片单',
      );
    }
    return feed;
  }

  /// Append the next batch of categories. Returns only the newly fetched rails
  /// so the caller can append them; null means everything has been loaded.
  Future<CatalogueFeed?> loadMore({
    int count = nextBatch,
    void Function(List<HomeSection> sections)? onProgress,
    Duration? batchBudget,
  }) async {
    if (!hasMore) return null;
    return _takeNext(
      count,
      onProgress: onProgress,
      batchBudget: batchBudget,
    );
  }

  Future<CatalogueFeed> _takeNext(
    int count, {
    int? generation,
    void Function(List<HomeSection> sections)? onProgress,
    Duration? batchBudget,
  }) async {
    final gen = generation ?? ++_generation;
    final slots = List<_CategorySlot>.of(_slots);
    final work = <_CategorySlot>[];
    while (work.length < count && _cursor < _slots.length) {
      work.add(_slots[_cursor++]);
    }
    final before = <_CategorySlot>{
      for (final slot in slots)
        if (slot.section != null) slot,
    };
    _pageFailure = null;
    _stalled = false;
    final serial = source.host.serializesCalls;
    final budget = batchBudget ?? (serial ? serialBatchBudget : null);
    final deadline = budget == null ? null : DateTime.now().add(budget);
    var pending = work;
    while (pending.isNotEmpty && gen == _generation) {
      final retry = <_CategorySlot>[];
      if (serial) {
        for (final slot in pending) {
          if (gen != _generation) break;
          if (deadline != null && !DateTime.now().isBefore(deadline)) {
            // Leave categories not yet sent for the next loadMore. A slot
            // with attempts already made is a retry, not part of the cursor.
            if (slot.attempts == 0) {
              _cursor = slot.index;
              _stalled = true;
            }
            break;
          }
          final ok = await _fetchSlot(slot, gen);
          if (!ok && slot.attempts < maxAttempts && !slot.timedOut) {
            retry.add(slot);
          }
          if (gen == _generation) onProgress?.call(_sectionsOf(slots));
        }
      } else {
        await Future.wait([
          for (final slot in pending)
            _fetchSlot(slot, gen).then((ok) {
              if (!ok && slot.attempts < maxAttempts && !slot.timedOut) {
                retry.add(slot);
              }
              if (gen == _generation) onProgress?.call(_sectionsOf(slots));
            }),
        ]);
        retry.sort((a, b) => a.index.compareTo(b.index));
      }
      pending = retry;
    }

    final added = <HomeSection>[
      for (final slot in slots)
        if (slot.section != null && !before.contains(slot)) slot.section!,
    ];
    return CatalogueFeed(sections: added, siteName: siteName);
  }

  Future<bool> _fetchSlot(_CategorySlot slot, int gen) async {
    slot.attempts++;
    try {
      final page = await source
          .category(slot.category.typeId)
          .timeout(source.host.categoryCallTimeout);
      if (gen != _generation) return false;
      final items = page.items
          .take(maxItemsPerSection)
          .toList(growable: false);
      if (items.isNotEmpty) {
        slot.section = HomeSection(
          title: slot.category.name,
          items: items,
          typeId: slot.category.typeId,
        );
      }
      return true;
    } on Object catch (error) {
      if (gen != _generation) return false;
      // A timed-out category is not retried: it already held the batch for
      // its whole budget, and on a serial host the next attempt would make
      // the following categories wait behind it again.
      slot.timedOut = _isTimeout(error);
      if (slot.timedOut) _stalled = true;
      _pageFailure ??= error;
      return false;
    }
  }

  /// Bridge timeouts arrive as [SourceHostException] with the native host's
  /// wording (`jar 宿主处理超时（30s）`, `源没有在 25 秒内回应`), while Dart's
  /// own budget expires as a [TimeoutException].
  static bool _isTimeout(Object error) =>
      error is TimeoutException ||
      (error is SourceHostException &&
          (error.message.contains('超时') || error.message.contains('秒内没有回应')));

  List<HomeSection> _sectionsOf(List<_CategorySlot> slots) => [
    for (final slot in slots)
      if (slot.section != null) slot.section!,
  ];

  /// Runs [body], keeping "it said nothing" apart from "it said nothing yet".
  /// [onError] is how the caller still learns what went wrong, so the page can
  /// name the failure instead of assuming the source had nothing to show.
  Future<T> _guard<T>(
    Future<T> Function() body,
    T fallback, {
    void Function(Object error)? onError,
  }) async {
    try {
      return await body().timeout(pageTimeout);
    } on Object catch (error) {
      onError?.call(error);
      return fallback;
    }
  }
}

/// One category's place in the batch, and the rail it answered with.
class _CategorySlot {
  _CategorySlot(this.index, this.category);

  final int index;
  final SpiderClass category;
  int attempts = 0;
  bool timedOut = false;
  HomeSection? section;
}
