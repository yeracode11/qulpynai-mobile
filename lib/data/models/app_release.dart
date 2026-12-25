/// The app version now in the store, as set in the site admin.
class AppRelease {
  const AppRelease({required this.version, required this.storeUrl});

  final String version;

  /// The app's page in the App Store or Google Play.
  final Uri storeUrl;
}

/// Whether version [candidate] ("1.10.0") is newer than [installed]
/// ("1.9"). Missing parts count as zero; an unreadable version is never newer.
bool isNewerVersion(String candidate, String installed) {
  final a = _parts(candidate);
  final b = _parts(installed);
  if (a == null || b == null) return false;
  for (var i = 0; i < a.length || i < b.length; i++) {
    final diff = (i < a.length ? a[i] : 0) - (i < b.length ? b[i] : 0);
    if (diff != 0) return diff > 0;
  }
  return false;
}

List<int>? _parts(String version) {
  // "1.0.2+7" and "1.0.2-beta" are both 1.0.2 here.
  final parts = [for (final p in version.trim().split(RegExp('[+-]')).first.split('.')) int.tryParse(p)];
  return parts.contains(null) ? null : parts.cast<int>();
}
