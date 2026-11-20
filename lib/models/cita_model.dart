class CitaMedica {
  final int? id;
  final String titulo;
  final String medico;
  final String fechaHora; // Formato ISO-8601
  final String lugar;
  final String notas;
  final String repeticion; // 'ninguna' o 'mensual'

  // Campos de sincronización
  final String? serverId;
  final DateTime? syncedAt;
  final bool isDirty;
  final bool isDeleted;
  final DateTime updatedAt;

  CitaMedica({
    this.id,
    required this.titulo,
    required this.medico,
    required this.fechaHora,
    this.lugar = '',
    this.notas = '',
    this.repeticion = 'ninguna',
    this.serverId,
    this.syncedAt,
    this.isDirty = true,
    this.isDeleted = false,
    DateTime? updatedAt,
  }) : updatedAt = updatedAt ?? DateTime.now();

  CitaMedica copyWith({
    int? id,
    String? titulo,
    String? medico,
    String? fechaHora,
    String? lugar,
    String? notas,
    String? repeticion,
    String? serverId,
    DateTime? syncedAt,
    bool? isDirty,
    bool? isDeleted,
    DateTime? updatedAt,
  }) {
    return CitaMedica(
      id: id ?? this.id,
      titulo: titulo ?? this.titulo,
      medico: medico ?? this.medico,
      fechaHora: fechaHora ?? this.fechaHora,
      lugar: lugar ?? this.lugar,
      notas: notas ?? this.notas,
      repeticion: repeticion ?? this.repeticion,
      serverId: serverId ?? this.serverId,
      syncedAt: syncedAt ?? this.syncedAt,
      isDirty: isDirty ?? this.isDirty,
      isDeleted: isDeleted ?? this.isDeleted,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'titulo': titulo,
      'medico': medico,
      'fecha_hora': fechaHora,
      'lugar': lugar,
      'notas': notas,
      'repeticion': repeticion,
      'server_id': serverId,
      'synced_at': syncedAt?.toIso8601String(),
      'is_dirty': isDirty ? 1 : 0,
      'is_deleted': isDeleted ? 1 : 0,
      'updated_at': updatedAt.toIso8601String(),
    };
  }

  factory CitaMedica.fromMap(Map<String, dynamic> map) {
    return CitaMedica(
      id: map['id'],
      titulo: map['titulo'],
      medico: map['medico'],
      fechaHora: map['fecha_hora'],
      lugar: map['lugar'] ?? '',
      notas: map['notas'] ?? '',
      repeticion: map['repeticion'] ?? 'ninguna',
      serverId: map['server_id'],
      syncedAt:
          map['synced_at'] != null ? DateTime.tryParse(map['synced_at']) : null,
      isDirty: (map['is_dirty'] ?? 1) == 1,
      isDeleted: (map['is_deleted'] ?? 0) == 1,
      updatedAt: map['updated_at'] != null
          ? DateTime.tryParse(map['updated_at']) ?? DateTime.now()
          : DateTime.now(),
    );
  }
}
