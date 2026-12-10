import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';

import '../config/theme.dart';
import '../models/incident_model.dart';

class LiveMapCanvas extends StatefulWidget {
  final List<IncidentModel> incidents;
  final IncidentModel? selectedIncident;
  final Function(IncidentModel) onSelectIncident;
  final bool autoCenterOnSelection;

  const LiveMapCanvas({
    super.key,
    required this.incidents,
    this.selectedIncident,
    required this.onSelectIncident,
    this.autoCenterOnSelection = true,
  });

  @override
  State<LiveMapCanvas> createState() => _LiveMapCanvasState();
}

class _LiveMapCanvasState extends State<LiveMapCanvas> {
  static const _defaultLatitude = 10.7180;
  static const _defaultLongitude = 122.5600;

  MapboxMap? _map;
  late final CameraViewportState _initialViewport;
  final Map<String, Offset> _incidentOffsets = {};
  String _mapStyle = MapboxStyles.MAPBOX_STREETS;
  bool _isProjectingIncidents = false;
  bool _projectionRequested = false;
  String? _mapError;

  @override
  void initState() {
    super.initState();
    final incident = widget.selectedIncident;
    final initialIncident = incident?.hasValidLocation == true
        ? incident
        : null;
    _initialViewport = CameraViewportState(
      center: Point(
        coordinates: Position(
          initialIncident?.longitude ?? _defaultLongitude,
          initialIncident?.latitude ?? _defaultLatitude,
        ),
      ),
      zoom: 12.7,
      pitch: 0,
    );
  }

