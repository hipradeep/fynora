import 'package:flutter/material.dart';

import '../models/content_item.dart';
import '../services/api_client.dart';

class GenerateSheet extends StatefulWidget {
  const GenerateSheet({super.key, required this.apiClient});

  final ApiClient apiClient;

  @override
  State<GenerateSheet> createState() => _GenerateSheetState();
}

class _GenerateSheetState extends State<GenerateSheet> {
  final _topicController = TextEditingController();
  final _toneController = TextEditingController();
  final _promptController = TextEditingController();

  ContentType _type = ContentType.text;
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _topicController.dispose();
    _toneController.dispose();
    _promptController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) {
      return;
    }

    final topic = _topicController.text.trim();
    final tone = _toneController.text.trim();
    final prompt = _promptController.text.trim();

    if (topic.isEmpty && prompt.isEmpty) {
      setState(() {
        _error = 'Enter a topic or a custom prompt.';
      });
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final item = await widget.apiClient.generateContent(
        type: _type,
        topic: topic.isEmpty ? null : topic,
        tone: tone.isEmpty ? null : tone,
        prompt: prompt.isEmpty ? null : prompt,
      );
      if (!mounted) {
        return;
      }
      Navigator.of(context).pop(item);
    } on ApiException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _submitting = false;
        _error = error.message;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _submitting = false;
        _error = 'Unexpected error: $error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + keyboardInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Generate content', style: theme.textTheme.titleLarge),
            const SizedBox(height: 16),
            SegmentedButton<ContentType>(
              key: const ValueKey('generate-type'),
              segments: const [
                ButtonSegment(
                  value: ContentType.text,
                  label: Text('Text'),
                  icon: Icon(Icons.notes),
                ),
                ButtonSegment(
                  value: ContentType.image,
                  label: Text('Image'),
                  icon: Icon(Icons.image_outlined),
                ),
              ],
              selected: {_type},
              onSelectionChanged: _submitting
                  ? null
                  : (selection) {
                      setState(() {
                        _type = selection.first;
                        _error = null;
                      });
                    },
            ),
            const SizedBox(height: 16),
            TextField(
              key: const ValueKey('generate-topic'),
              controller: _topicController,
              enabled: !_submitting,
              maxLength: 300,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Topic',
                hintText: 'Morning coffee routine',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('generate-tone'),
              controller: _toneController,
              enabled: !_submitting,
              maxLength: 100,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Tone (optional)',
                hintText: 'Friendly, bold, playful',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('generate-prompt'),
              controller: _promptController,
              enabled: !_submitting,
              maxLength: 2000,
              minLines: 3,
              maxLines: 5,
              decoration: const InputDecoration(
                labelText: 'Custom prompt (optional)',
                helperText: 'If set, this replaces topic and tone.',
                border: OutlineInputBorder(),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _error!,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            if (_submitting)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Column(
                  children: [
                    const LinearProgressIndicator(),
                    const SizedBox(height: 8),
                    Text(
                      _type == ContentType.image
                          ? 'Creating the image. This can take up to a minute.'
                          : 'Writing the post...',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const ValueKey('generate-submit'),
              onPressed: _submitting ? null : _submit,
              icon: _submitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.auto_awesome),
              label: Text(_submitting ? 'Generating...' : 'Generate'),
            ),
          ],
        ),
      ),
    );
  }
}
