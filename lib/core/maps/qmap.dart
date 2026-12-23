import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yandex_mapkit/yandex_mapkit.dart' as ym;

import '../../data/models/models.dart';
import '../theme/app_colors.dart';
import '../utils/l10n.dart';

/// Whether the real Yandex map can be shown: a phone build with a MapKit key.
///
/// The key is read natively (android/local.properties, ios/Flutter/Secrets.xcconfig).
/// Without it, on the web preview and in tests, screens draw their placeholder map.
final mapKitReadyProvider = FutureProvider<bool>((ref) async {
  if (kIsWeb) return false;
  if (defaultTargetPlatform != TargetPlatform.android && defaultTargetPlatform != TargetPlatform.iOS) return false;
  try {
    return await const MethodChannel('kz.qulpynai/maps').invokeMethod<bool>('hasKey') ?? false;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  }
});

/// A store or other point of interest drawn as a round pin.
class QMapPin {
  const QMapPin({required this.id, required this.point, this.active = true, this.selected = false, this.onTap});

  final String id;
  final GeoPoint point;

  /// Red when active, grey otherwise (e.g. a closed store).
  final bool active;

  /// Drawn larger and on top, for the store picked in the list.
  final bool selected;
  final VoidCallback? onTap;
}

/// Lets a screen move the camera of a [QMap].
class QMapController {
  ym.YandexMapController? _map;

  /// Whether a real map is attached.
  bool get isLive => _map != null;

  Future<void> moveTo(GeoPoint p, {double zoom = 15}) async {
    await _map?.moveCamera(
      ym.CameraUpdate.newCameraPosition(ym.CameraPosition(target: _pt(p), zoom: zoom)),
      animation: const ym.MapAnimation(duration: .6),
    );
  }

  /// Zooms in (+1) or out (-1) around the current centre.
  Future<void> zoomBy(double delta) async {
    final map = _map;
    if (map == null) return;
    final now = await map.getCameraPosition();
    await map.moveCamera(
      ym.CameraUpdate.newCameraPosition(ym.CameraPosition(target: now.target, zoom: (now.zoom + delta).clamp(3, 20))),
      animation: const ym.MapAnimation(duration: .25),
    );
  }

  /// Shows the blue "you are here" dot. Needs location permission first.
  Future<void> showUser() async => _map?.toggleUserLayer(visible: true, autoZoomEnabled: false);
}

/// "+" and "−" buttons for a live [QMap]; nothing when the map is a placeholder.
class QMapZoomButtons extends ConsumerWidget {
  const QMapZoomButtons({super.key, required this.controller});

  final QMapController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(mapKitReadyProvider).value != true) return const SizedBox.shrink();
    final l10n = context.l10n;
    return Material(
      color: AppColors.white,
      elevation: 4,
      shadowColor: const Color(0x401F1A17),
      borderRadius: BorderRadius.circular(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: l10n.zoomIn,
            icon: const Icon(Icons.add_rounded, color: AppColors.ink),
            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            onPressed: () => controller.zoomBy(1),
          ),
          const SizedBox(width: 28, child: Divider(height: 1, color: AppColors.line)),
          IconButton(
            tooltip: l10n.zoomOut,
            icon: const Icon(Icons.remove_rounded, color: AppColors.ink),
            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            onPressed: () => controller.zoomBy(-1),
          ),
        ],
      ),
    );
  }
}

ym.Point _pt(GeoPoint p) => ym.Point(latitude: p.lat, longitude: p.lng);

/// Yandex map with delivery zones and pins.
///
/// Shows [fallback] instead when MapKit isn't available (see [mapKitReadyProvider]),
/// and a plain map-coloured surface while the native view is being created.
class QMap extends ConsumerStatefulWidget {
  const QMap({
    super.key,
    required this.center,
    required this.fallback,
    this.zoom = 13,
    this.zones = const [],
    this.pins = const [],
    this.controller,
    this.onCameraMove,
    this.onCameraIdle,
  });

  final GeoPoint center;
  final double zoom;
  final List<DeliveryZone> zones;
  final List<QMapPin> pins;
  final QMapController? controller;
  final Widget fallback;

  /// Called once when the camera starts moving after being still.
  final VoidCallback? onCameraMove;

  /// Called with the camera's centre when it stops; `byUser` is true when
  /// the customer moved the map by hand (false for the start position and
  /// for [QMapController.moveTo]).
  final void Function(GeoPoint center, bool byUser)? onCameraIdle;

  @override
  ConsumerState<QMap> createState() => _QMapState();
}

class _QMapState extends ConsumerState<QMap> {
  /// Camera events before the first positioning are the map's default world
  /// view, not the customer moving it, so they're ignored.
  bool _ready = false;

  /// A finger moved the camera since it last stopped.
  bool _byGesture = false;
  bool _moving = false;

  /// Whether the native map view exists. It is only created while the map
  /// is on screen and its page has finished sliding in, and dropped when
  /// the page is hidden (another tab, a page on top). A MapKit view created
  /// under another page, e.g. the stores tab opened from checkout, or kept
  /// while hidden, comes back black.
  bool _live = false;

