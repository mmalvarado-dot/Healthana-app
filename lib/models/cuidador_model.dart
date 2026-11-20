class CuidadorConfig {
  final int id;
  final String pinHash;
  final String contactoNombre;
  final String contactoTelefono;
  final String nombrePaciente;
  final int edadPaciente;
  final String tipoSangre;
  final String notasMedicas;

  // Campos de sincronización
  final String? serverId;
  final DateTime? syncedAt;
  final bool isDirty;
  final bool isDeleted;
  final DateTime updatedAt;

  CuidadorConfig({
    required this.id,
    required this.pinHash,
    required this.contactoNombre,
    required this.contactoTelefono,
    required this.nombrePaciente,
    required this.edadPaciente,
    required this.tipoSangre,
    required this.notasMedicas,
    this.serverId,
    this.syncedAt,
    this.isDirty = true,
    this.isDeleted = false,
    DateTime? updatedAt,
  }) : updatedAt = updatedAt ?? DateTime.now();

  CuidadorConfig copyWith({
    int? id,
    String? pinHash,
    String? contactoNombre,
    String? contactoTelefono,
    String? nombrePaciente,
    int? edadPaciente,
    String? tipoSangre,
    String? notasMedicas,
    String? serverId,
    DateTime? syncedAt,
    bool? isDirty,
    bool? isDeleted,
    DateTime? updatedAt,
  }) {
    return CuidadorConfig(
      id: id ?? this.id,
      pinHash: pinHash ?? this.pinHash,
      contactoNombre: contactoNombre ?? this.contactoNombre,
      contactoTelefono: contactoTelefono ?? this.contactoTelefono,
      nombrePaciente: nombrePaciente ?? this.nombrePaciente,
      edadPaciente: edadPaciente ?? this.edadPaciente,
      tipoSangre: tipoSangre ?? this.tipoSangre,
      notasMedicas: notasMedicas ?? this.notasMedicas,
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
      'pin_hash': pinHash,
      'contacto_nombre': contactoNombre,
      'contacto_telefono': contactoTelefono,
      'nombre_paciente': nombrePaciente,
      'edad_paciente': edadPaciente,
      'tipo_sangre': tipoSangre,
      'notas_medicas': notasMedicas,
      'server_id': serverId,
      'synced_at': syncedAt?.toIso8601String(),
      'is_dirty': isDirty ? 1 : 0,
      'is_deleted': isDeleted ? 1 : 0,
      'updated_at': updatedAt.toIso8601String(),
    };
  }

  factory CuidadorConfig.fromMap(Map<String, dynamic> map) {
    return CuidadorConfig(
      id: map['id'],
      pinHash: map['pin_hash'],
      contactoNombre: map['contacto_nombre'],
      contactoTelefono: map['contacto_telefono'],
      nombrePaciente: map['nombre_paciente'] ?? 'Roberto',
      edadPaciente: map['edad_paciente'] ?? 70,
      tipoSangre: map['tipo_sangre'] ?? 'O+',
      notasMedicas: map['notas_medicas'] ?? '',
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
