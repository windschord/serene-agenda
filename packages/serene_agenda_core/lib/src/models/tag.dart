/// Hierarchical tag supporting parent/child tag filtering and inheritance.
class Tag {
  final String id;
  final String name;
  final String? parentId;
  final String? shortcut;
  final int sortOrder;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final int syncVersion;

  const Tag({
    required this.id,
    required this.name,
    this.parentId,
    this.shortcut,
    this.sortOrder = 0,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.syncVersion = 1,
  });

  Tag copyWith({
    String? name,
    String? parentId,
    bool clearParentId = false,
    String? shortcut,
    bool clearShortcut = false,
    int? sortOrder,
    DateTime? updatedAt,
    DateTime? deletedAt,
    bool clearDeletedAt = false,
    int? syncVersion,
  }) {
    return Tag(
      id: id,
      name: name ?? this.name,
      parentId: clearParentId ? null : (parentId ?? this.parentId),
      shortcut: clearShortcut ? null : (shortcut ?? this.shortcut),
      sortOrder: sortOrder ?? this.sortOrder,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
      syncVersion: syncVersion ?? this.syncVersion,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'parentId': parentId,
        'shortcut': shortcut,
        'sortOrder': sortOrder,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'updatedAt': updatedAt.toUtc().toIso8601String(),
        'deletedAt': deletedAt?.toUtc().toIso8601String(),
        'syncVersion': syncVersion,
      };

  factory Tag.fromJson(Map<String, dynamic> json) => Tag(
        id: json['id'] as String,
        name: json['name'] as String,
        parentId: json['parentId'] as String?,
        shortcut: json['shortcut'] as String?,
        sortOrder: (json['sortOrder'] as num?)?.toInt() ?? 0,
        createdAt: DateTime.parse(json['createdAt'] as String),
        updatedAt: DateTime.parse(json['updatedAt'] as String),
        deletedAt: json['deletedAt'] != null
            ? DateTime.parse(json['deletedAt'] as String)
            : null,
        syncVersion: (json['syncVersion'] as num?)?.toInt() ?? 1,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Tag && id == other.id;

  @override
  int get hashCode => id.hashCode;
}
