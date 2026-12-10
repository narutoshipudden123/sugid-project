import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:http/http.dart' as http;
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';

import '../config/constants.dart';
import '../config/theme.dart';

class IncidentMapPicker extends StatefulWidget {
  final double initialLat;
  final double initialLng;
  final String? initialBarangay;
  final Function(double lat, double lng, String suggestedBarangay)
  onLocationChanged;
  final ValueChanged<String>? onAddressSelected;

  const IncidentMapPicker({
    super.key,
    required this.initialLat,
    required this.initialLng,
    this.initialBarangay,
    required this.onLocationChanged,
    this.onAddressSelected,
  });

  @override
  State<IncidentMapPicker> createState() => _IncidentMapPickerState();
}

class _IncidentMapPickerState extends State<IncidentMapPicker> {
  static const _mapboxSearchEndpoint =
      'https://api.mapbox.com/search/searchbox/v1';

  late final TextEditingController _searchController;
  late final CameraViewportState _initialViewport;
  late String _searchSessionToken;
  MapboxMap? _map;
  Timer? _searchDebounce;
  int _searchRequestId = 0;
  int _reverseGeocodeRequestId = 0;
  late double _currentLat;
  late double _currentLng;
  double? _gpsAccuracyMeters;
  bool _hasExplicitSelection = false;
  bool _isSatelliteMode = false;
  bool _isSearching = false;
  bool _isLocating = false;
  String? _searchError;
  String? _mapError;
  List<_LocationSuggestion> _suggestions = [];
  Offset? _pinOffset;

  @override
  void initState() {
    super.initState();
    _currentLat = widget.initialLat;
    _currentLng = widget.initialLng;
    _initialViewport = CameraViewportState(
      center: Point(
        coordinates: Position(widget.initialLng, widget.initialLat),
      ),
      zoom: 15,
      pitch: 0,
    );
    _searchController = TextEditingController();
    _searchSessionToken = _createSearchSessionToken();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onMapCreated(MapboxMap map) {
    _map = map;
    unawaited(_enableMapGestures(map));
    map.addInteraction(
      TapInteraction.onMap((context) {
        final position = context.point.coordinates;
        _selectLocation(position.lat.toDouble(), position.lng.toDouble());
        unawaited(_updatePinOffset(map));
      }),
    );
  }

  Future<void> _enableMapGestures(MapboxMap map) async {
    try {
      await map.gestures.updateSettings(
        GesturesSettings(
          scrollEnabled: true,
          pinchToZoomEnabled: true,
          scrollZoomEnabled: true,
          doubleTapToZoomInEnabled: true,
          rotateEnabled: false,
          pitchEnabled: false,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _mapError = 'Map movement could not be enabled. Reload and try again.';
      });
    }
  }

  void _onMapIdle(MapIdleEventData event) {
    final map = _map;
    if (map == null) return;
    unawaited(_updatePinOffset(map));
  }

  Future<void> _updatePinOffset(MapboxMap map) async {
    if (!_hasExplicitSelection) {
      if (mounted) setState(() => _pinOffset = null);
      return;
    }
    try {
      final point = await map.pixelForCoordinate(
        Point(coordinates: Position(_currentLng, _currentLat)),
      );
      if (!mounted) return;
      setState(() => _pinOffset = Offset(point.x, point.y));
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _mapError = 'Could not position the selected location pin.',
      );
    }
  }

  void _selectLocation(
    double lat,
    double lng, {
    String? address,
    String suggestedBarangay = '',
    bool resolveAddress = true,
  }) {
    if (!mounted ||
        !lat.isFinite ||
        !lng.isFinite ||
        lat < -90 ||
        lat > 90 ||
        lng < -180 ||
        lng > 180) {
      return;
    }

    setState(() {
      _currentLat = lat;
      _currentLng = lng;
      _gpsAccuracyMeters = null;
      _hasExplicitSelection = true;
    });
    _reverseGeocodeRequestId++;
    widget.onLocationChanged(lat, lng, suggestedBarangay);
    if (address != null && address.isNotEmpty) {
      widget.onAddressSelected?.call(address);
    } else if (resolveAddress) {
      unawaited(_reverseGeocode(lat, lng));
    }
    final map = _map;
    if (map != null) unawaited(_updatePinOffset(map));
  }

