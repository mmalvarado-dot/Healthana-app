class Sintoma {
  final int? id;
  final int caritaId;
  final String? audioPath;
  final String? transcripcionTexto;
  final String fechaHora;

  // Campos de sincronización
  final String? serverId;
  final DateTime? syncedAt;
  final bool isDirty;
  final bool isDeleted;
  final DateTime updatedAt;

  Sintoma({
    this.id,
    required this.caritaId,
    this.audioPath,
    this.transcripcionTexto,
    required this.fechaHora,
    this.serverId,
    this.syncedAt,
    this.isDirty = true,
    this.isDeleted = false,
    DateTime? updatedAt,
  }) : updatedAt = updatedAt ?? DateTime.now();

  Sintoma copyWith({
    int? id,
    int? caritaId,
    String? audioPath,
    String? transcripcionTexto,
    String? fechaHora,
    String? serverId,
    DateTime? syncedAt,
    bool? isDirty,
    bool? isDeleted,
    DateTime? updatedAt,
  }) {
    return Sintoma(
      id: id ?? this.id,
      caritaId: caritaId ?? this.caritaId,
      audioPath: audioPath ?? this.audioPath,
      transcripcionTexto: transcripcionTexto ?? this.transcripcionTexto,
      fechaHora: fechaHora ?? this.fechaHora,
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
      'carita_id': caritaId,
      'audio_path': audioPath,
      'transcripcion_texto': transcripcionTexto,
      'fecha_hora': fechaHora,
      'server_id': serverId,
      'synced_at': syncedAt?.toIso8601String(),
      'is_dirty': isDirty ? 1 : 0,
      'is_deleted': isDeleted ? 1 : 0,
      'updated_at': updatedAt.toIso8601String(),
    };
  }

  factory Sintoma.fromMap(Map<String, dynamic> map) {
    return Sintoma(
      id: map['id'],
      caritaId: map['carita_id'],
      audioPath: map['audio_path'],
      transcripcionTexto: map['transcripcion_texto'],
      fechaHora: map['fecha_hora'],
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
