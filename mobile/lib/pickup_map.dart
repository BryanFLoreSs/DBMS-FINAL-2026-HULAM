import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:http/http.dart' as http;
import 'package:maplibre/maplibre.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'resident_app_bar.dart';
import 'resident_theme.dart';
import 'resident_ui.dart';

/// Free OpenFreeMap Liberty vector style for MapLibre (no API key required).
const MapStyle kHulamMapStyle = MapStyle.url(
  'https://tiles.openfreemap.org/styles/liberty',
);

/// Default map center (Barangay 10, Malaybalay City, Bukidnon).
const PickupCoordinates kDefaultBarangayCenter = PickupCoordinates(
  lat: 8.1575,
  lng: 125.1278,
);

/// Distance threshold (meters) before showing an out-of-area warning.
const double kOutOfBarangayWarningMeters = 5000;

/// Distance threshold (meters) for borrower arrival detection.
const double kPickupArrivalThresholdMeters = 35;

const String _kSavedPinLatKey = 'hulam_usual_pickup_lat';
const String _kSavedPinLngKey = 'hulam_usual_pickup_lng';
const String _kSavedPinLabelKey = 'hulam_usual_pickup_label';

/// Quick Barangay 10, Malaybalay City landmark presets for one-tap jumping in the pin picker.
const List<({String label, PickupCoordinates coords})> kBarangayPresets = [
  (label: 'Barangay 10', coords: PickupCoordinates(lat: 8.1575, lng: 125.1278)),
  (label: 'Fortich St', coords: PickupCoordinates(lat: 8.1571, lng: 125.1259)),
  (
    label: 'Malaybalay Plaza',
    coords: PickupCoordinates(lat: 8.1573, lng: 125.1275),
  ),
];

/// A pinned geographic pickup point for an equipment listing.
@immutable
class PickupCoordinates {
  const PickupCoordinates({required this.lat, required this.lng});

  final double lat;
  final double lng;

  Geographic get geographic => Geographic(lon: lng, lat: lat);

  Position get position => geographic;

  String get formatted =>
      '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}';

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

/// Result returned when an owner confirms a pickup pin on the map.
@immutable
class PickupPinSelection {
  const PickupPinSelection({required this.coordinates, this.suggestedAddress});

  final PickupCoordinates coordinates;
  final String? suggestedAddress;
}

/// Persists the owner's most recently confirmed pickup pin locally so they can
/// reuse it in one tap on future listings.
Future<void> saveUsualPickupPin(
  PickupCoordinates coords, {
  String? label,
}) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_kSavedPinLatKey, coords.lat);
    await prefs.setDouble(_kSavedPinLngKey, coords.lng);
    if (label != null && label.trim().isNotEmpty) {
      await prefs.setString(_kSavedPinLabelKey, label.trim());
    }
  } catch (_) {
    // Non-critical convenience cache.
  }
}

/// Loads the owner's previously saved usual pickup pin, if any.
Future<PickupPinSelection?> loadUsualPickupPin() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final lat = prefs.getDouble(_kSavedPinLatKey);
    final lng = prefs.getDouble(_kSavedPinLngKey);
    if (lat == null || lng == null) return null;
    return PickupPinSelection(
      coordinates: PickupCoordinates(lat: lat, lng: lng),
      suggestedAddress: prefs.getString(_kSavedPinLabelKey),
    );
  } catch (_) {
    return null;
  }
}

