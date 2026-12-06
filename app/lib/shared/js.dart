// JavaScript number and sort behaviour, so the Dart copies of shared/src give the same answers as the
// TypeScript ones (Math.round rounds halves up, Array.prototype.sort is stable).

/// Math.round: halves go up (−2.5 → −2), unlike Dart's round (−2.5 → −3).
int jsRound(num x) => (x + 0.5).floor();

/// Stable sort (merge sort), like Array.prototype.sort. Sorts in place and returns the list.
List<T> sortStable<T>(List<T> list, int Function(T a, T b) compare) {
  if (list.length < 2) return list;
  final tmp = List<T>.of(list);
  void merge(int lo, int mid, int hi) {
    var i = lo, j = mid, k = lo;
    while (i < mid && j < hi) {
      list[k++] = compare(tmp[j], tmp[i]) < 0 ? tmp[j++] : tmp[i++];
    }
    while (i < mid) {
      list[k++] = tmp[i++];
    }
    while (j < hi) {
      list[k++] = tmp[j++];
    }
  }

  for (var width = 1; width < list.length; width *= 2) {
    for (var i = 0; i < list.length; i++) {
      tmp[i] = list[i];
    }
    for (var lo = 0; lo < list.length; lo += 2 * width) {
      final mid = lo + width < list.length ? lo + width : list.length;
      final hi = lo + 2 * width < list.length ? lo + 2 * width : list.length;
      if (mid < hi) merge(lo, mid, hi);
    }
  }
  return list;
}

/// Plain JSON for a map whose keys keep insertion order (Map in TS becomes an object on the wire).
Map<String, Object?> plainMap<V>(Map<String, V> m) => {for (final e in m.entries) e.key: e.value};
