import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../models/models.dart';
import '../../ui/app_feedback.dart';
import '../../ui/app_theme.dart';

final _invitePattern = RegExp(r'\bTRP-[A-Z0-9]{4,8}\b');

/// The invite code inside a scanned QR value, upper-cased, or null when the
/// value holds none. Accepts the bare code and text or links around it, such
/// as "Join with TRP-4K9X".
String? inviteCodeFromScan(String? raw) {
  if (raw == null) return null;
  return _invitePattern.firstMatch(raw.trim().toUpperCase())?.group(0);
}

/// Opens the camera and returns the scanned invite code, or null when the
/// user goes back. Join Group calls it; tests replace it, as there is no
/// camera there.
Future<String?> Function(BuildContext context) scanInviteCode = (context) =>
    Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const ScanInviteScreen()),
    );

/// Bottom sheet with the group's invite code as a QR code, for a friend to
/// scan from Join Group.
class InviteQrSheet extends StatelessWidget {
  const InviteQrSheet({super.key, required this.group});

  final Group group;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.page,
          0,
          AppSpacing.page,
          AppSpacing.page,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Scan to join',
              style: theme.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Ask a friend to open Join Group and tap Scan QR code.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.lg),
            // Dark modules on white scan reliably in both themes.
            DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: theme.colorScheme.outlineVariant),
              ),
              child: QrImageView(
                key: const Key('invite-qr'),
                data: group.inviteCode,
                size: 220,
                backgroundColor: Colors.white,
                padding: const EdgeInsets.all(AppSpacing.lg),
                semanticsLabel: 'QR code for invite code ${group.inviteCode}',
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              group.inviteCode,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: 1.5,
              ),
            ),
            Text(
              group.name,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

/// Full-screen camera that pops with the first invite code it reads.
class ScanInviteScreen extends StatefulWidget {
  const ScanInviteScreen({super.key});

  @override
  State<ScanInviteScreen> createState() => _ScanInviteScreenState();
}

class _ScanInviteScreenState extends State<ScanInviteScreen> {
  final _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  var _done = false;
  String? _lastRejected;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done) return;
    for (final barcode in capture.barcodes) {
      final code = inviteCodeFromScan(barcode.rawValue);
      if (code != null) {
        _done = true;
        Navigator.pop(context, code);
        return;
      }
    }
    final raw = capture.barcodes.firstOrNull?.rawValue;
    if (raw != null && raw != _lastRejected) {
      _lastRejected = raw;
      showAppSnackBar(
        context,
        'This QR code is not a TripMate invite.',
        isError: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Scan invite QR')),
      body: MobileScanner(
        controller: _controller,
        onDetect: _onDetect,
        errorBuilder: (context, error) => _ScannerError(error: error),
        overlayBuilder: (context, constraints) => const _ScanFrame(),
      ),
    );
  }
}

class _ScanFrame extends StatelessWidget {
  const _ScanFrame();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          width: 240,
          height: 240,
          decoration: BoxDecoration(
            border: Border.all(color: Colors.white, width: 3),
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: Colors.black54,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            'Point the camera at a TripMate invite QR code.',
            style: theme.textTheme.bodyMedium?.copyWith(color: Colors.white),
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }
}

class _ScannerError extends StatelessWidget {
  const _ScannerError({required this.error});

  final MobileScannerException error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final message = error.errorCode == MobileScannerErrorCode.permissionDenied
        ? 'Camera access is off. Allow it in your phone settings, or enter '
              'the code by hand.'
        : 'The camera is not available right now. Enter the code by hand '
              'instead.';
    return ColoredBox(
      color: theme.colorScheme.surface,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.page),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.no_photography_outlined,
                size: 40,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                message,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.lg),
              FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Enter code instead'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
