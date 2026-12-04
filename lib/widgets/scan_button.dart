import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../models/isbn_identifier.dart';

const _switchToManualSentinel = '__switch_to_manual__';

class ScanButton extends StatelessWidget {
  const ScanButton({
    super.key,
    required this.onAddBook,
    this.showAddedSnackBar = true,
  });

  final ValueChanged<String> onAddBook;
  final bool showAddedSnackBar;

  Future<void> _scanBarcode(BuildContext context) async {
    final barcode = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const _BarcodeScannerScreen()),
    );
    if (!context.mounted || barcode == null) return;
    if (barcode == _switchToManualSentinel) {
      await _enterManually(context);
      return;
    }
    _accept(context, barcode);
  }

  Future<void> _enterManually(BuildContext context) async {
    final value = await showDialog<String>(
      context: context,
      builder: (_) => const _ManualIsbnDialog(),
    );
    if (!context.mounted || value == null) return;
    _accept(context, value);
  }

  void _accept(BuildContext context, String value) {
    final identifier = IsbnIdentifier.tryParse(value);
    if (identifier == null || !identifier.isIsbn) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('That is not a valid ISBN. No book was added.'),
        ),
      );
      return;
    }

    onAddBook(identifier.canonicalValue);
    if (showAddedSnackBar) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Added ISBN ${identifier.canonicalValue}')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: 'Add a book',
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 560;
          final scanButton = FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size(double.infinity, 64),
              textStyle: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
            onPressed: () => _scanBarcode(context),
            icon: const Icon(Icons.qr_code_scanner, size: 30),
            label: const Text('Scan ISBN barcode'),
          );
          final typeButton = OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(double.infinity, 60),
              textStyle: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
              ),
            ),
            onPressed: () => _enterManually(context),
            icon: const Icon(Icons.keyboard_alt_outlined, size: 28),
            label: const Text('Type ISBN'),
          );

          if (!wide) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [scanButton, const SizedBox(height: 12), typeButton],
            );
          }

          return Row(
            children: [
              Expanded(flex: 3, child: scanButton),
              const SizedBox(width: 12),
              Expanded(flex: 2, child: typeButton),
            ],
          );
        },
      ),
    );
  }
}

class _ManualIsbnDialog extends StatefulWidget {
  const _ManualIsbnDialog();

  @override
  State<_ManualIsbnDialog> createState() => _ManualIsbnDialogState();
}

class _ManualIsbnDialogState extends State<_ManualIsbnDialog> {
  final _controller = TextEditingController();
  bool _submittedInvalid = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  IsbnIdentifier? get _parsed {
    final candidate = IsbnIdentifier.tryParse(_controller.text);
    return candidate != null && candidate.isIsbn ? candidate : null;
  }

  String get _compactInput =>
      _controller.text.trim().toUpperCase().replaceAll(RegExp(r'[\s-]'), '');

  void _submit() {
    final valid = _parsed;
    if (valid == null) {
      setState(() => _submittedInvalid = true);
      return;
    }
    Navigator.of(context).pop(valid.canonicalValue);
  }

