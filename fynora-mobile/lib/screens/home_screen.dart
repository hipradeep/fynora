import 'package:flutter/material.dart';

import '../models/content_item.dart';
import '../models/health_status.dart';
import '../services/api_client.dart';
import '../services/share_service.dart';
import '../utils/content_format.dart';
import '../widgets/generate_sheet.dart';
import 'content_detail_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.apiClient,
    required this.shareService,
  });

  final ApiClient apiClient;
  final ShareService shareService;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<ContentItem> _items = const [];
  HealthStatus? _health;
  ContentType? _filter;
  bool _loading = true;
  String? _error;
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    _loadInitial();
  }

  Future<void> _loadInitial() async {
    final requestId = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final health = await widget.apiClient.fetchHealth();
      final items = await widget.apiClient.fetchContent(type: _filter);
      if (!mounted || requestId != _requestId) {
        return;
      }
      setState(() {
        _health = health;
        _items = items;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || requestId != _requestId) {
        return;
      }
      setState(() {
        _error = _describeError(error);
        _loading = false;
      });
    }
  }

  Future<void> _reload() async {
    final requestId = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final items = await widget.apiClient.fetchContent(type: _filter);
      if (!mounted || requestId != _requestId) {
        return;
      }
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || requestId != _requestId) {
        return;
      }
      final message = _describeError(error);
      final hadItems = _items.isNotEmpty;
      setState(() {
        _loading = false;
        if (!hadItems) {
          _error = message;
        }
      });
      if (hadItems) {
        _showMessage(message);
      }
    }
  }

  Future<void> _selectFilter(ContentType? filter) async {
    if (_filter == filter) {
      return;
    }
    setState(() {
      _filter = filter;
    });
    await _reload();
  }

  Future<void> _openGenerate() async {
    final item = await showModalBottomSheet<ContentItem>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => GenerateSheet(apiClient: widget.apiClient),
    );
    if (item == null || !mounted) {
      return;
    }

    setState(() {
      _filter = null;
    });
    await _reload();
    if (!mounted) {
      return;
    }
    _showMessage('${item.typeLabel} generated.');
  }

  void _openDetail(ContentItem item) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ContentDetailScreen(
          item: item,
          apiClient: widget.apiClient,
          shareService: widget.shareService,
        ),
      ),
    );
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
    final isInitialLoad = _loading && _items.isEmpty;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Fynora'),
        actions: [
          IconButton(
            onPressed: _loading ? null : _reload,
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_health != null) _ConnectionBanner(health: _health!),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    key: const ValueKey('filter-all'),
                    label: const Text('All'),
                    selected: _filter == null,
                    onSelected: (_) => _selectFilter(null),
                  ),
                  ChoiceChip(
                    key: const ValueKey('filter-text'),
                    label: const Text('Text'),
                    selected: _filter == ContentType.text,
                    onSelected: (_) => _selectFilter(ContentType.text),
                  ),
                  ChoiceChip(
                    key: const ValueKey('filter-image'),
                    label: const Text('Image'),
                    selected: _filter == ContentType.image,
                    onSelected: (_) => _selectFilter(ContentType.image),
                  ),
                ],
              ),
            ),
            if (_loading && _items.isNotEmpty)
              const LinearProgressIndicator(minHeight: 2),
            Expanded(child: _buildBody()),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('generate-fab'),
        onPressed: isInitialLoad ? null : _openGenerate,
        icon: const Icon(Icons.auto_awesome),
        label: const Text('Generate'),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading && _items.isEmpty) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Loading content...'),
          ],
        ),
      );
    }

    if (_error != null && _items.isEmpty) {
      return _ErrorView(message: _error!, onRetry: _loadInitial);
    }

    if (_items.isEmpty) {
      return _EmptyView(onGenerate: _openGenerate);
    }

    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
        itemCount: _items.length,
        separatorBuilder: (context, index) => const SizedBox(height: 12),
        itemBuilder: (context, index) {
          final item = _items[index];
          return _ContentCard(
            item: item,
            apiClient: widget.apiClient,
            onTap: () => _openDetail(item),
          );
        },
      ),
    );
  }
}

String _describeError(Object error) {
  if (error is ApiException) {
    return error.message;
  }
  return 'Unexpected error: $error';
}

class _ConnectionBanner extends StatelessWidget {
  const _ConnectionBanner({required this.health});

  final HealthStatus health;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = health.isHealthy
        ? Colors.green.shade700
        : Colors.orange.shade800;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        children: [
          Icon(Icons.circle, size: 10, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              health.isHealthy
                  ? 'Connected · v${health.version}'
                  : 'Service status: ${health.status}',
              style: theme.textTheme.labelMedium,
            ),
          ),
        ],
      ),
    );
  }
}

class _ContentCard extends StatelessWidget {
  const _ContentCard({
    required this.item,
    required this.apiClient,
    required this.onTap,
  });

  final ContentItem item;
  final ApiClient apiClient;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final imageUrl = item.imageUrl;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (item.type == ContentType.image && imageUrl != null)
              SizedBox(
                height: 200,
                child: Image.network(
                  apiClient.resolveResourceUrl(imageUrl),
                  headers: apiClient.authHeaders,
                  fit: BoxFit.cover,
                  loadingBuilder: (context, child, loadingProgress) {
                    if (loadingProgress == null) {
                      return child;
                    }
                    return const Center(child: CircularProgressIndicator());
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
                            size: 40,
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
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _TypeBadge(type: item.type),
                      const Spacer(),
                      if (item.createdAt != null)
                        Text(
                          formatTimestamp(item.createdAt),
                          style: theme.textTheme.labelSmall,
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (item.type == ContentType.text)
                    Text(
                      item.text ?? '',
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge,
                    )
                  else
                    Text(
                      item.prompt,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TypeBadge extends StatelessWidget {
  const _TypeBadge({required this.type});

  final ContentType type;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        type.name.toUpperCase(),
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onSecondaryContainer,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

class _EmptyView extends StatelessWidget {
  const _EmptyView({required this.onGenerate});

  final VoidCallback onGenerate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.auto_awesome_outlined,
              size: 56,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text('No content yet', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            const Text(
              'Generate a text post or an image and it will appear here.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            OutlinedButton.icon(
              onPressed: onGenerate,
              icon: const Icon(Icons.add),
              label: const Text('Generate content'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, color: theme.colorScheme.error, size: 64),
            const SizedBox(height: 16),
            Text(
              'Could not load content',
              style: theme.textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}
