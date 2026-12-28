/// Section heading scoped strictly inside a Project (Things 3 Heading).
class Heading {
  final String id;
  final String projectId;
  final String title;
  final bool collapsed;
  final bool archived;
  final int sortOrder;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  const Heading({
    required this.id,
    required this.projectId,
    required this.title,
    this.collapsed = false,
    this.archived = false,
    this.sortOrder = 0,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });

  Heading copyWith({
    String? title,
    bool? collapsed,
    bool? archived,
    int? sortOrder,
    DateTime? updatedAt,
    DateTime? deletedAt,
    bool clearDeletedAt = false,
  }) {
    return Heading(
      id: id,
      projectId: projectId,
      title: title ?? this.title,
      collapsed: collapsed ?? this.collapsed,
      archived: archived ?? this.archived,
      sortOrder: sortOrder ?? this.sortOrder,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'projectId': projectId,
        'title': title,
        'collapsed': collapsed,
        'archived': archived,
        'sortOrder': sortOrder,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'updatedAt': updatedAt.toUtc().toIso8601String(),
        'deletedAt': deletedAt?.toUtc().toIso8601String(),
      };

  factory Heading.fromJson(Map<String, dynamic> json) => Heading(
        id: json['id'] as String,
        projectId: json['projectId'] as String,
        title: json['title'] as String,
        collapsed: json['collapsed'] as bool? ?? false,
        archived: json['archived'] as bool? ?? false,
        sortOrder: (json['sortOrder'] as num?)?.toInt() ?? 0,
        createdAt: DateTime.parse(json['createdAt'] as String),
        updatedAt: DateTime.parse(json['updatedAt'] as String),
        deletedAt: json['deletedAt'] != null
            ? DateTime.parse(json['deletedAt'] as String)
            : null,
      );
}
