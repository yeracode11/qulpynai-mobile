import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// Banner videos kept on the phone, so a banner plays from a file instead of
/// streaming from the server every time it comes on screen.
///
/// Streaming a big video over mobile internet stalls and stutters, and every
/// swipe used to download it again. Now each video is downloaded once (in the
/// background, while the banner shows its picture or colour) and later plays
/// straight from disk. The server signs its links anew on every load, so a
/// video is known by its address without the query (the S3 signature).
/// Videos are downloaded one at a time, in the order asked for: two at once
/// would share the connection and the first banner would wait for both.
/// Videos not shown for [maxUnused] are deleted.
abstract final class BannerVideoCache {
  static const maxUnused = Duration(days: 14);

  /// A download with no data for this long is given up, so it doesn't hold
  /// up the videos after it.
  static const stallTimeout = Duration(seconds: 30);

  /// Ends when the last download asked for does.
  static Future<void> _lastDownload = Future.value();

  static final _pending = <String, Future<File?>>{};
  static Future<Directory?>? _dir;

  /// Keeps the videos in [dir] instead of the app's cache folder.
  @visibleForTesting
  static set directory(Directory dir) => _dir = Future.value(dir);

  /// The video when it is already on the phone, else null; never downloads.
  static Future<File?> cached(Uri url) async {
    try {
      final file = await _place(url, _key(url));
      return file != null && _complete(file) ? file : null;
    } on Object {
      return null;
    }
  }

  /// The video as a local file, downloading it first if needed; null when it
  /// can't be stored (no disk, no network, tests), then stream it instead.
  static Future<File?> file(Uri url) {
    final key = _key(url);
    return _pending[key] ??= _fetch(url, key).whenComplete(() {
      // A failed download may work next time; a finished one is on disk.
      _pending.remove(key);
    });
  }

  /// Address without query and fragment, so a re-signed link is the same video.
  static String _key(Uri url) => '${url.scheme}://${url.authority}${url.path}';

  /// Where the video is kept; null when the phone has no place for it.
  static Future<File?> _place(Uri url, String key) async {
    final dir = await (_dir ??= _open());
    return dir == null ? null : File('${dir.path}/${_hash(key)}${_ext(url.path)}');
  }

  static bool _complete(File file) => file.existsSync() && file.lengthSync() > 0;

  static Future<File?> _fetch(Uri url, String key) async {
    try {
      final file = await _place(url, key);
      if (file == null) return null;
      if (_complete(file)) {
        // Mark as used, so pruning keeps it.
        unawaited(file.setLastModified(DateTime.now()).then((_) {}, onError: (_) {}));
        return file;
      }
      final download = _lastDownload.then((_) => _download(url, file));
      _lastDownload = download.then((_) {}, onError: (_) {});
      return await download;
    } on Object {
      return null;
    }
  }

  static Future<File?> _download(Uri url, File file) async {
    final part = File('${file.path}.part');
    final client = http.Client();
    try {
      final response = await client.send(http.Request('GET', url)).timeout(stallTimeout);
      if (response.statusCode != 200) return null;
      final sink = part.openWrite();
      try {
        await response.stream.timeout(stallTimeout).pipe(sink);
      } on Object {
        await sink.close().then((_) {}, onError: (_) {});
        rethrow;
      }
      final length = response.contentLength;
      if (length != null && part.lengthSync() != length) {
        part.deleteSync();
        return null;
      }
      return part.renameSync(file.path);
    } finally {
      client.close();
    }
  }

  static Future<Directory?> _open() async {
    try {
      final base = await getApplicationCacheDirectory();
      final dir = Directory('${base.path}/banner_videos');
      dir.createSync(recursive: true);
      unawaited(_prune(dir));
      return dir;
    } on Object {
      return null;
    }
  }

  static Future<void> _prune(Directory dir) async {
    try {
      final now = DateTime.now();
      await for (final entry in dir.list()) {
        if (entry is! File) continue;
        final stale = now.difference(entry.lastModifiedSync()) > maxUnused;
        // A .part left by a download cut off when the app was closed.
        final orphan = entry.path.endsWith('.part') && now.difference(entry.lastModifiedSync()) > const Duration(hours: 1);
        if (stale || orphan) entry.deleteSync();
      }
    } on Object {
      // Pruning is housekeeping; never let it break a banner.
    }
  }

  static String _ext(String path) {
    final dot = path.lastIndexOf('.');
    final ext = dot < 0 ? '' : path.substring(dot).toLowerCase();
    return const {'.mp4', '.mov', '.m4v'}.contains(ext) ? ext : '.mp4';
  }

  /// FNV-1a, 64-bit: a short stable file name for an address.
  static String _hash(String s) {
    var h = 0xcbf29ce484222325;
    for (final c in s.codeUnits) {
      h ^= c;
      h = (h * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
    }
    return h.toUnsigned(64).toRadixString(16);
  }
}
