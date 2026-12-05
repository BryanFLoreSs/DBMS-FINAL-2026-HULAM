import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:http/http.dart' as http;
import 'package:maplibre/maplibre.dart';
import 'package:url_launcher/url_launcher.dart';

import 'resident_app_bar.dart';
import 'resident_theme.dart';
import 'resident_ui.dart';

/// Free OpenFreeMap Liberty vector style for MapLibre (no API key required).
const MapStyle kHulamMapStyle = MapStyle.url(
  'https://tiles.openfreemap.org/styles/liberty',
);

/// Default map center (Barangay 10, Bacolod City).
const PickupCoordinates kDefaultBarangayCenter = PickupCoordinates(
  lat: 10.6765,
  lng: 122.9509,
);

/// A pinned geographic pickup point for an equipment listing.
@immutable
class PickupCoordinates {
  const PickupCoordinates({required this.lat, required this.lng});

  final double lat;
  final double lng;

  Geographic get geographic => Geographic(lon: lng, lat: lat);

  Position get position => geographic;

  String get formatted => '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}';

  static PickupCoordinates? fromRow(Map<String, dynamic> row) {
    final lat = (row['pickup_lat'] as num?)?.toDouble();
    final lng = (row['pickup_lng'] as num?)?.toDouble();
    if (lat == null || lng == null || !lat.isFinite || !lng.isFinite) {
      return null;
    }
    return PickupCoordinates(lat: lat, lng: lng);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PickupCoordinates && other.lat == lat && other.lng == lng;

  @override
  int get hashCode => Object.hash(lat, lng);
}

enum _TravelMode {
  foot('Walk', 'foot', Icons.directions_walk_rounded),
  driving('Drive', 'driving', Icons.directions_car_outlined);

  const _TravelMode(this.label, this.osrmProfile, this.icon);
  final String label;
  final String osrmProfile;
  final IconData icon;
}

class _OsrmRoute {
  const _OsrmRoute({
    required this.points,
    required this.distanceMeters,
    required this.durationSeconds,
  });

  final List<Position> points;
  final double distanceMeters;
  final double durationSeconds;
}

/// Ensures location services are enabled and permissions are granted.
/// Returns a user-facing error message if unavailable, or `null` if ready.
Future<String?> _ensureLocationPermission() async {
  final serviceEnabled = await geo.Geolocator.isLocationServiceEnabled();
  if (!serviceEnabled) {
    return 'Turn on GPS / Location Services on your phone to use live location.';
  }
  var permission = await geo.Geolocator.checkPermission();
  if (permission == geo.LocationPermission.denied) {
    permission = await geo.Geolocator.requestPermission();
  }
  if (permission == geo.LocationPermission.denied) {
    return 'Location permission is needed to show your live GPS position.';
  }
  if (permission == geo.LocationPermission.deniedForever) {
    return 'Location permission is permanently denied. Enable it in Android Settings.';
  }
  return null;
}

/// Compact form field used in Add Listing and Edit Listing to pick or clear
/// a MapLibre pickup pin.
class PickupPinField extends StatelessWidget {
  const PickupPinField({
    super.key,
    required this.coordinates,
    required this.enabled,
    required this.onChanged,
  });

  final PickupCoordinates? coordinates;
  final bool enabled;
  final ValueChanged<PickupCoordinates?> onChanged;

