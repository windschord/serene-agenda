import 'tag.dart';

/// Broad area of responsibility (e.g., 仕事, プライベート) grouping projects and tasks.
class Area {
  final String id;
  final String title;
  final int sortOrder;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final int syncVersion;
  final List<Tag> tags;

  const Area({
    required this.id,
    required this.title,
    this.sortOrder = 0,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.syncVersion = 1,
    this.tags = const [],
  });

  Area copyWith({
    String? title,
    int? sortOrder,
    DateTime? updatedAt,
    DateTime? deletedAt,
    bool clearDeletedAt = false,
    int? syncVersion,
    List<Tag>? tags,
  }) {
    return Area(
      id: id,
      title: title ?? this.title,
      sortOrder: sortOrder ?? this.sortOrder,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
      syncVersion: syncVersion ?? this.syncVersion,
      tags: tags ?? this.tags,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'sortOrder': sortOrder,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'updatedAt': updatedAt.toUtc().toIso8601String(),
        'deletedAt': deletedAt?.toUtc().toIso8601String(),
        'syncVersion': syncVersion,
        'tags': tags.map((t) => t.toJson()).toList(),
      };

  factory Area.fromJson(Map<String, dynamic> json) => Area(
        id: json['id'] as String,
        title: json['title'] as String,
        sortOrder: (json['sortOrder'] as num?)?.toInt() ?? 0,
        createdAt: DateTime.parse(json['createdAt'] as String),
        updatedAt: DateTime.parse(json['updatedAt'] as String),
        deletedAt: json['deletedAt'] != null
            ? DateTime.parse(json['deletedAt'] as String)
            : null,
        syncVersion: (json['syncVersion'] as num?)?.toInt() ?? 1,
      );
}