/// Free OpenStreetMap Nominatim reverse geocoding to turn coordinates into a
/// readable street/landmark label. Returns `null` if offline or rate-limited.
Future<String?> reverseGeocodePickup(PickupCoordinates coords) async {
  try {
    final uri = Uri.parse(
      'https://nominatim.openstreetmap.org/reverse'
      '?format=jsonv2&lat=${coords.lat}&lon=${coords.lng}&zoom=18&addressdetails=1',
    );
    final response = await http
        .get(uri, headers: {'User-Agent': 'HULAM-Mobile/1.0'})
        .timeout(const Duration(seconds: 6));
    if (response.statusCode != 200) return null;
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final address = body['address'] as Map<String, dynamic>?;
    if (address != null) {
      final parts = <String>[
        for (final key in const [
          'amenity',
          'building',
          'road',
          'neighbourhood',
          'suburb',
          'quarter',
          'village',
          'city',
        ])
          if (address[key] is String &&
              (address[key] as String).trim().isNotEmpty)
            (address[key] as String).trim(),
      ];
      final deduped = <String>[];
      for (final p in parts) {
        if (!deduped.contains(p)) deduped.add(p);
        if (deduped.length == 3) break;
      }
      if (deduped.isNotEmpty) return deduped.join(', ');
    }
    final display = (body['display_name'] as String?)?.trim();
    if (display != null && display.isNotEmpty) {
      return display.split(',').take(2).map((s) => s.trim()).join(', ');
    }
  } catch (_) {
    // Graceful fallback to coordinates only.
  }
  return null;
}

enum _TravelMode {
  foot('Walk', 'foot', Icons.directions_walk_rounded),
  driving('Drive', 'driving', Icons.directions_car_outlined);

  const _TravelMode(this.label, this.osrmProfile, this.icon);
  final String label;
  final String osrmProfile;
  final IconData icon;
}

@immutable
class RouteTurnStep {
  const RouteTurnStep({
    required this.instruction,
    required this.distanceMeters,
    required this.maneuverType,
    this.modifier,
  });

  final String instruction;
  final double distanceMeters;
  final String maneuverType;
  final String? modifier;

  IconData get icon {
    if (maneuverType == 'arrive') return Icons.flag_rounded;
    final mod = modifier ?? '';
    if (mod.contains('left')) return Icons.turn_left_rounded;
    if (mod.contains('right')) return Icons.turn_right_rounded;
    if (mod.contains('uturn')) return Icons.u_turn_left_rounded;
    return Icons.straight_rounded;
  }
}

class _OsrmRoute {
  const _OsrmRoute({
    required this.points,
    required this.distanceMeters,
    required this.durationSeconds,
    this.nextStep,
  });

  final List<Position> points;
  final double distanceMeters;
  final double durationSeconds;
  final RouteTurnStep? nextStep;
}

/// Parses a human-friendly next-turn instruction from OSRM `legs[0].steps`.
RouteTurnStep? parseNextOsrmStep(Map<String, dynamic> routeJson) {
  final legs = routeJson['legs'] as List<dynamic>?;
  if (legs == null || legs.isEmpty) return null;
  final firstLeg = legs.first as Map<String, dynamic>;
  final steps = firstLeg['steps'] as List<dynamic>?;
  if (steps == null || steps.isEmpty) return null;

  // Prefer the upcoming maneuver (index 1 if available) so the user sees the
  // next turn ahead, falling back to step 0 when already on the final segment.
  final step = (steps.length > 1 ? steps[1] : steps[0]) as Map<String, dynamic>;
  final maneuver = step['maneuver'] as Map<String, dynamic>? ?? const {};
  final type = (maneuver['type'] as String?) ?? 'continue';
  final modifier = maneuver['modifier'] as String?;
  final road = (step['name'] as String?)?.trim() ?? '';
  final dist =
      ((steps.first as Map<String, dynamic>)['distance'] as num?)?.toDouble() ??
      (step['distance'] as num?)?.toDouble() ??
      0;

  final verb = switch (type) {
    'arrive' => 'Arrive at pickup spot',
    'depart' => road.isNotEmpty ? 'Head along $road' : 'Head toward pickup',
    'roundabout' || 'rotary' =>
      road.isNotEmpty ? 'Take roundabout onto $road' : 'Enter roundabout',
    _ => switch (modifier) {
      'left' => road.isNotEmpty ? 'Turn left onto $road' : 'Turn left',
      'slight left' =>
        road.isNotEmpty ? 'Keep left onto $road' : 'Keep slight left',
      'sharp left' =>
        road.isNotEmpty ? 'Sharp left onto $road' : 'Turn sharp left',
      'right' => road.isNotEmpty ? 'Turn right onto $road' : 'Turn right',
      'slight right' =>
        road.isNotEmpty ? 'Keep right onto $road' : 'Keep slight right',
      'sharp right' =>
        road.isNotEmpty ? 'Sharp right onto $road' : 'Turn sharp right',
      'uturn' => 'Make a U-turn',
      _ => road.isNotEmpty ? 'Continue on $road' : 'Continue straight',
    },
  };

  return RouteTurnStep(
    instruction: verb,
    distanceMeters: dist,
    maneuverType: type,
    modifier: modifier,
  );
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
    return 'Location permission is permanently denied. Enable it in Settings.';
  }
  return null;
}

