import 'package:material_ui/material_ui.dart';

import '../../data/poll_store.dart';
import '../../ui/app_theme.dart';

/// What the new poll form returns.
typedef NewPollInput = ({String question, List<String> options});

/// Form for a new poll: one question and 2 to [PollStore.maxOptions]
/// options. Returns a [NewPollInput] when saved.
class NewPollScreen extends StatefulWidget {
  const NewPollScreen({super.key});

  @override
  State<NewPollScreen> createState() => _NewPollScreenState();
}

class _NewPollScreenState extends State<NewPollScreen> {
  final _formKey = GlobalKey<FormState>();
  final _question = TextEditingController();
  final _options = [TextEditingController(), TextEditingController()];
  var _autovalidate = AutovalidateMode.disabled;

  @override
  void dispose() {
    _question.dispose();
    for (final controller in _options) {
      controller.dispose();
    }
    super.dispose();
  }

  void _addOption() {
    if (_options.length >= PollStore.maxOptions) return;
    setState(() => _options.add(TextEditingController()));
  }

  void _removeOption(int index) {
    if (_options.length <= 2) return;
    final removed = _options[index];
    setState(() => _options.removeAt(index));
    // The field still listens to it until the next frame is built.
    WidgetsBinding.instance.addPostFrameCallback((_) => removed.dispose());
  }

  String? _validateOption(int index) {
    final text = _options[index].text.trim();
    if (text.isEmpty) return 'Please fill in this option';
    for (var i = 0; i < index; i++) {
      if (_options[i].text.trim().toLowerCase() == text.toLowerCase()) {
        return 'This option is already in the list';
      }
    }
    return null;
  }

  void _save() {
    setState(() => _autovalidate = AutovalidateMode.onUserInteraction);
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop<NewPollInput>(context, (
      question: _question.text.trim(),
      options: [for (final controller in _options) controller.text.trim()],
    ));
  }

  @override
  Widget build(BuildContext context) {
    final canAdd = _options.length < PollStore.maxOptions;
    return Scaffold(
      appBar: AppBar(title: const Text('New poll')),
      body: SafeArea(
        child: Form(
          key: _formKey,
          autovalidateMode: _autovalidate,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.page,
              AppSpacing.lg,
              AppSpacing.page,
              AppSpacing.xxl,
            ),
            children: [
              TextFormField(
                key: const Key('poll-question'),
                controller: _question,
                autofocus: true,
                maxLength: 160,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Question',
                  hintText: 'Which hostel in Florence?',
                ),
                validator: (text) => (text ?? '').trim().isEmpty
                    ? 'Please enter a question'
                    : null,
              ),
              const SizedBox(height: AppSpacing.sm),
              for (var i = 0; i < _options.length; i++)
                Padding(
                  key: ObjectKey(_options[i]),
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextFormField(
                          key: Key('poll-option-field-$i'),
                          controller: _options[i],
                          maxLength: 80,
                          textInputAction: TextInputAction.next,
                          decoration: InputDecoration(
                            labelText: 'Option ${i + 1}',
                            counterText: '',
                          ),
                          validator: (_) => _validateOption(i),
                        ),
                      ),
                      if (_options.length > 2)
                        IconButton(
                          tooltip: 'Remove option ${i + 1}',
                          onPressed: () => _removeOption(i),
                          icon: const Icon(Icons.close, size: 18),
                        ),
                    ],
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: canAdd ? _addOption : null,
                  icon: const Icon(Icons.add),
                  label: Text(
                    canAdd
                        ? 'Add option'
                        : 'Up to ${PollStore.maxOptions} options',
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
              FilledButton(onPressed: _save, child: const Text('Create poll')),
            ],
          ),
        ),
      ),
    );
  }
}