  void _clearSearch() {
    _searchDebounce?.cancel();
    _searchRequestId++;
    _searchController.clear();
    setState(() {
      _suggestions = [];
      _searchError = null;
      _isSearching = false;
    });
  }

  void _onSearchChanged(String query) {
    _searchDebounce?.cancel();
    _searchRequestId++;
    final normalized = query.trim();
    if (normalized.length < 3) {
      _searchRequestId++;
      setState(() {
        _suggestions = [];
        _searchError = null;
        _isSearching = false;
      });
      return;
    }

    _searchDebounce = Timer(
      const Duration(milliseconds: 350),
      () => unawaited(_searchPlaces(normalized)),
    );
  }

  Future<void> _searchPlaces(String query) async {
    final requestId = ++_searchRequestId;
    if (AppConstants.mapboxAccessToken.isEmpty) {
      setState(() {
        _suggestions = [];
        _searchError = 'Location search is not configured.';
        _isSearching = false;
      });
      return;
    }

    setState(() {
      _isSearching = true;
      _searchError = null;
    });

    try {
      final uri = Uri.parse('$_mapboxSearchEndpoint/suggest').replace(
        queryParameters: {
          'q': query,
          'access_token': AppConstants.mapboxAccessToken,
          'session_token': _searchSessionToken,
          'country': 'ph',
          'proximity': '$_currentLng,$_currentLat',
          'types': 'poi,address,street,neighborhood,locality,place,district',
          'limit': '8',
          'language': 'en',
        },
      );
      final response = await http.get(uri).timeout(const Duration(seconds: 10));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw _MapSearchException(response.statusCode);
      }
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final suggestions = body['suggestions'] as List<dynamic>? ?? [];
      final results = suggestions
          .whereType<Map<String, dynamic>>()
          .map(
            (suggestion) =>
                _LocationSuggestion.fromJson(suggestion, _searchSessionToken),
          )
          .whereType<_LocationSuggestion>()
          .toList();
      if (!mounted || requestId != _searchRequestId) return;
      setState(() {
        _suggestions = results;
        _searchError = results.isEmpty ? 'No matching places found.' : null;
        _isSearching = false;
      });
    } on TimeoutException {
      if (!mounted || requestId != _searchRequestId) return;
      setState(() {
        _suggestions = [];
        _searchError = 'Search timed out. Check your connection and try again.';
        _isSearching = false;
      });
    } catch (error) {
      if (!mounted || requestId != _searchRequestId) return;
      final errorMessage = error is _MapSearchException
          ? (error.statusCode == 401 || error.statusCode == 403)
                ? 'Location search is not authorized. You can still pin the map directly.'
                : error.statusCode == 429
                ? 'Location search is busy. Wait a moment or pin the map directly.'
                : 'Location search is temporarily unavailable. Pin the map directly.'
          : 'Could not search places. Check your connection or pin the map directly.';
      setState(() {
        _suggestions = [];
        _searchError = errorMessage;
        _isSearching = false;
      });
    }
  }

  Future<void> _chooseSuggestion(_LocationSuggestion suggestion) async {
    _searchDebounce?.cancel();
    final requestId = ++_searchRequestId;
    setState(() {
      _isSearching = true;
      _searchError = null;
    });
    try {
      final uri =
          Uri.parse(
            '$_mapboxSearchEndpoint/retrieve/${Uri.encodeComponent(suggestion.mapboxId)}',
          ).replace(
            queryParameters: {
              'access_token': AppConstants.mapboxAccessToken,
              'session_token': suggestion.sessionToken,
              'language': 'en',
            },
          );
      final response = await http.get(uri).timeout(const Duration(seconds: 10));
      if (!mounted || requestId != _searchRequestId) return;
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw _MapSearchException(response.statusCode);
      }
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final features = body['features'] as List<dynamic>? ?? [];
      final matches = features.whereType<Map<String, dynamic>>();
      if (matches.isEmpty) {
        throw const FormatException('The selected place has no coordinates.');
      }
      final feature = matches.first;
      final result = _LocationSuggestion.fromRetrievedFeature(
        feature,
        suggestion.sessionToken,
      );
      if (result == null ||
          result.latitude == null ||
          result.longitude == null) {
        throw const FormatException('The selected place has no coordinates.');
      }
      if (!mounted) return;
      _searchController.text = result.placeName;
      setState(() {
        _suggestions = [];
        _searchError = null;
        _isSearching = false;
      });
      _selectLocation(
        result.latitude!,
        result.longitude!,
        address: result.placeName,
        suggestedBarangay: result.suggestedBarangay,
        resolveAddress: false,
      );
      _searchSessionToken = _createSearchSessionToken();

      final map = _map;
      if (map != null) {
        await map.flyTo(
          CameraOptions(
            center: Point(
              coordinates: Position(result.longitude!, result.latitude!),
            ),
            zoom: result.isAddress ? 19 : 17,
            pitch: 0,
          ),
          MapAnimationOptions(duration: 700),
        );
      }
    } on TimeoutException {
      if (!mounted || requestId != _searchRequestId) return;
      setState(() {
        _isSearching = false;
        _searchError =
            'Place details timed out. Select a result again or pin the map.';
      });
    } catch (error) {
      if (!mounted || requestId != _searchRequestId) return;
      setState(() {
        _isSearching = false;
        _searchError =
            error is _MapSearchException &&
                (error.statusCode == 401 || error.statusCode == 403)
            ? 'Location search is not authorized. You can still pin the map directly.'
            : 'Could not load that place. Try another result or pin the map.';
      });
    }
  }

  Future<void> _reverseGeocode(double latitude, double longitude) async {
    final requestId = ++_reverseGeocodeRequestId;
    try {
      final uri = Uri.parse('$_mapboxSearchEndpoint/reverse').replace(
        queryParameters: {
          'longitude': longitude.toString(),
          'latitude': latitude.toString(),
          'access_token': AppConstants.mapboxAccessToken,
          'country': 'ph',
          'types': 'poi,address,street,locality,place,district',
          'limit': '1',
          'language': 'en',
        },
      );
      final response = await http.get(uri).timeout(const Duration(seconds: 8));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw _MapSearchException(response.statusCode);
      }
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final features = body['features'] as List<dynamic>? ?? [];
      final matches = features.whereType<Map<String, dynamic>>();
      if (matches.isEmpty) return;
      final properties = matches.first['properties'];
      if (properties is! Map<String, dynamic>) return;
      final context = properties['context'];
      final address = (properties['full_address'] as String?)?.trim();
      final name = (properties['name'] as String?)?.trim();
      final formatted = address?.isNotEmpty == true
          ? address
          : [
              name,
              (properties['place_formatted'] as String?)?.trim(),
            ].whereType<String>().where((part) => part.isNotEmpty).join(', ');
      final barangay = _matchBarangay(context);
      if (!mounted || requestId != _reverseGeocodeRequestId) return;
      if (formatted?.isNotEmpty == true) {
        widget.onAddressSelected?.call(formatted!);
      }
      if (barangay != null) {
        widget.onLocationChanged(latitude, longitude, barangay);
      }
    } catch (_) {
      if (!mounted || requestId != _reverseGeocodeRequestId) return;
      _showMessage(
        'Pin saved. Add a nearby landmark if the address could not be found.',
        error: true,
      );
    }
  }

  String? _matchBarangay(dynamic rawContext) {
    if (rawContext is! Map<String, dynamic>) return null;
    for (final key in ['neighborhood', 'locality', 'district']) {
      final layer = rawContext[key];
      if (layer is! Map<String, dynamic>) continue;
      final name = (layer['name'] as String?)?.trim().toLowerCase();
      if (name == null || name.isEmpty) continue;
      for (final barangay in AppConstants.barangays) {
        if (barangay.toLowerCase().endsWith(name)) return barangay;
      }
    }
    return null;
  }

  String _createSearchSessionToken() {
    final bytes = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final value = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${value.substring(0, 8)}-${value.substring(8, 12)}-'
        '${value.substring(12, 16)}-${value.substring(16, 20)}-'
        '${value.substring(20)}';
  }

  Future<void> _useCurrentLocation() async {
    if (_isLocating) return;
    setState(() {
      _isLocating = true;
      _mapError = null;
    });

    try {
      final serviceEnabled = await geo.Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        throw Exception('Turn on location services and try again.');
      }

      var permission = await geo.Geolocator.checkPermission();
      if (permission == geo.LocationPermission.denied) {
        permission = await geo.Geolocator.requestPermission();
      }
      if (permission == geo.LocationPermission.denied) {
        throw Exception('Location permission was denied.');
      }
      if (permission == geo.LocationPermission.deniedForever) {
        throw Exception(
          'Location permission is blocked. Allow it in your device settings.',
        );
      }

      final position = await geo.Geolocator.getCurrentPosition(
        locationSettings: const geo.LocationSettings(
          accuracy: geo.LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );
      if (!mounted) return;
      setState(() => _gpsAccuracyMeters = position.accuracy);
      _selectLocation(position.latitude, position.longitude);

      final map = _map;
      if (map != null) {
        await map.flyTo(
          CameraOptions(
            center: Point(
              coordinates: Position(position.longitude, position.latitude),
            ),
            zoom: 17,
            pitch: 0,
          ),
          MapAnimationOptions(duration: 700),
        );
      }
      if (!mounted) return;
      _showMessage(
        'Current location estimated within about '
        '${position.accuracy.round()} m. Accuracy varies by device and signal.',
      );
    } catch (error) {
      if (!mounted) return;
      _showMessage(
        error.toString().replaceFirst('Exception: ', ''),
        error: true,
      );
    } finally {
      if (mounted) setState(() => _isLocating = false);
    }
  }

  Future<void> _toggleMapStyle() async {
    final map = _map;
    if (map == null) return;
    final satellite = !_isSatelliteMode;
    setState(() {
      _isSatelliteMode = satellite;
      _mapError = null;
    });
    try {
      await map.loadStyleURI(
        satellite
            ? MapboxStyles.SATELLITE_STREETS
            : MapboxStyles.MAPBOX_STREETS,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isSatelliteMode = !satellite;
        _mapError = 'Could not change the map style. Please try again.';
      });
    }
  }

  void _showMessage(String message, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? AppTheme.fireRed : AppTheme.successGreen,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 520;
        final mapHeight = (constraints.maxWidth * 0.72)
            .clamp(compact ? 280.0 : 320.0, 440.0)
            .toDouble();

        return Container(
          decoration: BoxDecoration(
            color: AppTheme.surfaceElevated,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppTheme.border),
            boxShadow: const [
              BoxShadow(
                color: Colors.black12,
                blurRadius: 12,
                offset: Offset(0, 4),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.all(compact ? 12 : 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        SizedBox(
                          width: compact ? constraints.maxWidth - 32 : 270,
                          child: const Row(
                            children: [
                              Icon(
                                Icons.location_searching_rounded,
                                color: AppTheme.fireRed,
                                size: 22,
                              ),
                              SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Incident location',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 15,
                                      ),
                                    ),
                                    Text(
                                      'Move the map or search for a place.',
                                      style: TextStyle(
                                        color: AppTheme.textMuted,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: _isLocating
                                  ? null
                                  : _useCurrentLocation,
                              icon: _isLocating
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.my_location, size: 18),
                              label: Text(
                                compact ? 'My location' : 'Use my location',
                              ),
                            ),
                            IconButton(
                              tooltip: _isSatelliteMode
                                  ? 'Switch to street map'
                                  : 'Switch to satellite map',
                              onPressed: _toggleMapStyle,
                              icon: Icon(
                                _isSatelliteMode
                                    ? Icons.map_outlined
                                    : Icons.satellite_alt_outlined,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _searchController,
                      enabled: !_isSearching,
                      textInputAction: TextInputAction.search,
                      maxLength: 256,
                      onChanged: _onSearchChanged,
                      decoration: InputDecoration(
                        labelText: 'Search address, landmark, or place',
                        hintText: 'Example: Iloilo City Hall',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: _isSearching
                            ? const Padding(
                                padding: EdgeInsets.all(14),
                                child: SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              )
                            : IconButton(
                                tooltip: 'Clear search',
                                onPressed: _clearSearch,
                                icon: const Icon(Icons.close),
                              ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        isDense: true,
                        counterText: '',
                      ),
                    ),
                    if (_searchError != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8, left: 4),
                        child: Text(
                          _searchError!,
                          style: const TextStyle(
                            color: AppTheme.textMuted,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    if (_suggestions.isNotEmpty)
                      Container(
                        margin: const EdgeInsets.only(top: 6),
                        constraints: const BoxConstraints(maxHeight: 200),
                        decoration: BoxDecoration(
                          color: AppTheme.surface,
                          border: Border.all(color: AppTheme.border),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: _suggestions.length,
                          separatorBuilder: (_, _) =>
                              const Divider(height: 1, indent: 52),
                          itemBuilder: (context, index) {
                            final suggestion = _suggestions[index];
                            return ListTile(
                              dense: true,
                              leading: const Icon(Icons.place_outlined),
                              title: Text(
                                suggestion.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                suggestion.secondaryText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: () => _chooseSuggestion(suggestion),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(
                height: mapHeight,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    MapWidget(
                      key: const ValueKey('incident-location-map'),
                      gestureRecognizers: {
                        Factory<EagerGestureRecognizer>(
                          EagerGestureRecognizer.new,
                        ),
                      },
                      styleUri: _isSatelliteMode
                          ? MapboxStyles.SATELLITE_STREETS
                          : MapboxStyles.MAPBOX_STREETS,
                      viewport: _initialViewport,
                      onMapCreated: _onMapCreated,
                      onMapIdleListener: _onMapIdle,
                      onMapLoadErrorListener: (_) {
                        if (mounted) {
                          setState(
                            () => _mapError = 'Map tiles could not load. Check your connection.',
                          );
                        }
                      },
                    ),
                    if (_pinOffset case final offset?)
                      Positioned(
                        left: offset.dx - 22,
                        top: offset.dy - 44,
                        child: const IgnorePointer(
                          child: Icon(
                            Icons.location_pin,
                            color: AppTheme.fireRed,
                            size: 44,
                            shadows: [
                              Shadow(
                                color: Colors.black45,
                                blurRadius: 5,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                        ),
                      ),
                    Positioned(
                      left: 12,
                      top: 12,
                      child: Material(
                        color: Colors.white.withValues(alpha: 0.94),
                        borderRadius: BorderRadius.circular(8),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 7,
                          ),
                          child: Text(
                            'Tap map to pin the incident location',
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      right: 12,
                      top: 12,
                      child: Column(
                        children: [
                          _MapControl(
                            tooltip: 'Zoom in',
                            icon: Icons.add,
                            onPressed: () => _zoomBy(1),
                          ),
                          const SizedBox(height: 6),
                          _MapControl(
                            tooltip: 'Zoom out',
                            icon: Icons.remove,
                            onPressed: () => _zoomBy(-1),
                          ),
                        ],
                      ),
                    ),
                    if (_mapError != null)
                      Positioned(
                        left: 12,
                        right: 12,
                        bottom: 12,
                        child: Material(
                          color: Colors.white.withValues(alpha: 0.96),
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Text(
                              _mapError!,
                              style: const TextStyle(
                                color: AppTheme.fireRed,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.all(compact ? 12 : 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.place,
                          color: AppTheme.fireRed,
                          size: 18,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: SelectableText(
                            '${_currentLat.toStringAsFixed(6)}, '
                            '${_currentLng.toStringAsFixed(6)}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                        if (_gpsAccuracyMeters != null)
                          Text(
                            'GPS ~${_gpsAccuracyMeters!.round()} m',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Coordinates are an estimate, not guaranteed to be exact. '
                      'Confirm the address and barangay before submitting. '
                      'Map search requires internet.',
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: AppTheme.textMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _zoomBy(double increment) async {
    final map = _map;
    if (map == null) return;
    final camera = await map.getCameraState();
    await map.easeTo(
      CameraOptions(zoom: (camera.zoom + increment).clamp(3.0, 20.0)),
      MapAnimationOptions(duration: 250),
    );
  }
}

class _MapControl extends StatelessWidget {
  const _MapControl({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(8),
      elevation: 2,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon),
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      ),
    );
  }
}

class _LocationSuggestion {
  const _LocationSuggestion({
    required this.mapboxId,
    required this.sessionToken,
    required this.name,
    required this.placeName,
    required this.latitude,
    required this.longitude,
    required this.featureType,
    required this.suggestedBarangay,
  });

  final String mapboxId;
  final String sessionToken;
  final String name;
  final String placeName;
  final double? latitude;
  final double? longitude;
  final String featureType;
  final String suggestedBarangay;

  bool get isAddress => featureType == 'address' || featureType == 'street';

  String get secondaryText => placeName == name
      ? 'Tap to select this place'
      : placeName.replaceFirst('$name, ', '');

  static _LocationSuggestion? fromJson(
    Map<String, dynamic> suggestion,
    String sessionToken,
  ) {
    final mapboxId = suggestion['mapbox_id'] as String?;
    final name =
        (suggestion['name_preferred'] as String?) ??
        (suggestion['name'] as String?);
    final placeFormatted = suggestion['place_formatted'] as String?;
    if (mapboxId == null || name == null) {
      return null;
    }
    return _LocationSuggestion(
      mapboxId: mapboxId,
      sessionToken: sessionToken,
      name: name,
      placeName:
          (suggestion['full_address'] as String?) ??
          '$name${placeFormatted?.isNotEmpty == true ? ', $placeFormatted' : ''}',
      latitude: null,
      longitude: null,
      featureType: suggestion['feature_type'] as String? ?? '',
      suggestedBarangay: _matchKnownBarangay(suggestion['context']),
    );
  }

  static _LocationSuggestion? fromRetrievedFeature(
    Map<String, dynamic> feature,
    String sessionToken,
  ) {
    final properties = feature['properties'];
    final geometry = feature['geometry'];
    if (properties is! Map<String, dynamic> ||
        geometry is! Map<String, dynamic>) {
      return null;
    }
    final mapboxId = properties['mapbox_id'] as String?;
    final name =
        (properties['name_preferred'] as String?) ??
        (properties['name'] as String?);
    final coordinates = geometry['coordinates'];
    double? longitude;
    double? latitude;
    if (coordinates is List && coordinates.length >= 2) {
      longitude = (coordinates[0] as num?)?.toDouble();
      latitude = (coordinates[1] as num?)?.toDouble();
    }
    final propertiesCoordinates = properties['coordinates'];
    if ((longitude == null || latitude == null) &&
        propertiesCoordinates is Map<String, dynamic>) {
      longitude ??= (propertiesCoordinates['longitude'] as num?)?.toDouble();
      latitude ??= (propertiesCoordinates['latitude'] as num?)?.toDouble();
    }
    if (mapboxId == null ||
        name == null ||
        latitude == null ||
        longitude == null ||
        !latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      return null;
    }
    final placeFormatted = properties['place_formatted'] as String?;
    return _LocationSuggestion(
      mapboxId: mapboxId,
      sessionToken: sessionToken,
      name: name,
      placeName:
          (properties['full_address'] as String?) ??
          '$name${placeFormatted?.isNotEmpty == true ? ', $placeFormatted' : ''}',
      latitude: latitude,
      longitude: longitude,
      featureType: properties['feature_type'] as String? ?? '',
      suggestedBarangay: _matchKnownBarangay(properties['context']),
    );
  }

  static String _matchKnownBarangay(dynamic rawContext) {
    if (rawContext is! Map<String, dynamic>) return '';
    for (final key in ['neighborhood', 'locality', 'district']) {
      final layer = rawContext[key];
      if (layer is! Map<String, dynamic>) continue;
      final name = (layer['name'] as String?)?.trim().toLowerCase();
      if (name == null || name.isEmpty) continue;
      for (final barangay in AppConstants.barangays) {
        if (barangay.toLowerCase().endsWith(name)) return barangay;
      }
    }
    return '';
  }
}

class _MapSearchException implements Exception {
  const _MapSearchException(this.statusCode);

  final int statusCode;
}