/// Compact form field used in Add Listing and Edit Listing to pick, reuse, or
/// clear a MapLibre pickup pin.
class PickupPinField extends StatefulWidget {
  const PickupPinField({
    super.key,
    required this.coordinates,
    required this.enabled,
    required this.onChanged,
    this.onSuggestedLandmark,
  });

  final PickupCoordinates? coordinates;
  final bool enabled;
  final ValueChanged<PickupCoordinates?> onChanged;
  final ValueChanged<String>? onSuggestedLandmark;

  @override
  State<PickupPinField> createState() => _PickupPinFieldState();
}

class _PickupPinFieldState extends State<PickupPinField> {
  PickupPinSelection? _usualPin;
  String? _resolvedLabel;

  @override
  void initState() {
    super.initState();
    _loadUsual();
  }

  Future<void> _loadUsual() async {
    final saved = await loadUsualPickupPin();
    if (mounted && saved != null) {
      setState(() => _usualPin = saved);
    }
  }

  Future<void> _openPicker(BuildContext context) async {
    final result = await Navigator.of(context).push<PickupPinSelection>(
      MaterialPageRoute(
        builder: (_) => PickupPinPickerScreen(initial: widget.coordinates),
      ),
    );
    if (result != null && mounted) {
      setState(() {
        _usualPin = result;
        _resolvedLabel = result.suggestedAddress;
      });
      widget.onChanged(result.coordinates);
      if (result.suggestedAddress case final label? when label.isNotEmpty) {
        widget.onSuggestedLandmark?.call(label);
      }
    }
  }