  /// New native view each time the map comes back on screen.
  int _generation = 0;

  ModalRoute<Object?>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != _route) {
      _route?.animation?.removeStatusListener(_onRouteAnimation);
      _route?.secondaryAnimation?.removeStatusListener(_onRouteAnimation);
      _route = route
        ?..animation?.addStatusListener(_onRouteAnimation)
        ..secondaryAnimation?.addStatusListener(_onRouteAnimation);
    }
    _sync();
  }

  @override
  void dispose() {
    _showTimer?.cancel();
    _route?.animation?.removeStatusListener(_onRouteAnimation);
    _route?.secondaryAnimation?.removeStatusListener(_onRouteAnimation);
    if (_live) widget.controller?._map = null;
    super.dispose();
  }

  void _onRouteAnimation(AnimationStatus _) => _sync();

  /// On screen: tab visible, page fully in, nothing covering it.
  bool get _onScreen {
    if (!TickerMode.valuesOf(context).enabled) return false;
    final route = _route;
    if (route == null) return true;
    return route.isCurrent && (route.animation?.isCompleted ?? true) && (route.secondaryAnimation?.isDismissed ?? true);
  }

  Timer? _showTimer;

  void _sync() {
    if (!mounted) return;
    final show = _onScreen;
    if (show == _live) {
      if (!show) _showTimer?.cancel();
      return;
    }
    if (show) {
      // Wait out a page that may still be sliding away on top: the tab's own
      // page can't tell when checkout above the tabs is popping (iOS slide
      // is 500 ms).
      _showTimer?.cancel();
      _showTimer = Timer(_settle, () {
        if (mounted && _onScreen && !_live) {
          setState(() {
            _live = true;
            _generation++;
            _ready = false;
            _moving = false;
          });
        }
      });
    } else {
      _showTimer?.cancel();
      // Rebuild outside of the animation callback / dependency change.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_onScreen && _live) {
          setState(() {
            _live = false;
            widget.controller?._map = null;
          });
        }
      });
      WidgetsBinding.instance.scheduleFrame();
    }
  }

  static const _settle = Duration(milliseconds: 550);

  Future<void> _place(ym.YandexMapController map) async {
    final update = ym.CameraUpdate.newCameraPosition(ym.CameraPosition(target: _pt(widget.center), zoom: widget.zoom));
    await map.moveCamera(update);
    // On iOS the first move can be dropped while the view is still being laid out.
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (!mounted) return;
    await map.moveCamera(update);
    _ready = true;
  }

  @override
  Widget build(BuildContext context) {
    final ready = ref.watch(mapKitReadyProvider);
    // No MapKit (no key, tests): the screen's drawn placeholder map.
    if (ready.value == false || ready.hasError) return widget.fallback;
    // Key check still running, or the page still sliding in: a plain map-coloured
    // surface. Not [fallback], whose drawn stub zone looked like an old delivery
    // zone flashing for half a second before the real ones.
    if (ready.value != true || !_live) return const ColoredBox(color: AppColors.map);
    final QMap(:zones, :pins, :controller, :onCameraMove, :onCameraIdle) = widget;
    return ym.YandexMap(
      key: ValueKey(_generation),
      mode2DEnabled: true,
      rotateGesturesEnabled: false,
      tiltGesturesEnabled: false,
      nightModeEnabled: false,
      mapObjects: [
        for (final z in zones)
          ym.PolygonMapObject(
            mapId: ym.MapObjectId('zone_${z.id}'),
            polygon: ym.Polygon(
              outerRing: ym.LinearRing(points: [for (final p in z.points) _pt(p)]),
              innerRings: const [],
            ),
            fillColor: Color(z.color).withValues(alpha: .16),
            strokeColor: Color(z.color),
            strokeWidth: 2,
          ),
        for (final pin in pins)
          ym.PlacemarkMapObject(
            mapId: ym.MapObjectId('pin_${pin.id}'),
            point: _pt(pin.point),
            opacity: 1,
            zIndex: pin.selected ? 1 : 0,
            consumeTapEvents: pin.onTap != null,
            onTap: pin.onTap == null ? null : (_, _) => pin.onTap!(),
            icon: ym.PlacemarkIcon.single(
              ym.PlacemarkIconStyle(
                image: ym.BitmapDescriptor.fromAssetImage(
                  pin.active ? 'assets/images/map/store_open.png' : 'assets/images/map/store_closed.png',
                ),
                scale: pin.selected ? .9 : .6,
              ),
            ),
          ),
      ],
      onMapCreated: (map) {
        controller?._map = map;
        unawaited(_place(map));
      },
      onCameraPositionChanged: (position, reason, finished) {
        if (!_ready) return;
        if (reason == ym.CameraUpdateReason.gestures) _byGesture = true;
        if (!finished) {
          if (!_moving) onCameraMove?.call();
          _moving = true;
          return;
        }
        _moving = false;
        final byUser = _byGesture;
        _byGesture = false;
        onCameraIdle?.call(GeoPoint(position.target.latitude, position.target.longitude), byUser);
      },
    );
  }
}