  @override
  void didUpdateWidget(covariant LiveMapCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldSelectedId = oldWidget.selectedIncident?.id;
    final newSelectedId = widget.selectedIncident?.id;
    if (oldSelectedId != newSelectedId &&
        newSelectedId != null &&
        widget.autoCenterOnSelection) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_focusIncident(widget.selectedIncident!));
      });
    }
    if (!_sameIncidentLocations(oldWidget.incidents, widget.incidents)) {
      unawaited(_updateIncidentOffsets());
    }
  }

  bool _sameIncidentLocations(
    List<IncidentModel> first,
    List<IncidentModel> second,
  ) {
    final firstLocations = first.where((incident) => incident.hasValidLocation);
    final secondLocations = second.where(
      (incident) => incident.hasValidLocation,
    );
    if (firstLocations.length != secondLocations.length) return false;
    for (var index = 0; index < firstLocations.length; index++) {
      final a = firstLocations.elementAt(index);
      final b = secondLocations.elementAt(index);
      if (a.id != b.id ||
          a.latitude != b.latitude ||
          a.longitude != b.longitude) {
        return false;
      }
    }
    return true;
  }

  void _onMapCreated(MapboxMap map) {
    _map = map;
    unawaited(_enableMapGestures(map));
    unawaited(_updateIncidentOffsets());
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
      setState(
        () => _mapError =
            'Map controls could not be enabled. Reload and try again.',
      );
    }
  }

  void _onMapIdle(MapIdleEventData event) {
    unawaited(_updateIncidentOffsets());
  }

  void _onCameraChange(CameraChangedEventData event) {
    unawaited(_updateIncidentOffsets());
  }

  Future<void> _updateIncidentOffsets() async {
    final map = _map;
    if (map == null) return;
    if (_isProjectingIncidents) {
      _projectionRequested = true;
      return;
    }
    _isProjectingIncidents = true;
    try {
      do {
        _projectionRequested = false;
        final incidents = widget.incidents
            .where((incident) => incident.hasValidLocation)
            .toList(growable: false);
        final entries = await Future.wait(
          incidents.map((incident) async {
            final point = await map.pixelForCoordinate(
              Point(
                coordinates: Position(incident.longitude, incident.latitude),
              ),
            );
            return MapEntry(incident.id, Offset(point.x, point.y));
          }),
        );
        if (!mounted) return;
        setState(() {
          _incidentOffsets
            ..clear()
            ..addEntries(entries);
          _mapError = null;
        });
      } while (_projectionRequested);
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _mapError =
            'Incident locations could not be positioned on the map.',
      );
    } finally {
      _isProjectingIncidents = false;
    }
  }

  Future<void> _focusIncident(IncidentModel incident) async {
    final map = _map;
    if (map == null || !incident.hasValidLocation) return;
    try {
      await map.flyTo(
        CameraOptions(
          center: Point(
            coordinates: Position(incident.longitude, incident.latitude),
          ),
          zoom: 15,
          pitch: 0,
        ),
        MapAnimationOptions(duration: 550),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _mapError = 'Could not focus the selected incident.');
    }
  }

  Future<void> _zoomBy(double amount) async {
    final map = _map;
    if (map == null) return;
    try {
      final camera = await map.getCameraState();
      await map.easeTo(
        CameraOptions(zoom: (camera.zoom + amount).clamp(3.0, 20.0)),
        MapAnimationOptions(duration: 250),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _mapError = 'Could not change the map zoom.');
    }
  }

  Future<void> _setMapStyle(String style) async {
    final map = _map;
    if (map == null || _mapStyle == style) return;
    try {
      await map.loadStyleURI(style);
      if (!mounted) return;
      setState(() {
        _mapStyle = style;
        _mapError = null;
      });
      unawaited(_updateIncidentOffsets());
    } catch (error) {
      if (!mounted) return;
      setState(() => _mapError = 'Could not load the selected map style.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedId = widget.selectedIncident?.id;
    final mappedIncidentCount = widget.incidents
        .where((incident) => incident.hasValidLocation)
        .length;
    final incidentsWithoutLocation =
        widget.incidents.length - mappedIncidentCount;

    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Stack(
        fit: StackFit.expand,
        children: [
          MapWidget(
            key: const ValueKey('staff-live-incident-map'),
            styleUri: _mapStyle,
            viewport: _initialViewport,
            gestureRecognizers: {
              Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new),
            },
            onMapCreated: _onMapCreated,
            onCameraChangeListener: _onCameraChange,
            onMapIdleListener: _onMapIdle,
            onMapLoadErrorListener: (_) {
              if (mounted) {
                setState(
                  () => _mapError =
                      'Map tiles could not load. Check your connection.',
                );
              }
            },
          ),
          for (final incident in widget.incidents)
            if (_incidentOffsets[incident.id] case final offset?)
              Positioned(
                left: offset.dx - 20,
                top: offset.dy - 20,
                child: _IncidentPin(
                  incident: incident,
                  isSelected: incident.id == selectedId,
                  onTap: () => widget.onSelectIncident(incident),
                ),
              ),
          Positioned(
            top: 14,
            left: 14,
            child: _MapPill(
              child: Text(
                incidentsWithoutLocation == 0
                    ? '$mappedIncidentCount mapped incident${mappedIncidentCount == 1 ? '' : 's'}'
                    : '$mappedIncidentCount mapped · $incidentsWithoutLocation without location',
                style: const TextStyle(
                  color: AppTheme.citizenPrimary,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          Positioned(
            top: 14,
            right: 14,
            child: _MapPill(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _styleButton('Streets', MapboxStyles.MAPBOX_STREETS),
                  _styleButton('Light', MapboxStyles.LIGHT),
                  _styleButton('Satellite', MapboxStyles.SATELLITE_STREETS),
                ],
              ),
            ),
          ),
          Positioned(
            left: 14,
            bottom: 14,
            child: _MapPill(
              child: Wrap(
                spacing: 10,
                runSpacing: 6,
                children: [
                  _legendItem('Fire', AppTheme.fireRed),
                  _legendItem('Flood', AppTheme.floodBlue),
                  _legendItem('Accident', AppTheme.hazardOrange),
                  _legendItem('Hazard', const Color(0xFFA855F7)),
                ],
              ),
            ),
          ),
          Positioned(
            right: 14,
            bottom: 14,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _MapPill(
                  child: const Text(
                    '© Mapbox © OpenStreetMap',
                    style: TextStyle(color: Color(0xFF64748B), fontSize: 10),
                  ),
                ),
                const SizedBox(height: 8),
                _MapPill(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Zoom in',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => unawaited(_zoomBy(1)),
                        icon: const Icon(Icons.add, size: 20),
                      ),
                      const Divider(height: 1),
                      IconButton(
                        tooltip: 'Zoom out',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => unawaited(_zoomBy(-1)),
                        icon: const Icon(Icons.remove, size: 20),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (_mapError != null)
            Positioned(
              left: 14,
              right: 14,
              top: 58,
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
    );
  }

  Widget _styleButton(String label, String style) {
    final selected = _mapStyle == style;
    return TextButton(
      onPressed: () => unawaited(_setMapStyle(style)),
      style: TextButton.styleFrom(
        minimumSize: const ui.Size(0, 34),
        padding: const EdgeInsets.symmetric(horizontal: 9),
        foregroundColor: selected ? Colors.white : const Color(0xFF475569),
        backgroundColor: selected
            ? AppTheme.citizenPrimary
            : Colors.transparent,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Text(label, style: const TextStyle(fontSize: 11)),
    );
  }

  Widget _legendItem(String label, Color color) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 5),
      Text(
        label,
        style: const TextStyle(
          color: Color(0xFF334155),
          fontSize: 10,
          fontWeight: FontWeight.w600,
        ),
      ),
    ],
  );
}

class _IncidentPin extends StatelessWidget {
  final IncidentModel incident;
  final bool isSelected;
  final VoidCallback onTap;

  const _IncidentPin({
    required this.incident,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = incident.isHighPriority
        ? const Color(0xFFDC2626)
        : incident.categoryColor;
    return Tooltip(
      message: '${incident.category}: ${incident.barangay}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Center(
            child: Container(
              padding: EdgeInsets.all(isSelected ? 8 : 6),
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.white,
                  width: isSelected ? 3 : 2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: color.withValues(alpha: 0.4),
                    blurRadius: isSelected ? 14 : 7,
                    spreadRadius: isSelected ? 2 : 0,
                  ),
                ],
              ),
              child: Icon(
                incident.categoryIcon,
                color: Colors.white,
                size: isSelected ? 18 : 15,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MapPill extends StatelessWidget {
  final Widget child;

  const _MapPill({required this.child});

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white.withValues(alpha: 0.96),
    elevation: 2,
    borderRadius: BorderRadius.circular(10),
    child: Padding(padding: const EdgeInsets.all(6), child: child),
  );
}
