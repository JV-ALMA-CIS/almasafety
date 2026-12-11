import 'dart:async';

/// Combines [streams] into one stream of their latest lists, concatenated.
///
/// Used for site-scoped reads: `firestore.rules` lets a Foreman or Worker
/// read records only at their own sites, and "rules are not filters", so a
/// screen issues one `siteId ==` query per site and merges them here
/// instead of one organization-wide query the rules would refuse.
///
/// Emits nothing until every stream has reported once (so a screen never
/// shows a half-loaded list), then re-emits on every change. An empty
/// [streams] emits one empty list. [keyOf] drops duplicates (the first
/// stream to carry a key wins); [compare] sorts the merged list. Errors
/// from any stream are forwarded.
Stream<List<T>> combineLatestLists<T>(
  List<Stream<List<T>>> streams, {
  Object? Function(T item)? keyOf,
  int Function(T a, T b)? compare,
}) {
  if (streams.isEmpty) return Stream.value(List<T>.unmodifiable(<T>[]));

  final latest = List<List<T>?>.filled(streams.length, null);
  final subscriptions = <StreamSubscription<List<T>>>[];
  late final StreamController<List<T>> controller;

  void emit() {
    if (latest.any((list) => list == null)) return;
    final merged = <T>[];
    final seen = <Object?>{};
    for (final list in latest) {
      for (final item in list!) {
        if (keyOf == null || seen.add(keyOf(item))) merged.add(item);
      }
    }
    if (compare != null) merged.sort(compare);
    controller.add(List<T>.unmodifiable(merged));
  }

  controller = StreamController<List<T>>(
    onListen: () {
      for (var i = 0; i < streams.length; i++) {
        subscriptions.add(
          streams[i].listen((list) {
            latest[i] = list;
            emit();
          }, onError: controller.addError),
        );
      }
    },
    onPause: () {
      for (final s in subscriptions) {
        s.pause();
      }
    },
    onResume: () {
      for (final s in subscriptions) {
        s.resume();
      }
    },
    onCancel: () => Future.wait([for (final s in subscriptions) s.cancel()]),
  );
  return controller.stream;
}

/// Newest first by a nullable timestamp; records still waiting for their
/// server timestamp (null) sort first, as Firestore's local view shows them.
int newestFirst(DateTime? a, DateTime? b) {
  if (a == null && b == null) return 0;
  if (a == null) return -1;
  if (b == null) return 1;
  return b.compareTo(a);
}
