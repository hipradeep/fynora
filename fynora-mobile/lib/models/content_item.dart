enum ContentType { text, image }

ContentType? parseContentType(Object? raw) {
  return switch (raw) {
    'text' => ContentType.text,
    'image' => ContentType.image,
    _ => null,
  };
}

class ContentItem {
  const ContentItem({
    required this.id,
    required this.type,
    required this.prompt,
    required this.model,
    this.text,
    this.imageUrl,
    this.createdAt,
  });

  factory ContentItem.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final type = parseContentType(json['type']);
    final prompt = json['prompt'];
    final model = json['model'];
    final text = json['text'];
    final imageUrl = json['image_url'];

    if (id is! String || id.isEmpty) {
      throw const FormatException('Missing content id.');
    }
    if (type == null) {
      throw const FormatException('Unknown content type.');
    }
    if (prompt is! String) {
      throw const FormatException('Missing prompt.');
    }
    if (model is! String) {
      throw const FormatException('Missing model.');
    }
    if (type == ContentType.text && (text is! String || text.isEmpty)) {
      throw const FormatException('Text content is missing text.');
    }
    if (type == ContentType.image &&
        (imageUrl is! String || imageUrl.isEmpty)) {
      throw const FormatException('Image content is missing image_url.');
    }

    final createdAtRaw = json['created_at'];
    return ContentItem(
      id: id,
      type: type,
      text: text is String ? text : null,
      imageUrl: imageUrl is String ? imageUrl : null,
      prompt: prompt,
      model: model,
      createdAt: createdAtRaw is String
          ? DateTime.tryParse(createdAtRaw)
          : null,
    );
  }

  final String id;
  final ContentType type;
  final String? text;
  final String? imageUrl;
  final String prompt;
  final String model;
  final DateTime? createdAt;

  String get typeLabel => switch (type) {
    ContentType.text => 'Text',
    ContentType.image => 'Image',
  };
}
