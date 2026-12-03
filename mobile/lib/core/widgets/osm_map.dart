import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../location/location_service.dart';
import '../theme/tokens.dart';
import 'states.dart';

/// OpenStreetMap raster tiles: free, no API key. The OSM tile policy
/// (https://operations.osmfoundation.org/policies/tiles) allows light use with a real
/// User-Agent and visible attribution, which fits a demo. A heavier deployment should point
/// this at another tile provider: --dart-define=MAP_TILE_URL=https://.../{z}/{x}/{y}.png
const _tileUrl = String.fromEnvironment('MAP_TILE_URL', defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png');

TileLayer osmTiles() => TileLayer(urlTemplate: _tileUrl, userAgentPackageName: 'dev.localcart.localcart', maxZoom: 19);

Widget osmAttribution() => SimpleAttributionLayer.singleLink(
  text: '© OpenStreetMap contributors',
  onTap: () => launchUrl(Uri.parse('https://www.openstreetmap.org/copyright')),
);

/// "Move the map under the pin" location picker used by the address form.
class LocationPicker extends ConsumerStatefulWidget {
  const LocationPicker({super.key, required this.initial, required this.onChanged});
  final LatLng? initial;
  final ValueChanged<LatLng> onChanged;

  @override
  ConsumerState<LocationPicker> createState() => _LocationPickerState();
}

class _LocationPickerState extends ConsumerState<LocationPicker> {
  final _map = MapController();
  bool _locating = false;
  late bool _hasPoint = widget.initial != null;

  Future<void> _useMyLocation() async {
    setState(() => _locating = true);
    try {
      final here = await ref.read(locationServiceProvider).current();
      _map.move(here, 17);
      widget.onChanged(here);
      setState(() => _hasPoint = true);
    } on LocationException catch (e) {
      if (!mounted) return;
      if (e.problem == LocationProblem.deniedForever) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.problem.message),
            action: SnackBarAction(
              label: 'Settings',
              onPressed: () => ref.read(locationServiceProvider).openSettings(),
            ),
          ),
        );
      } else {
        showAppSnack(context, e.problem.message, error: true);
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(Radii.md),
          child: SizedBox(
            height: 200,
            child: Stack(
              children: [
                FlutterMap(
                  mapController: _map,
                  options: MapOptions(
                    initialCenter: widget.initial ?? bengaluru,
                    initialZoom: widget.initial == null ? 12 : 17,
                    interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
                    onPositionChanged: (camera, hasGesture) {
                      if (!hasGesture) return;
                      widget.onChanged(camera.center);
                      if (!_hasPoint) setState(() => _hasPoint = true);
                    },
                  ),
                  children: [osmTiles(), osmAttribution()],
                ),
                // The pin stays in the middle; the map moves underneath it.
                const IgnorePointer(
                  child: Center(
                    child: Padding(
                      padding: EdgeInsets.only(bottom: 36),
                      child: Icon(Icons.location_on_rounded, size: 40, color: AppColors.danger),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: Space.xs),
        Row(
          children: [
            Expanded(
              child: Text(
                _hasPoint ? 'Pin set. Drag the map to fine-tune.' : 'Drag the map to your door, or use GPS.',
                style: AppText.caption,
              ),
            ),
            TextButton.icon(
              key: const Key('use-my-location'),
              onPressed: _locating ? null : _useMyLocation,
              icon: _locating
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.my_location_rounded, size: 18),
              label: const Text('Use my location'),
            ),
          ],
        ),
      ],
    );
  }
}

/// Read-only map with the store and the delivery point, used on order pages.
class DeliveryMap extends StatelessWidget {
  const DeliveryMap({super.key, required this.store, required this.destination});
  final LatLng store;
  final LatLng destination;

  @override
  Widget build(BuildContext context) {
    final km = distanceKm(store, destination);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 180,
            child: FlutterMap(
              options: MapOptions(
                initialCameraFit: CameraFit.coordinates(
                  coordinates: [store, destination],
                  padding: const EdgeInsets.all(40),
                  maxZoom: 16,
                ),
                interactionOptions: const InteractionOptions(flags: InteractiveFlag.pinchZoom | InteractiveFlag.drag),
              ),
              children: [
                osmTiles(),
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: [store, destination],
                      color: AppColors.brand,
                      strokeWidth: 3,
                      pattern: StrokePattern.dashed(segments: const [8, 6]),
                    ),
                  ],
                ),
                MarkerLayer(
                  markers: [
                    Marker(
                      point: store,
                      width: 36,
                      height: 36,
                      child: const _MapPin(icon: Icons.storefront_rounded, color: AppColors.brand),
                    ),
                    Marker(
                      point: destination,
                      width: 36,
                      height: 36,
                      child: const _MapPin(icon: Icons.home_rounded, color: AppColors.danger),
                    ),
                  ],
                ),
                osmAttribution(),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.sm),
            child: Text('${km.toStringAsFixed(1)} km from the store (straight line)', style: AppText.caption),
          ),
        ],
      ),
    );
  }
}

class _MapPin extends StatelessWidget {
  const _MapPin({required this.icon, required this.color});
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(color: Colors.white, width: 2),
      boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 4)],
    ),
    child: Icon(icon, color: Colors.white, size: 18),
  );
}
