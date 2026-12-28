import 'package:flutter/material.dart';

import '../models/content_item.dart';
import '../services/api_client.dart';
import '../services/share_service.dart';
import '../utils/content_format.dart';

class ContentDetailScreen extends StatefulWidget {
  const ContentDetailScreen({
    super.key,
    required this.item,
    required this.apiClient,
    required this.shareService,
  });

  final ContentItem item;
  final ApiClient apiClient;
  final ShareService shareService;

  @override
  State<ContentDetailScreen> createState() => _ContentDetailScreenState();
}

class _ContentDetailScreenState extends State<ContentDetailScreen> {
  bool _sharing = false;

  String? get _resolvedImageUrl {
    final path = widget.item.imageUrl;
    if (path == null || path.trim().isEmpty) {
      return null;
    }
    return widget.apiClient.resolveResourceUrl(path);
  }

  String get _primaryText {
    final text = widget.item.text?.trim() ?? '';
    return text.isEmpty ? widget.item.prompt : text;
  }

  Future<void> _shareToX() {
    return _runShare(() async {
      final item = widget.item;
      if (item.type == ContentType.text) {
        await widget.shareService.shareTextToX(_primaryText);
        return;
      }

      final imageUrl = _resolvedImageUrl;
      if (imageUrl == null) {
        throw const ShareException('This item has no image to share.');
      }
      await widget.shareService.shareImageToX(
        imageUrl: imageUrl,
        caption: item.prompt,
        apiKey: widget.apiClient.apiKey,
      );
    });
  }

  Future<void> _shareToInstagram() {
    return _runShare(() async {
      final item = widget.item;
      if (item.type == ContentType.text) {
        await widget.shareService.shareTextToInstagram(_primaryText);
        _showMessage('Caption copied. Paste it into Instagram.');
        return;
      }

      final imageUrl = _resolvedImageUrl;
      if (imageUrl == null) {
        throw const ShareException('This item has no image to share.');
      }
      await widget.shareService.shareImageToInstagram(
        imageUrl: imageUrl,
        caption: item.prompt,
        apiKey: widget.apiClient.apiKey,
      );
    });
  }

  Future<void> _runShare(Future<void> Function() action) async {
    if (_sharing) {
      return;
    }
    setState(() {
      _sharing = true;
    });

    try {
      await action();
    } on ShareException catch (error) {
      _showMessage(error.message);
    } catch (error) {
      _showMessage('Could not share content: $error');
    } finally {
      if (mounted) {
        setState(() {
          _sharing = false;
        });
      }
    }
  }

  void _showMessage(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final item = widget.item;

    return Scaffold(
      appBar: AppBar(
        title: Text(item.type == ContentType.text ? 'Text post' : 'Image post'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          children: [
            if (item.type == ContentType.text)
              Text(
                _primaryText,
                style: theme.textTheme.titleMedium?.copyWith(height: 1.45),
              )
            else
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: 420,
                    maxHeight: 420,
                  ),
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: Image.network(
                        _resolvedImageUrl ?? '',
                        headers: widget.apiClient.authHeaders,
                        fit: BoxFit.cover,
                        loadingBuilder: (context, child, loadingProgress) {
                          if (loadingProgress == null) {
                            return child;
                          }
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        },
                        errorBuilder: (context, error, stackTrace) {
                          return Container(
                            color: theme.colorScheme.surfaceContainerHighest,
                            alignment: Alignment.center,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.broken_image_outlined,
                                  size: 48,
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'Image unavailable',
                                  style: theme.textTheme.bodySmall,
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 24),
            Text('Prompt', style: theme.textTheme.labelLarge),
            const SizedBox(height: 4),
            SelectableText(item.prompt, style: theme.textTheme.bodyMedium),
            const SizedBox(height: 12),
            Text('Model: ${item.model}', style: theme.textTheme.bodySmall),
            if (item.createdAt != null)
              Text(
                'Created: ${formatTimestamp(item.createdAt)}',
                style: theme.textTheme.bodySmall,
              ),
            const SizedBox(height: 24),
            Text('Share', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            FilledButton.icon(
              key: const ValueKey('share-x'),
              onPressed: _sharing ? null : _shareToX,
              icon: const Icon(Icons.share_outlined),
              label: const Text('Share on X'),
            ),
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
              key: const ValueKey('share-instagram'),
              onPressed: _sharing ? null : _shareToInstagram,
              icon: const Icon(Icons.photo_camera_outlined),
              label: const Text('Share on Instagram'),
            ),
            if (_sharing)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Row(
                  children: [
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    SizedBox(width: 8),
                    Text('Preparing share...'),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            Text(
              item.type == ContentType.text
                  ? 'X opens with the post text. Instagram cannot receive text directly, so Fynora copies the caption and opens Instagram.'
                  : 'X and Instagram open their share sheets with the image. Caption text is prefilled where supported and copied to the clipboard for Instagram.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
