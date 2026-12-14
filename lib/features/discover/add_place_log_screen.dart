import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app/step22_routes.dart';
import '../../data/auth_provider.dart';
import '../../data/places_store.dart' show PlacesStore;
import '../../data/trip_store.dart';
import '../../models/models.dart';
import '../../ui/app_feedback.dart';
import '../../ui/app_theme.dart';
import 'discover_common.dart';

class AddPlaceLogScreen extends StatefulWidget {
  const AddPlaceLogScreen({super.key, required this.args});

  final PlaceFormArgs args;

  @override
  State<AddPlaceLogScreen> createState() => _AddPlaceLogScreenState();
}

class _AddPlaceLogScreenState extends State<AddPlaceLogScreen> {
  final _formKey = GlobalKey<FormState>();
  late final PlaceLog? _editing = widget.args.log;
  late final _name = TextEditingController(
    text: _editing?.name ?? widget.args.place?.name,
  );
  late final _note = TextEditingController(text: _editing?.note);
  late final _location = TextEditingController(text: _editing?.location);
  late String? _stopId = widget.args.stopId;
  late var _type = _editing?.type ?? widget.args.place?.type ?? PlaceType.food;
  late int? _rating = _editing?.rating;
  var _submitted = false;
  var _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    _location.dispose();
    super.dispose();
  }

  void _useHotelLocation(String hotelAddress) {
    _location.text = 'Near $hotelAddress';
  }

  Future<void> _submit() async {
    if (_saving) return;
    setState(() => _submitted = true);
    if (!_formKey.currentState!.validate()) return;
    final trip = context.read<TripStore>().byId(widget.args.tripId);
    final stop = findStop(trip, _stopId);
    if (stop == null) return;

    final editing = _editing;
    final authorId = context.read<AuthProvider>().currentUid;
    if (editing == null && (authorId == null || authorId.isEmpty)) {
      showAppSnackBar(
        context,
        'Please sign in to save a place log.',
        isError: true,
      );
      return;
    }

    setState(() => _saving = true);
    final store = context.read<PlacesStore>();
    final saved = await runWithFeedback(
      context,
      () => editing == null
          ? store.addLog(
              tripId: widget.args.tripId,
              stopId: stop.id,
              name: _name.text,
              type: _type,
              rating: _rating!,
              authorId: authorId!,
              placeId: widget.args.place?.id,
              note: _note.text,
              location: _location.text,
            )
          : store.updateLog(
              editing,
              stopId: stop.id,
              name: _name.text,
              type: _type,
              rating: _rating!,
              note: _note.text,
              location: _location.text,
            ),
      success: editing == null ? 'Place log saved.' : 'Place log updated.',
    );
    if (!mounted) return;
    if (!saved) {
      setState(() => _saving = false);
      return;
    }
    FocusScope.of(context).unfocus();
    Navigator.pop(context, stop.id);
  }

  @override
  Widget build(BuildContext context) {
    final trip = context.select(
      (TripStore store) => store.byId(widget.args.tripId),
    );
    if (trip == null) return const UnavailableScreen();
    final stops = trip.stops;
    final stop = findStop(trip, _stopId);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(_editing == null ? 'Add Place Log' : 'Edit Place Log'),
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.page,
            AppSpacing.lg,
            AppSpacing.page,
            AppSpacing.xl,
          ),
          child: Form(
            key: _formKey,
            autovalidateMode: _submitted
                ? AutovalidateMode.onUserInteraction
                : AutovalidateMode.disabled,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  key: ValueKey('log-stop:${stops.map((s) => s.id).join(',')}'),
                  initialValue: stop?.id,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'City stop'),
                  hint: const Text('Choose a city'),
                  items: [
                    for (final s in stops)
                      DropdownMenuItem(value: s.id, child: Text(s.name)),
                  ],
                  validator: (value) => findStop(trip, value) == null
                      ? 'Please choose a city'
                      : null,
                  onChanged: _saving
                      ? null
                      : (value) => setState(() => _stopId = value),
                ),
                const SizedBox(height: AppSpacing.lg),
                TextFormField(
                  key: const Key('log-name'),
                  controller: _name,
                  enabled: !_saving,
                  decoration: const InputDecoration(labelText: 'Place name'),
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  validator: (value) => (value ?? '').trim().isEmpty
                      ? 'Please enter a place name'
                      : null,
                ),
                const SizedBox(height: AppSpacing.lg),
                Text('Type', style: theme.textTheme.labelLarge),
                const SizedBox(height: AppSpacing.sm),
                SegmentedButton<PlaceType>(
                  showSelectedIcon: false,
                  segments: [
                    for (final type in PlaceType.values)
                      ButtonSegment(
                        value: type,
                        enabled: !_saving,
                        label: Text(type.label),
                      ),
                  ],
                  selected: {_type},
                  onSelectionChanged: _saving
                      ? null
                      : (selection) => setState(() => _type = selection.first),
                ),
                const SizedBox(height: AppSpacing.lg),
                _RatingField(
                  value: _rating,
                  onChanged: (value) {
                    if (!_saving) setState(() => _rating = value);
                  },
                ),
                const SizedBox(height: AppSpacing.lg),
                TextFormField(
                  key: const Key('log-note'),
                  controller: _note,
                  enabled: !_saving,
                  decoration: const InputDecoration(
                    labelText: 'Note (optional)',
                  ),
                  minLines: 2,
                  maxLines: 4,
                ),
                const SizedBox(height: AppSpacing.lg),
                TextFormField(
                  key: const Key('log-location'),
                  controller: _location,
                  enabled: !_saving,
                  decoration: InputDecoration(
                    labelText: 'Location (optional)',
                    suffixIcon: stop == null || stop.hotelAddress.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Use hotel address',
                            icon: const Icon(Icons.my_location, size: 18),
                            onPressed: _saving
                                ? null
                                : () => _useHotelLocation(stop.hotelAddress),
                          ),
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),
                FilledButton(
                  onPressed: _saving ? null : _submit,
                  child: _saving
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: theme.colorScheme.onPrimary,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            const Text('Saving...'),
                          ],
                        )
                      : Text(_editing == null ? 'Save Log' : 'Save Changes'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RatingField extends StatelessWidget {
  const _RatingField({required this.value, required this.onChanged});

  final int? value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FormField<int>(
      validator: (_) => value == null ? 'Please choose a rating' : null,
      builder: (field) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Rating', style: theme.textTheme.labelLarge),
          Row(
            children: [
              for (var star = 1; star <= 5; star++)
                IconButton(
                  tooltip: '$star ${star == 1 ? 'star' : 'stars'}',
                  isSelected: (value ?? 0) >= star,
                  onPressed: () {
                    onChanged(star);
                    field.didChange(star);
                  },
                  icon: const Icon(Icons.star_border),
                  selectedIcon: const Icon(Icons.star),
                ),
            ],
          ),
          if (field.errorText != null)
            Text(
              field.errorText!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
        ],
      ),
    );
  }
}