  Future<void> _openPicker(BuildContext context) async {
    final result = await Navigator.of(context).push<PickupCoordinates>(
      MaterialPageRoute(
        builder: (_) => PickupPinPickerScreen(initial: coordinates),
      ),
    );
    if (result != null) {
      onChanged(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = HulamStatusColors.of(context);
    final pinned = coordinates != null;

    return Container(
      padding: const EdgeInsets.all(HulamSpace.md),
      decoration: BoxDecoration(
        color: pinned
            ? status.background[HulamTone.success]
            : colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(HulamRadius.md),
        border: Border.all(
          color: pinned
              ? status.foreground[HulamTone.success]!.withValues(alpha: 0.35)
              : colors.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                pinned ? Icons.pin_drop_rounded : Icons.add_location_alt_outlined,
                size: 20,
                color: pinned
                    ? status.foreground[HulamTone.success]
                    : colors.primary,
              ),
              const SizedBox(width: HulamSpace.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pinned ? 'Pickup pin set on map' : 'Pickup map pin',
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: pinned
                            ? status.foreground[HulamTone.success]
                            : colors.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      pinned
                          ? 'GPS: ${coordinates!.formatted} · Borrowers can get live directions.'
                          : 'Pin the exact handover spot so borrowers get live GPS directions.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: HulamSpace.sm),
          Wrap(
            spacing: HulamSpace.sm,
            runSpacing: HulamSpace.xs,
            children: [
              OutlinedButton.icon(
                onPressed: enabled ? () => _openPicker(context) : null,
                icon: Icon(
                  pinned ? Icons.edit_location_alt_outlined : Icons.map_outlined,
                  size: 18,
                ),
                label: Text(pinned ? 'Change map pin' : 'Pin pickup on map'),
              ),
              if (pinned)
                TextButton(
                  onPressed: enabled ? () => onChanged(null) : null,
                  style: TextButton.styleFrom(foregroundColor: colors.error),
                  child: const Text('Remove pin'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Full-screen MapLibre map allowing a listing owner to tap anywhere or use
/// their current GPS location to set the pickup pin.
class PickupPinPickerScreen extends StatefulWidget {
  const PickupPinPickerScreen({super.key, this.initial});

  final PickupCoordinates? initial;

  @override
  State<PickupPinPickerScreen> createState() => _PickupPinPickerScreenState();
}

class _PickupPinPickerScreenState extends State<PickupPinPickerScreen> {
  MapController? _controller;
  late PickupCoordinates _selected = widget.initial ?? kDefaultBarangayCenter;
  bool _locating = false;
  String? _gpsMessage;

  Future<void> _useCurrentLocation() async {
    if (_locating) return;
    setState(() {
      _locating = true;
      _gpsMessage = null;
    });
    try {
      final err = await _ensureLocationPermission();
      if (err != null) {
        if (mounted) setState(() => _gpsMessage = err);
        return;
      }
      final pos = await geo.Geolocator.getCurrentPosition(
        locationSettings: const geo.LocationSettings(
          accuracy: geo.LocationAccuracy.high,
        ),
      );
      final coords = PickupCoordinates(lat: pos.latitude, lng: pos.longitude);
      if (!mounted) return;
      setState(() => _selected = coords);
      await _controller?.animateCamera(
        CameraUpdate.position(center: coords.geographic, zoom: 17),
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => _gpsMessage = 'Could not read GPS right now. Tap the map instead.',
        );
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      appBar: const ResidentAppBar(title: 'Pin pickup location'),
      body: Stack(
        children: [
          MapLibreMap(
            options: MapOptions(
              style: kHulamMapStyle,
              initCamera: CameraUpdate.position(
                center: _selected.geographic,
                zoom: widget.initial != null ? 17 : 15,
              ),
              minZoom: 4,
              maxZoom: 20,
            ),
            onMapCreated: (controller) => _controller = controller,
            onClick: (event) {
              setState(() {
                _selected = PickupCoordinates(
                  lat: event.point.lat,
                  lng: event.point.lon,
                );
                _gpsMessage = null;
              });
            },
            children: [
              WidgetLayer(
                markers: [
                  Marker(
                    point: _selected.geographic,
                    size: const Size(44, 44),
                    alignment: Alignment.bottomCenter,
                    child: _MapPinBadge(
                      icon: Icons.location_pin,
                      color: colors.error,
                    ),
                  ),
                ],
              ),
              const SourceAttribution(),
            ],
          ),
          // Top instruction pill
          Positioned(
            top: HulamSpace.md,
            left: HulamSpace.md,
            right: HulamSpace.md,
            child: Material(
              elevation: 2,
              borderRadius: BorderRadius.circular(HulamRadius.md),
              color: colors.surface.withValues(alpha: 0.95),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: HulamSpace.md,
                  vertical: HulamSpace.sm,
                ),
                child: Row(
                  children: [
                    Icon(Icons.touch_app_outlined, size: 18, color: colors.primary),
                    const SizedBox(width: HulamSpace.sm),
                    Expanded(
                      child: Text(
                        'Tap anywhere on the map to move the pickup pin.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // GPS button
          Positioned(
            right: HulamSpace.md,
            bottom: 168,
            child: FloatingActionButton.small(
              heroTag: 'pickup_pin_gps_fab',
              tooltip: 'Use my current GPS location',
              onPressed: _locating ? null : _useCurrentLocation,
              child: _locating
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.my_location_rounded),
            ),
          ),
          // Bottom confirmation sheet
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Container(
                margin: const EdgeInsets.all(HulamSpace.md),
                padding: const EdgeInsets.all(HulamSpace.md),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(HulamRadius.lg),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.14),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_gpsMessage case final msg?) ...[
                      HulamErrorBanner(message: msg),
                      const SizedBox(height: HulamSpace.sm),
                    ],
                    Row(
                      children: [
                        Icon(Icons.pin_drop_rounded, color: colors.error, size: 20),
                        const SizedBox(width: HulamSpace.xs),
                        Expanded(
                          child: Text(
                            'Selected pin: ${_selected.formatted}',
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: HulamSpace.md),
                    FilledButton.icon(
                      onPressed: () => Navigator.of(context).pop(_selected),
                      icon: const Icon(Icons.check_rounded, size: 18),
                      label: const Text('Confirm pickup pin'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Full-screen MapLibre real-time GPS & directions screen for the borrower
/// (receiver) heading to the pickup location.
class PickupDirectionsScreen extends StatefulWidget {
  const PickupDirectionsScreen({
    super.key,
    required this.pickup,
    required this.itemTitle,
    this.pickupLandmark,
    this.isOwnerPreview = false,
  });

  final PickupCoordinates pickup;
  final String itemTitle;
  final String? pickupLandmark;
  final bool isOwnerPreview;

  @override
  State<PickupDirectionsScreen> createState() => _PickupDirectionsScreenState();
}

class _PickupDirectionsScreenState extends State<PickupDirectionsScreen> {
  MapController? _controller;
  StreamSubscription<geo.Position>? _gpsSubscription;
  PickupCoordinates? _userLocation;
  PickupCoordinates? _lastRoutedFrom;
  _OsrmRoute? _route;
  _TravelMode _travelMode = _TravelMode.foot;
  bool _loadingGps = true;
  bool _loadingRoute = false;
  bool _hasFittedBounds = false;
  String? _gpsError;
  String? _routeNotice;

  @override
  void initState() {
    super.initState();
    _startLiveGps();
  }

  @override
  void dispose() {
    _gpsSubscription?.cancel();
    super.dispose();
  }

  Future<void> _startLiveGps() async {
    setState(() {
      _loadingGps = true;
      _gpsError = null;
    });
    final permissionError = await _ensureLocationPermission();
    if (!mounted) return;
    if (permissionError != null) {
      setState(() {
        _loadingGps = false;
        _gpsError = permissionError;
      });
      return;
    }

    try {
      final initial = await geo.Geolocator.getCurrentPosition(
        locationSettings: const geo.LocationSettings(
          accuracy: geo.LocationAccuracy.high,
        ),
      );
      if (!mounted) return;
      _onGpsUpdate(initial);
    } catch (_) {
      // Stream below will still deliver fixes once GPS locks.
    }

    _gpsSubscription?.cancel();
    _gpsSubscription = geo.Geolocator.getPositionStream(
      locationSettings: const geo.LocationSettings(
        accuracy: geo.LocationAccuracy.high,
        distanceFilter: 5,
      ),
    ).listen(
      _onGpsUpdate,
      onError: (_) {
        if (mounted) {
          setState(() {
            _loadingGps = false;
            _gpsError = 'Live GPS signal interrupted. Check location settings.';
          });
        }
      },
    );
  }

  void _onGpsUpdate(geo.Position pos) {
    if (!mounted) return;
    final next = PickupCoordinates(lat: pos.latitude, lng: pos.longitude);
    setState(() {
      _userLocation = next;
      _loadingGps = false;
      _gpsError = null;
    });

    if (!_hasFittedBounds) {
      _hasFittedBounds = true;
      _fitUserAndPickup(next);
    }

    final shouldReroute = _lastRoutedFrom == null ||
        geo.Geolocator.distanceBetween(
              _lastRoutedFrom!.lat,
              _lastRoutedFrom!.lng,
              next.lat,
              next.lng,
            ) >=
            20;
    if (shouldReroute) {
      _fetchRoute(next);
    }
  }

  Future<void> _fitUserAndPickup(PickupCoordinates user) async {
    final controller = _controller;
    if (controller == null) return;
    try {
      await controller.animateCamera(
        CameraUpdate.points(
          [user.geographic, widget.pickup.geographic],
          padding: const EdgeInsets.fromLTRB(56, 110, 56, 240),
          maxZoom: 17,
        ),
      );
    } catch (_) {
      // Ignore if map is still initializing.
    }
  }

  Future<void> _fetchRoute(PickupCoordinates origin) async {
    if (_loadingRoute) return;
    setState(() {
      _loadingRoute = true;
      _routeNotice = null;
    });
    _lastRoutedFrom = origin;
    try {
      final profile = _travelMode.osrmProfile;
      final uri = Uri.parse(
        'https://router.project-osrm.org/route/v1/$profile/'
        '${origin.lng},${origin.lat};${widget.pickup.lng},${widget.pickup.lat}'
        '?overview=full&geometries=geojson',
      );
      final response = await http
          .get(uri, headers: {'User-Agent': 'HULAM-Mobile/1.0'})
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        throw Exception('HTTP ${response.statusCode}');
      }
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final routes = body['routes'] as List<dynamic>?;
      if (routes == null || routes.isEmpty) {
        throw Exception('No route found');
      }
      final first = routes.first as Map<String, dynamic>;
      final geometry = first['geometry'] as Map<String, dynamic>;
      final coords = geometry['coordinates'] as List<dynamic>;
      final points = coords
          .map((pair) {
            final list = pair as List<dynamic>;
            return Geographic(
              lon: (list[0] as num).toDouble(),
              lat: (list[1] as num).toDouble(),
            );
          })
          .toList(growable: false);
      if (!mounted) return;
      setState(() {
        _route = _OsrmRoute(
          points: points,
          distanceMeters: (first['distance'] as num).toDouble(),
          durationSeconds: (first['duration'] as num).toDouble(),
        );
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _route = null;
        _routeNotice =
            'Road route unavailable right now—showing straight-line distance.';
      });
    } finally {
      if (mounted) setState(() => _loadingRoute = false);
    }
  }

  Future<void> _openExternalMaps() async {
    final uri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1'
      '&destination=${widget.pickup.lat},${widget.pickup.lng}'
      '&travelmode=${_travelMode == _TravelMode.foot ? 'walking' : 'driving'}',
    );
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  double? get _directDistanceMeters {
    final user = _userLocation;
    if (user == null) return null;
    return geo.Geolocator.distanceBetween(
      user.lat,
      user.lng,
      widget.pickup.lat,
      widget.pickup.lng,
    );
  }

  String _formatDistance(double meters) {
    if (meters < 1000) return '${meters.round()} m';
    return '${(meters / 1000).toStringAsFixed(1)} km';
  }

  String _formatDuration(double seconds) {
    final mins = (seconds / 60).ceil();
    if (mins < 60) return '$mins min';
    final hrs = mins ~/ 60;
    final rem = mins % 60;
    return rem == 0 ? '${hrs}h' : '${hrs}h ${rem}m';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = HulamStatusColors.of(context);
    final user = _userLocation;

    final routeLinePoints = _route?.points ??
        (user != null ? [user.position, widget.pickup.position] : <Position>[]);

    final displayedDistance = _route?.distanceMeters ?? _directDistanceMeters;

    return Scaffold(
      appBar: ResidentAppBar(
        title: widget.isOwnerPreview ? 'Pickup pin preview' : 'Directions to pickup',
      ),
      body: Stack(
        children: [
          MapLibreMap(
            options: MapOptions(
              style: kHulamMapStyle,
              initCamera: CameraUpdate.position(
                center: widget.pickup.geographic,
                zoom: 16,
              ),
              minZoom: 4,
              maxZoom: 20,
            ),
            onMapCreated: (controller) {
              _controller = controller;
              if (_userLocation != null && !_hasFittedBounds) {
                _hasFittedBounds = true;
                _fitUserAndPickup(_userLocation!);
              }
            },
            layers: [
              if (routeLinePoints.length >= 2)
                PolylineLayer(
                  polylines: [
                    Feature(geometry: LineString.from(routeLinePoints)),
                  ],
                  color: Expression.literal(colors.primary),
                  width: const Expression.literal(5),
                  opacity: const Expression.literal(0.9),
                ),
            ],
            children: [
              WidgetLayer(
                markers: [
                  Marker(
                    point: widget.pickup.geographic,
                    size: const Size(44, 44),
                    alignment: Alignment.bottomCenter,
                    child: _MapPinBadge(
                      icon: Icons.location_pin,
                      color: colors.error,
                    ),
                  ),
                  if (user != null)
                    Marker(
                      point: user.geographic,
                      size: const Size(26, 26),
                      alignment: Alignment.center,
                      child: const _LiveUserDot(),
                    ),
                ],
              ),
              const SourceAttribution(),
            ],
          ),
          // Top live GPS status + Walk/Drive toggle
          Positioned(
            top: HulamSpace.md,
            left: HulamSpace.md,
            right: HulamSpace.md,
            child: Material(
              elevation: 2,
              borderRadius: BorderRadius.circular(HulamRadius.md),
              color: colors.surface.withValues(alpha: 0.96),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: HulamSpace.md,
                  vertical: HulamSpace.sm,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: user != null
                            ? status.foreground[HulamTone.success]
                            : colors.outline,
                      ),
                    ),
                    const SizedBox(width: HulamSpace.sm),
                    Expanded(
                      child: Text(
                        _loadingGps
                            ? 'Finding your live GPS…'
                            : user != null
                            ? 'Live GPS active'
                            : 'GPS unavailable',
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    SegmentedButton<_TravelMode>(
                      showSelectedIcon: false,
                      style: ButtonStyle(
                        visualDensity: VisualDensity.compact,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      segments: [
                        for (final mode in _TravelMode.values)
                          ButtonSegment(
                            value: mode,
                            icon: Icon(mode.icon, size: 16),
                            label: Text(mode.label),
                          ),
                      ],
                      selected: {_travelMode},
                      onSelectionChanged: (selection) {
                        final next = selection.first;
                        if (next == _travelMode) return;
                        setState(() => _travelMode = next);
                        if (_userLocation != null) {
                          _fetchRoute(_userLocation!);
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
          // Recenter FAB
          Positioned(
            right: HulamSpace.md,
            bottom: 224,
            child: FloatingActionButton.small(
              heroTag: 'pickup_directions_recenter_fab',
              tooltip: 'Fit route on map',
              onPressed: () {
                if (_userLocation != null) {
                  _fitUserAndPickup(_userLocation!);
                } else {
                  _controller?.animateCamera(
                    CameraUpdate.position(
                      center: widget.pickup.geographic,
                      zoom: 16,
                    ),
                  );
                }
              },
              child: const Icon(Icons.my_location_rounded),
            ),
          ),
          // Bottom pickup details & turn-by-turn fallback
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Container(
                margin: const EdgeInsets.all(HulamSpace.md),
                padding: const EdgeInsets.all(HulamSpace.md),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(HulamRadius.lg),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.14),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_gpsError case final err?) ...[
                      HulamErrorBanner(message: err),
                      const SizedBox(height: HulamSpace.sm),
                      Row(
                        children: [
                          OutlinedButton.icon(
                            onPressed: _startLiveGps,
                            icon: const Icon(Icons.refresh_rounded, size: 16),
                            label: const Text('Retry GPS'),
                          ),
                          const SizedBox(width: HulamSpace.sm),
                          TextButton(
                            onPressed: geo.Geolocator.openAppSettings,
                            child: const Text('Settings'),
                          ),
                        ],
                      ),
                      const SizedBox(height: HulamSpace.sm),
                    ],
                    Text(
                      widget.itemTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (widget.pickupLandmark != null &&
                        widget.pickupLandmark!.trim().isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        widget.pickupLandmark!.trim(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                    const SizedBox(height: HulamSpace.sm),
                    Row(
                      children: [
                        if (displayedDistance != null) ...[
                          Icon(
                            _travelMode.icon,
                            size: 18,
                            color: colors.primary,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _route != null
                                ? '${_formatDuration(_route!.durationSeconds)} · ${_formatDistance(displayedDistance)}'
                                : '${_formatDistance(displayedDistance)} away',
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: colors.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ] else
                          Text(
                            'Pin: ${widget.pickup.formatted}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        const Spacer(),
                        if (_loadingRoute)
                          const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                      ],
                    ),
                    if (_routeNotice case final notice?) ...[
                      const SizedBox(height: 4),
                      Text(
                        notice,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                    const SizedBox(height: HulamSpace.md),
                    FilledButton.icon(
                      onPressed: _openExternalMaps,
                      icon: const Icon(Icons.navigation_outlined, size: 18),
                      label: const Text('Open turn-by-turn in Google Maps'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MapPinBadge extends StatelessWidget {
  const _MapPinBadge({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Icon(
      icon,
      size: 42,
      color: color,
      shadows: [
        Shadow(
          color: Colors.black.withValues(alpha: 0.35),
          blurRadius: 8,
          offset: const Offset(0, 2),
        ),
      ],
    );
  }
}

class _LiveUserDot extends StatelessWidget {
  const _LiveUserDot();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        color: const Color(0xFF2563EB).withValues(alpha: 0.22),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Container(
        width: 13,
        height: 13,
        decoration: BoxDecoration(
          color: const Color(0xFF2563EB),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2.5),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 4,
            ),
          ],
        ),
      ),
    );
  }
}
