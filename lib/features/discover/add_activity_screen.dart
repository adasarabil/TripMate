import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app/step22_routes.dart';
import '../../data/places_store.dart' show PlacesStore;
import '../../data/trip_store.dart';
import '../../ui/app_theme.dart';
import 'discover_common.dart';

class AddActivityScreen extends StatefulWidget {
  const AddActivityScreen({super.key, required this.args});

  final ActivityArgs args;

  @override
  State<AddActivityScreen> createState() => _AddActivityScreenState();
}

class _AddActivityScreenState extends State<AddActivityScreen> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _location = TextEditingController();
  final _note = TextEditingController();
  final _timeText = TextEditingController();
  DateTime? _day;
  TimeOfDay? _time;
  var _submitted = false;
  var _saving = false;

  bool get _isEditing => widget.args.activity != null;

  @override
  void initState() {
    super.initState();
    _day = DateUtils.dateOnly(widget.args.day);
    final existing = widget.args.activity;
    if (existing != null) {
      _time = TimeOfDay.fromDateTime(existing.start);
      _timeText.text = DiscoverFormat.time(existing.start);
      _title.text = existing.title;
      _location.text = existing.location ?? '';
      _note.text = existing.note ?? '';
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _location.dispose();
    _note.dispose();
    _timeText.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _time ?? const TimeOfDay(hour: 9, minute: 0),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _time = picked;
      _timeText.text = DiscoverFormat.time(
        DateTime(2000, 1, 1, picked.hour, picked.minute),
      );
    });
  }

  Future<void> _submit(List<DateTime> days) async {
    if (_saving) return;
    setState(() => _submitted = true);
    if (!_formKey.currentState!.validate()) return;
    final day = _day!;
    final time = _time!;
    if (!days.contains(day)) return;

    setState(() => _saving = true);
    final store = context.read<PlacesStore>();
    final start = DateTime(
      day.year,
      day.month,
      day.day,
      time.hour,
      time.minute,
    );
    final existing = widget.args.activity;
    final saved = await runWithFeedback(
      context,
      () => existing == null
          ? store.addActivity(
              tripId: widget.args.tripId,
              stopId: widget.args.stopId,
              start: start,
              title: _title.text,
              location: _location.text,
              note: _note.text,
            )
          : store.updateActivity(
              existing.copyWith(
                start: start,
                title: _title.text,
                location: _location.text,
                note: _note.text,
              ),
            ),
      success: existing == null ? 'Activity added.' : 'Activity updated.',
    );
    if (!mounted) return;
    if (!saved) {
      setState(() => _saving = false);
      return;
    }
    FocusScope.of(context).unfocus();
    Navigator.pop(context, day);
  }

  @override
  Widget build(BuildContext context) {
    final trip = context.select(
      (TripStore store) => store.byId(widget.args.tripId),
    );
    final stop = findStop(trip, widget.args.stopId);
    if (stop == null) {
      return const UnavailableScreen(
        message: 'This city stop is no longer part of the trip.',
      );
    }
    final days = stopDays(stop);
    final day = days.contains(_day) ? _day : null;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Edit Activity' : 'Add Activity'),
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
                Text(
                  '${stop.name} · '
                  '${DiscoverFormat.dateRange(stop.arrival, stop.departure)}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                DropdownButtonFormField<DateTime>(
                  key: ValueKey('activity-day:${days.first}-${days.last}'),
                  initialValue: day,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Day'),
                  items: [
                    for (final (index, value) in days.indexed)
                      DropdownMenuItem(
                        value: value,
                        child: Text(
                          'Day ${index + 1} · '
                          '${DiscoverFormat.shortDate(value)}',
                        ),
                      ),
                  ],
                  validator: (value) => value == null || !days.contains(value)
                      ? 'Please choose a day of this stop'
                      : null,
                  onChanged: _saving
                      ? null
                      : (value) => setState(() => _day = value),
                ),
                const SizedBox(height: AppSpacing.lg),
                TextFormField(
                  key: const Key('activity-time'),
                  controller: _timeText,
                  readOnly: true,
                  decoration: const InputDecoration(
                    labelText: 'Time',
                    hintText: 'Choose a time',
                    suffixIcon: Icon(Icons.schedule, size: 18),
                  ),
                  onTap: _saving ? null : _pickTime,
                  validator: (_) =>
                      _time == null ? 'Please choose a time' : null,
                ),
                const SizedBox(height: AppSpacing.lg),
                TextFormField(
                  key: const Key('activity-title'),
                  controller: _title,
                  enabled: !_saving,
                  decoration: const InputDecoration(labelText: 'Title'),
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.next,
                  validator: (value) => (value ?? '').trim().isEmpty
                      ? 'Please enter a title'
                      : null,
                ),
                const SizedBox(height: AppSpacing.lg),
                TextFormField(
                  key: const Key('activity-location'),
                  controller: _location,
                  enabled: !_saving,
                  decoration: InputDecoration(
                    labelText: 'Location (optional)',
                    helperText: stop.hotelAddress.isEmpty
                        ? null
                        : 'Tap the pin to use the hotel address.',
                    suffixIcon: stop.hotelAddress.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Use hotel address',
                            icon: const Icon(
                              Icons.location_on_outlined,
                              size: 18,
                            ),
                            onPressed: _saving
                                ? null
                                : () => _location.text = stop.hotelAddress,
                          ),
                  ),
                  textInputAction: TextInputAction.next,
                ),
                const SizedBox(height: AppSpacing.lg),
                TextFormField(
                  key: const Key('activity-note'),
                  controller: _note,
                  enabled: !_saving,
                  decoration: const InputDecoration(
                    labelText: 'Note (optional)',
                  ),
                  minLines: 2,
                  maxLines: 4,
                ),
                const SizedBox(height: AppSpacing.xl),
                FilledButton(
                  onPressed: _saving ? null : () => _submit(days),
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
                            Text(_isEditing ? 'Saving...' : 'Adding...'),
                          ],
                        )
                      : Text(_isEditing ? 'Save Changes' : 'Add to Itinerary'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