  void _applyUsualPin() {
    final usual = _usualPin;
    if (usual == null) return;
    setState(() => _resolvedLabel = usual.suggestedAddress);
    widget.onChanged(usual.coordinates);
    if (usual.suggestedAddress case final label? when label.isNotEmpty) {
      widget.onSuggestedLandmark?.call(label);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = HulamStatusColors.of(context);
    final pinned = widget.coordinates != null;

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
                pinned
                    ? Icons.pin_drop_rounded
                    : Icons.add_location_alt_outlined,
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
                          ? (_resolvedLabel != null
                                ? '$_resolvedLabel (${widget.coordinates!.formatted})'
                                : 'GPS: ${widget.coordinates!.formatted} · Live directions enabled after approval.')
                          : 'Drag the map to pin your handover spot so approved borrowers get live GPS directions.',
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
                onPressed: widget.enabled ? () => _openPicker(context) : null,
                icon: Icon(
                  pinned
                      ? Icons.edit_location_alt_outlined
                      : Icons.map_outlined,
                  size: 18,
                ),
                label: Text(pinned ? 'Change map pin' : 'Pin pickup on map'),
              ),
              if (!pinned && _usualPin != null)
                OutlinedButton.icon(
                  onPressed: widget.enabled ? _applyUsualPin : null,
                  icon: const Icon(Icons.bookmark_outline_rounded, size: 18),
                  label: const Text('Use my usual spot'),
                ),
              if (pinned)
                TextButton(
                  onPressed: widget.enabled
                      ? () {
                          setState(() => _resolvedLabel = null);
                          widget.onChanged(null);
                        }
                      : null,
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

/// Full-screen MapLibre map with Grab/Uber-style center-pin dragging, free
/// Nominatim reverse geocoding, Barangay 10 preset chips, GPS lock, and an
/// out-of-area sanity warning.
class PickupPinPickerScreen extends StatefulWidget {
  const PickupPinPickerScreen({super.key, this.initial});

  final PickupCoordinates? initial;

  @override
  State<PickupPinPickerScreen> createState() => _PickupPinPickerScreenState();
}

class _PickupPinPickerScreenState extends State<PickupPinPickerScreen> {
  MapController? _controller;
  late PickupCoordinates _selected = widget.initial ?? kDefaultBarangayCenter;
  bool _dragging = false;
  bool _locating = false;
  bool _lookingUpAddress = false;
  String? _resolvedAddress;
  String? _gpsMessage;
  Timer? _geocodeDebounce;

  @override
  void initState() {
    super.initState();
    _scheduleReverseGeocode(_selected);
  }

  @override
  void dispose() {
    _geocodeDebounce?.cancel();
    super.dispose();
  }

  double get _distanceFromBarangayMeters => geo.Geolocator.distanceBetween(
    kDefaultBarangayCenter.lat,
    kDefaultBarangayCenter.lng,
    _selected.lat,
    _selected.lng,
  );

  bool get _isFarFromBarangay =>
      _distanceFromBarangayMeters > kOutOfBarangayWarningMeters;

  void _scheduleReverseGeocode(PickupCoordinates target) {
    _geocodeDebounce?.cancel();
    setState(() => _lookingUpAddress = true);
    _geocodeDebounce = Timer(const Duration(milliseconds: 550), () async {
      final label = await reverseGeocodePickup(target);
      if (!mounted || target != _selected) return;
      setState(() {
        _resolvedAddress = label;
        _lookingUpAddress = false;
      });
    });
  }

  Future<void> _moveTo(PickupCoordinates coords, {double zoom = 17}) async {
    setState(() {
      _selected = coords;
      _gpsMessage = null;
    });
    _scheduleReverseGeocode(coords);
    await _controller?.animateCamera(
      CameraUpdate.position(center: coords.geographic, zoom: zoom),
    );
  }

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
      if (!mounted) return;
      await _moveTo(PickupCoordinates(lat: pos.latitude, lng: pos.longitude));
    } catch (_) {
      if (mounted) {
        setState(
          () => _gpsMessage =
              'Could not read GPS right now. Drag the map to place the pin.',
        );
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _confirm() async {
    await saveUsualPickupPin(_selected, label: _resolvedAddress);
    if (!mounted) return;
    Navigator.of(context).pop(
      PickupPinSelection(
        coordinates: _selected,
        suggestedAddress: _resolvedAddress,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = HulamStatusColors.of(context);

    return Scaffold(
      appBar: const ResidentAppBar(title: 'Pin pickup location'),
      body: Stack(
        children: [
          MapLibreMap(
            options: MapOptions(
              style: kHulamMapStyle,
              initCamera: CameraUpdate.position(
                center: _selected.geographic,
                zoom: widget.initial != null ? 17 : 15.5,
              ),
              minZoom: 4,
              maxZoom: 20,
            ),
            onMapCreated: (controller) => _controller = controller,
            onCameraMoveStart: (_) {
              if (!_dragging) setState(() => _dragging = true);
            },
            onCameraMoveEnd: (event) {
              final next = PickupCoordinates(
                lat: event.camera.center.lat,
                lng: event.camera.center.lon,
              );
              setState(() {
                _dragging = false;
                _selected = next;
                _gpsMessage = null;
              });
              _scheduleReverseGeocode(next);
            },
            onClick: (event) {
              _moveTo(
                PickupCoordinates(lat: event.point.lat, lng: event.point.lon),
                zoom: 17,
              );
            },
            children: const [SourceAttribution()],
          ),
          // Fixed Grab/Uber-style center pin overlay
          IgnorePointer(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedSlide(
                    duration: HulamMotion.of(context, HulamMotion.quick),
                    curve: Curves.easeOut,
                    offset: _dragging
                        ? const Offset(0, -0.72)
                        : const Offset(0, -0.5),
                    child: _MapPinBadge(
                      icon: Icons.location_pin,
                      color: colors.error,
                    ),
                  ),
                  AnimatedContainer(
                    duration: HulamMotion.of(context, HulamMotion.quick),
                    width: _dragging ? 12 : 8,
                    height: _dragging ? 5 : 4,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(
                        alpha: _dragging ? 0.22 : 0.35,
                      ),
                      borderRadius: BorderRadius.circular(HulamRadius.sm),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Top instruction + quick Barangay 10 preset chips
          Positioned(
            top: HulamSpace.md,
            left: HulamSpace.md,
            right: HulamSpace.md,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Material(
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
                        Icon(
                          Icons.open_with_rounded,
                          size: 18,
                          color: colors.primary,
                        ),
                        const SizedBox(width: HulamSpace.sm),
                        Expanded(
                          child: Text(
                            'Drag the map or tap to position the pickup pin.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: HulamSpace.xs),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final preset in kBarangayPresets) ...[
                        ActionChip(
                          avatar: Icon(
                            Icons.place_outlined,
                            size: 16,
                            color: colors.primary,
                          ),
                          label: Text(preset.label),
                          backgroundColor: colors.surface.withValues(
                            alpha: 0.96,
                          ),
                          onPressed: () => _moveTo(preset.coords, zoom: 16.5),
                        ),
                        const SizedBox(width: HulamSpace.xs),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          // GPS button anchored above bottom confirmation sheet
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: Padding(
                      padding: const EdgeInsets.only(right: HulamSpace.md),
                      child: FloatingActionButton.small(
                        heroTag: 'pickup_pin_gps_fab',
                        tooltip: 'Use my current GPS location',
                        onPressed: _locating ? null : _useCurrentLocation,
                        child: _locating
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.my_location_rounded),
                      ),
                    ),
                  ),
                  Container(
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
                        if (_isFarFromBarangay) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: HulamSpace.sm,
                              vertical: HulamSpace.xs + 2,
                            ),
                            decoration: BoxDecoration(
                              color: status.background[HulamTone.attention],
                              borderRadius: BorderRadius.circular(
                                HulamRadius.sm,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.warning_amber_rounded,
                                  size: 16,
                                  color: status.foreground[HulamTone.attention],
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    'This pin is ${(_distanceFromBarangayMeters / 1000).toStringAsFixed(1)} km from Barangay 10—double-check before confirming.',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: status
                                          .foreground[HulamTone.attention],
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: HulamSpace.sm),
                        ],
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.pin_drop_rounded,
                              color: colors.error,
                              size: 20,
                            ),
                            const SizedBox(width: HulamSpace.xs),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _lookingUpAddress
                                        ? 'Looking up street name…'
                                        : (_resolvedAddress ??
                                              'Selected pin: ${_selected.formatted}'),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelLarge?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Selected pin: ${_selected.formatted}',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: HulamSpace.md),
                        FilledButton.icon(
                          onPressed: _confirm,
                          icon: const Icon(Icons.check_rounded, size: 18),
                          label: const Text('Confirm pickup pin'),
                        ),
                      ],
                    ),
                  ),
                ],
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
    this.onMessageOwner,
  });

  final PickupCoordinates pickup;
  final String itemTitle;
  final String? pickupLandmark;
  final bool isOwnerPreview;
  final VoidCallback? onMessageOwner;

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
  int _routeRequestId = 0;
  bool _hasFittedBounds = false;
  bool _followUser = false;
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
    _gpsSubscription =
        geo.Geolocator.getPositionStream(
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
                _gpsError =
                    'Live GPS signal interrupted. Check location settings.';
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

    if (_followUser) {
      _controller?.animateCamera(
        CameraUpdate.position(center: next.geographic, zoom: 17.5),
      );
    } else if (!_hasFittedBounds) {
      _hasFittedBounds = true;
      _fitUserAndPickup(next);
    }

    final shouldReroute =
        _lastRoutedFrom == null ||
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
          padding: const EdgeInsets.fromLTRB(56, 130, 56, 260),
          maxZoom: 17,
        ),
      );
    } catch (_) {
      // Ignore if map is still initializing.
    }
  }

  Future<void> _fetchRoute(PickupCoordinates origin) async {
    final requestId = ++_routeRequestId;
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
        '?overview=full&geometries=geojson&steps=true',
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
      if (!mounted || requestId != _routeRequestId) return;
      setState(() {
        _route = _OsrmRoute(
          points: points,
          distanceMeters: (first['distance'] as num).toDouble(),
          durationSeconds: (first['duration'] as num).toDouble(),
          nextStep: parseNextOsrmStep(first),
        );
      });
    } catch (_) {
      if (!mounted || requestId != _routeRequestId) return;
      setState(() {
        _route = null;
        _routeNotice =
            'Road route unavailable right now—showing straight-line distance.';
      });
    } finally {
      if (mounted && requestId == _routeRequestId) {
        setState(() => _loadingRoute = false);
      }
    }
  }

  Future<void> _openExternalMaps() async {
    final uri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1'
      '&destination=${widget.pickup.lat},${widget.pickup.lng}'
      '&travelmode=${_travelMode == _TravelMode.foot ? 'walking' : 'driving'}',
    );
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not open Google Maps on this device.'),
        ),
      );
    }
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