  void _appendX() {
    final text = _controller.text;
    if (!text.toUpperCase().endsWith('X')) {
      _controller.value = TextEditingValue(
        text: '${text}X',
        selection: TextSelection.collapsed(offset: text.length + 1),
      );
      setState(() => _submittedInvalid = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final parsed = _parsed;
    final compact = _compactInput;
    final colorScheme = Theme.of(context).colorScheme;
    final looksWrongLength = compact.length == 10 || compact.length >= 13;

    final String helperText;
    final Color statusColor;
    final IconData statusIcon;
    if (parsed != null) {
      helperText = 'Valid ISBN: ${parsed.canonicalValue}';
      statusColor = const Color(0xFF174D27);
      statusIcon = Icons.check_circle;
    } else if (_submittedInvalid || looksWrongLength) {
      helperText =
          'Not a valid ISBN yet. Double-check the digits (10 or 13 characters).';
      statusColor = colorScheme.error;
      statusIcon = Icons.error_outline;
    } else if (compact.isEmpty) {
      helperText = 'Type the 10- or 13-digit ISBN printed near the barcode.';
      statusColor = colorScheme.onSurfaceVariant;
      statusIcon = Icons.info_outline;
    } else {
      helperText =
          'Entered ${compact.length} digits (ISBN is 10 or 13 digits).';
      statusColor = colorScheme.onSurfaceVariant;
      statusIcon = Icons.edit_outlined;
    }

    return AlertDialog(
      title: const Text('Type ISBN'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _controller,
                autofocus: true,
                keyboardType: TextInputType.text,
                textCapitalization: TextCapitalization.characters,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.0,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9xX\-\s]')),
                ],
                decoration: InputDecoration(
                  labelText: 'ISBN-10 or ISBN-13',
                  hintText: '9780747532743',
                  suffixIcon: compact.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear ISBN',
                          onPressed: () {
                            _controller.clear();
                            setState(() => _submittedInvalid = false);
                          },
                          icon: const Icon(Icons.clear),
                        ),
                ),
                onChanged: (_) => setState(() => _submittedInvalid = false),
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(statusIcon, size: 22, color: statusColor),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      helperText,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: statusColor,
                      ),
                    ),
                  ),
                ],
              ),
              if (compact.length == 9 && parsed == null) ...[
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton(
                    onPressed: _appendX,
                    child: const Text('Add “X” (ISBN-10 check digit)'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Add book')),
      ],
    );
  }
}

class _BarcodeScannerScreen extends StatefulWidget {
  const _BarcodeScannerScreen();

  @override
  State<_BarcodeScannerScreen> createState() => _BarcodeScannerScreenState();
}

class _BarcodeScannerScreenState extends State<_BarcodeScannerScreen> {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    facing: CameraFacing.back,
    formats: const [BarcodeFormat.ean13],
  );

  bool _handled = false;
  String? _lastInvalid;

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_handled) return;

    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue;
      if (value == null) continue;
      final identifier = IsbnIdentifier.tryParse(value);
      if (identifier == null || !identifier.isIsbn) {
        if (_lastInvalid != value && mounted) {
          _lastInvalid = value;
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              const SnackBar(
                content: Text(
                  'That barcode is not a book ISBN. Try the 978/979 barcode on the back cover.',
                ),
              ),
            );
        }
        continue;
      }

      _handled = true;
      unawaited(HapticFeedback.mediumImpact());
      await _controller.stop();
      if (mounted) Navigator.of(context).pop(identifier.canonicalValue);
      return;
    }
  }

  @override
  void dispose() {
    unawaited(_controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: (context, error) => ColoredBox(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.no_photography_outlined,
                        size: 56,
                        color: Theme.of(context).colorScheme.onErrorContainer,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'The camera could not start. Check camera permission, or type the ISBN instead.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: Theme.of(context).colorScheme.onErrorContainer,
                        ),
                      ),
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        onPressed: () =>
                            Navigator.of(context).pop(_switchToManualSentinel),
                        icon: const Icon(Icons.keyboard_alt_outlined),
                        label: const Text('Type ISBN instead'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          IgnorePointer(
            child: Center(
              child: Container(
                width: 310,
                height: 190,
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.white, width: 4),
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.8),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        'Hold the book barcode inside the white frame.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const Spacer(),
                  ValueListenableBuilder<MobileScannerState>(
                    valueListenable: _controller,
                    builder: (context, state, _) {
                      final torchOn = state.torchState == TorchState.on;
                      final torchAvailable =
                          state.torchState != TorchState.unavailable;
                      return Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          FilledButton.icon(
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.close),
                            label: const Text('Cancel'),
                          ),
                          if (torchAvailable)
                            FilledButton.icon(
                              style: torchOn
                                  ? FilledButton.styleFrom(
                                      backgroundColor: const Color(0xFFFFD54F),
                                      foregroundColor: Colors.black,
                                    )
                                  : null,
                              onPressed: _controller.toggleTorch,
                              icon: Icon(
                                torchOn
                                    ? Icons.flashlight_on
                                    : Icons.flashlight_off_outlined,
                              ),
                              label: Text(torchOn ? 'Light: On' : 'Light: Off'),
                            ),
                        ],
                      );
                    },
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
