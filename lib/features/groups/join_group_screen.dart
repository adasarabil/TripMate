import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/group_store.dart';
import '../../ui/app_feedback.dart';
import '../../ui/app_theme.dart';
import '../../ui/app_widgets.dart';
import 'groups_common.dart';
import 'invite_qr.dart';

/// 20 · Join Group. Pops with the joined group ID on success.
class JoinGroupScreen extends StatefulWidget {
  const JoinGroupScreen({super.key});

  @override
  State<JoinGroupScreen> createState() => _JoinGroupScreenState();
}

class _JoinGroupScreenState extends State<JoinGroupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _code = TextEditingController();
  String? _serverError;
  var _joined = false;
  var _joining = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _join() async {
    if (_joined || _joining) return;
    setState(() => _serverError = null);
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final store = context.read<GroupStore>();
    final messenger = ScaffoldMessenger.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    setState(() => _joining = true);
    final JoinResult result;
    final String? groupId;
    try {
      (result, groupId) = await store.joinWithCode(_code.text);
    } catch (error) {
      if (mounted) {
        setState(() => _joining = false);
      }
      showAppSnackBarOn(
        messenger,
        groupErrorMessage(error, 'Could not join the group. Please try again.'),
        isError: true,
        colorScheme: colorScheme,
      );
      return;
    }
    if (!mounted) return;
    setState(() => _joining = false);
    switch (result) {
      case JoinResult.notFound:
        setState(() => _serverError = 'No group found with this code');
      case JoinResult.alreadyMember:
        final name = store.byId(groupId!)?.name ?? 'this group';
        setState(() => _serverError = 'You are already a member of $name');
      case JoinResult.joined:
        _joined = true;
        final name = store.byId(groupId!)?.name ?? 'the group';
        showAppSnackBarOn(
          messenger,
          'You joined $name.',
          colorScheme: colorScheme,
        );
        Navigator.pop(context, groupId);
    }
  }

  Future<void> _scan() async {
    if (_joined || _joining) return;
    final code = await scanInviteCode(context);
    if (code == null || !mounted) return;
    _code.text = code;
    setState(() => _serverError = null);
    await _join();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Join Group')),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.page),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 200),
                  child: AspectRatio(
                    aspectRatio: 4 / 3,
                    child: Image.asset(
                      AppAssets.joinGroup,
                      fit: BoxFit.contain,
                      semanticLabel: 'Friends joining a trip group',
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),
                Text(
                  'Got an invite code?',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall?.copyWith(fontSize: 21),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Enter the code a friend shared with you to join their '
                  'travel group.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),
                TextFormField(
                  controller: _code,
                  enabled: !_joining,
                  autocorrect: false,
                  textCapitalization: TextCapitalization.characters,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    labelText: 'Invite code',
                    hintText: 'TRP-XXXX',
                    errorText: _serverError,
                  ),
                  validator: (value) =>
                      GroupStore.normalizeCode(value ?? '').isEmpty
                      ? 'Enter an invite code'
                      : null,
                  onChanged: (_) {
                    if (_serverError != null) {
                      setState(() => _serverError = null);
                    }
                  },
                  onFieldSubmitted: (_) => _join(),
                ),
                const SizedBox(height: AppSpacing.lg),
                FilledButton(
                  onPressed: _joining ? null : _join,
                  child: _joining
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
                            const Text('Joining...'),
                          ],
                        )
                      : const Text('Join Group'),
                ),
                const SizedBox(height: AppSpacing.sm),
                OutlinedButton.icon(
                  onPressed: _joining ? null : _scan,
                  icon: const Icon(Icons.qr_code_scanner, size: 18),
                  label: const Text('Scan QR code'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
