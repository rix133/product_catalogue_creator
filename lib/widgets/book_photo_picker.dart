import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/book_photo.dart';
import '../services/book_photo_service.dart';

typedef SaveBookPhoto = FutureOr<void> Function(BookPhoto photo);
typedef RemoveBookPhoto = FutureOr<void> Function(BookPhoto photo);

/// Screen-agnostic controls and gallery for photos of one physical book copy.
class BookPhotoPicker extends StatefulWidget {
  const BookPhotoPicker({
    super.key,
    required this.bookId,
    required this.sku,
    required this.photos,
    required this.onPhotoAdded,
    this.onPhotoRemoved,
    this.acquirer,
    this.cameraEnabled = true,
    this.showHeader = true,
    this.roleController,
  });

  final String bookId;
  final String sku;
  final List<BookPhoto> photos;
  final SaveBookPhoto onPhotoAdded;
  final RemoveBookPhoto? onPhotoRemoved;
  final BookPhotoAcquirer? acquirer;
  final bool cameraEnabled;
  final bool showHeader;
  final ValueNotifier<BookPhotoRole>? roleController;

  @override
  State<BookPhotoPicker> createState() => _BookPhotoPickerState();
}

class _BookPhotoPickerState extends State<BookPhotoPicker> {
  late final BookPhotoAcquirer _acquirer;
  late BookPhotoRole _role;
  bool _busy = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _acquirer = widget.acquirer ?? BookPhotoService();
    _role = widget.roleController?.value ?? BookPhotoRole.front;
    widget.roleController?.addListener(_onExternalRoleChanged);
  }

  @override
  void didUpdateWidget(covariant BookPhotoPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.roleController != widget.roleController) {
      oldWidget.roleController?.removeListener(_onExternalRoleChanged);
      widget.roleController?.addListener(_onExternalRoleChanged);
      if (widget.roleController != null) {
        _role = widget.roleController!.value;
      }
    }
  }

  @override
  void dispose() {
    widget.roleController?.removeListener(_onExternalRoleChanged);
    super.dispose();
  }

  void _onExternalRoleChanged() {
    final next = widget.roleController?.value;
    if (next != null && next != _role && mounted) {
      setState(() => _role = next);
    }
  }

  void _setRole(BookPhotoRole role) {
    setState(() => _role = role);
    if (widget.roleController != null && widget.roleController!.value != role) {
      widget.roleController!.value = role;
    }
  }

  Future<void> _addPhoto(PhysicalPhotoSource source) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _errorMessage = null;
    });

    try {
      final photo = await _acquirer.acquire(
        bookId: widget.bookId,
        sku: widget.sku,
        role: _role,
        source: source,
      );
      if (photo != null) await widget.onPhotoAdded(photo);
    } on BookPhotoException catch (error) {
      if (mounted) setState(() => _errorMessage = error.message);
    } on Object {
      if (mounted) {
        setState(
          () => _errorMessage =
              'The photo could not be added. Check camera or photo permission and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _removePhoto(BookPhoto photo) async {
    final remove = widget.onPhotoRemoved;
    if (remove == null || _busy) return;
    setState(() {
      _busy = true;
      _errorMessage = null;
    });
    try {
      await remove(photo);
    } on Object {
      if (mounted) {
        setState(
          () => _errorMessage = 'The photo could not be removed. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _previewPhoto(BookPhoto photo) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog.fullscreen(
        child: Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: Text(photo.role.label),
            leading: IconButton(
              tooltip: 'Close photo preview',
              onPressed: () => Navigator.of(dialogContext).pop(),
              icon: const Icon(Icons.close, size: 28),
            ),
          ),
          body: Column(
            children: [
              Expanded(
                child: InteractiveViewer(
                  minScale: 1,
                  maxScale: 5,
                  child: Center(
                    child: Image.memory(
                      photo.bytes,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Icon(
                        Icons.broken_image_outlined,
                        color: Colors.white,
                        size: 64,
                      ),
                    ),
                  ),
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: FilledButton.icon(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    icon: const Icon(Icons.close),
                    label: const Text('Close preview'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      label: 'Photos of this physical book copy',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.showHeader) ...[
            Text(
              'Photos of this book',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
          ],
          const Text(
            'Photograph the actual copy in front of you. Online reference '
            'covers are never used as product photos.',
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<BookPhotoRole>(
            key: ValueKey(_role),
            initialValue: _role,
            decoration: const InputDecoration(
              labelText: 'Photo type',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final role in BookPhotoRole.values)
                DropdownMenuItem(value: role, child: Text(role.label)),
            ],
            onChanged: _busy
                ? null
                : (role) {
                    if (role != null) _setRole(role);
                  },
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              if (widget.cameraEnabled)
                FilledButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _addPhoto(PhysicalPhotoSource.camera),
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: Text('Take ${_role.label.toLowerCase()} photo'),
                ),
              OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () => _addPhoto(PhysicalPhotoSource.gallery),
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Choose existing photo'),
              ),
            ],
          ),
          if (_busy) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(semanticsLabel: 'Preparing photo'),
          ],
          if (_errorMessage case final message?) ...[
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Text(
                message,
                style: TextStyle(
                  color: theme.colorScheme.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          if (widget.photos.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text(
              'Tap any photo to zoom in and check sharpness.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final photo in widget.photos)
                  _PhotoTile(
                    photo: photo,
                    onTap: () => _previewPhoto(photo),
                    onRemove: widget.onPhotoRemoved == null
                        ? null
                        : () => _removePhoto(photo),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _PhotoTile extends StatelessWidget {
  const _PhotoTile({required this.photo, required this.onTap, this.onRemove});

  final BookPhoto photo;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 192,
    child: Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onTap,
            child: Semantics(
              image: true,
              button: true,
              label: '${photo.role.label} photo of this physical book',
              hint: 'Double tap to zoom in',
              child: ExcludeSemantics(
                child: Stack(
                  children: [
                    Image.memory(
                      photo.bytes,
                      height: 156,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const SizedBox(
                        height: 156,
                        child: Center(
                          child: Icon(Icons.broken_image_outlined, size: 48),
                        ),
                      ),
                    ),
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Padding(
                          padding: EdgeInsets.all(6),
                          child: Icon(
                            Icons.zoom_in,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    photo.role.label,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                if (onRemove != null)
                  IconButton(
                    onPressed: onRemove,
                    tooltip: 'Remove ${photo.role.label.toLowerCase()} photo',
                    icon: const Icon(Icons.delete_outline),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