  bool get _hasArrived {
    final dist = _directDistanceMeters;
    return !widget.isOwnerPreview &&
        dist != null &&
        dist <= kPickupArrivalThresholdMeters;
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

    final routeLinePoints =
        _route?.points ??
        (user != null ? [user.position, widget.pickup.position] : <Position>[]);

    final displayedDistance = _route?.distanceMeters ?? _directDistanceMeters;
    final nextStep = _route?.nextStep;

    return Scaffold(
      appBar: ResidentAppBar(
        title: widget.isOwnerPreview
            ? 'Pickup pin preview'
            : 'Directions to pickup',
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
            onCameraMoveStart: (event) {
              if (_followUser && event.reason == CameraChangeReason.gesture) {
                setState(() => _followUser = false);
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
          // Top live GPS status + Walk/Drive toggle + Next-turn banner
          Positioned(
            top: HulamSpace.md,
            left: HulamSpace.md,
            right: HulamSpace.md,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Material(
                  elevation: 2,
                  borderRadius: BorderRadius.circular(HulamRadius.md),
                  color: colors.surface.withValues(alpha: 0.96),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: HulamSpace.md,
                      vertical: HulamSpace.sm,
                    ),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final stackToggle =
                            MediaQuery.textScalerOf(context).scale(1) >= 1.25 ||
                            constraints.maxWidth < 340;
                        final gpsStatus = Semantics(
                          container: true,
                          liveRegion: true,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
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
                              Flexible(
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
                            ],
                          ),
                        );
                        final modeToggle = SegmentedButton<_TravelMode>(
                          showSelectedIcon: false,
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
                        );
                        if (stackToggle) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              gpsStatus,
                              const SizedBox(height: HulamSpace.sm),
                              modeToggle,
                            ],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(child: gpsStatus),
                            const SizedBox(width: HulamSpace.sm),
                            modeToggle,
                          ],
                        );
                      },
                    ),
                  ),
                ),
                if (nextStep != null && !_hasArrived) ...[
                  const SizedBox(height: HulamSpace.xs),
                  Semantics(
                    container: true,
                    liveRegion: true,
                    child: Material(
                      elevation: 2,
                      borderRadius: BorderRadius.circular(HulamRadius.md),
                      color: colors.primary,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: HulamSpace.md,
                          vertical: HulamSpace.sm,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              nextStep.icon,
                              color: colors.onPrimary,
                              size: 22,
                            ),
                            const SizedBox(width: HulamSpace.sm),
                            Expanded(
                              child: Text(
                                nextStep.distanceMeters > 5
                                    ? '${nextStep.instruction} · in ${_formatDistance(nextStep.distanceMeters)}'
                                    : nextStep.instruction,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: colors.onPrimary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          // Follow-me + Fit-route FAB stack anchored above bottom pickup details card
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: Padding(
                      padding: const EdgeInsets.only(right: HulamSpace.md),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (user != null) ...[
                            FloatingActionButton.small(
                              heroTag: 'pickup_directions_follow_fab',
                              tooltip: _followUser
                                  ? 'Following your GPS (tap to stop)'
                                  : 'Follow my live GPS',
                              backgroundColor: _followUser
                                  ? colors.primary
                                  : colors.surface,
                              foregroundColor: _followUser
                                  ? colors.onPrimary
                                  : colors.onSurface,
                              onPressed: () {
                                final nextFollow = !_followUser;
                                setState(() => _followUser = nextFollow);
                                if (nextFollow) {
                                  _controller?.animateCamera(
                                    CameraUpdate.position(
                                      center: user.geographic,
                                      zoom: 17.5,
                                    ),
                                  );
                                }
                              },
                              child: Icon(
                                _followUser
                                    ? Icons.gps_fixed_rounded
                                    : Icons.navigation_rounded,
                              ),
                            ),
                            const SizedBox(height: HulamSpace.xs),
                          ],
                          FloatingActionButton.small(
                            heroTag: 'pickup_directions_recenter_fab',
                            tooltip: 'Fit route on map',
                            onPressed: () {
                              setState(() => _followUser = false);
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
                        ],
                      ),
                    ),
                  ),
                  Container(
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
                        if (_hasArrived) ...[
                          Semantics(
                            container: true,
                            liveRegion: true,
                            child: Container(
                              padding: const EdgeInsets.all(HulamSpace.sm),
                              decoration: BoxDecoration(
                                color: status.background[HulamTone.success],
                                borderRadius: BorderRadius.circular(
                                  HulamRadius.sm,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.check_circle_rounded,
                                    size: 18,
                                    color: status.foreground[HulamTone.success],
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'You’ve arrived near the pickup spot!',
                                      style: theme.textTheme.labelMedium
                                          ?.copyWith(
                                            color: status
                                                .foreground[HulamTone.success],
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                  ),
                                  if (widget.onMessageOwner case final onMsg?)
                                    TextButton(
                                      onPressed: onMsg,
                                      child: const Text('Message owner'),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: HulamSpace.sm),
                        ],
                        if (_gpsError case final err?) ...[
                          HulamErrorBanner(message: err),
                          const SizedBox(height: HulamSpace.sm),
                          Row(
                            children: [
                              OutlinedButton.icon(
                                onPressed: _startLiveGps,
                                icon: const Icon(
                                  Icons.refresh_rounded,
                                  size: 16,
                                ),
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
                              Expanded(
                                child: Text(
                                  _route != null
                                      ? '${_formatDuration(_route!.durationSeconds)} · ${_formatDistance(displayedDistance)}'
                                      : '${_formatDistance(displayedDistance)} away',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    color: colors.primary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ] else
                              Expanded(
                                child: Text(
                                  'Pin: ${widget.pickup.formatted}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            if (_loadingRoute) ...[
                              const SizedBox(width: HulamSpace.sm),
                              const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            ],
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
                ],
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
