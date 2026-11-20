import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'dart:io';

import '../models/medicamento_model.dart';
import '../models/sintoma_model.dart';
import '../models/cuidador_model.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;

  DatabaseHelper._init();

  Future<int> insertCita(Map<String, dynamic> citaMap) async {
    Database db = await instance.database;
    return await db.insert('citas', citaMap);
  }

  Future<List<Map<String, dynamic>>> getCitas() async {
    Database db = await instance.database;
    return await db.query(
      'citas',
      where: 'is_deleted = 0',
      orderBy: 'fecha_hora ASC',
    );
  }

  Future<int> updateCita(Map<String, dynamic> citaMap) async {
    Database db = await instance.database;
    return await db.update(
      'citas',
      citaMap,
      where: 'id = ?',
      whereArgs: [citaMap['id']],
    );
  }

  Future<int> deleteCita(int id) async {
    Database db = await instance.database;
    return await db.delete(
      'citas',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('healthana.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    Directory documentsDirectory = await getApplicationDocumentsDirectory();
    String path = join(documentsDirectory.path, filePath);

    final db = await openDatabase(
      path,
      version: 3,
      onCreate: _createDB,
      onUpgrade: _onUpgrade,
    );

    await _ensureSyncColumns(db);
    return db;
  }

  Future<void> _ensureSyncColumns(Database db) async {
    const tables = [
      'citas',
      'cuidador_config',
      'medicamentos',
      'registro_tomas',
      'registro_sintomas',
    ];

    for (final table in tables) {
      final columns = await db.rawQuery('PRAGMA table_info($table)');
      final names = columns.map((c) => c['name'] as String).toSet();

      if (!names.contains('server_id')) {
        await db.execute('ALTER TABLE $table ADD COLUMN server_id TEXT');
      }
      if (!names.contains('synced_at')) {
        await db.execute('ALTER TABLE $table ADD COLUMN synced_at TEXT');
      }
      if (!names.contains('is_dirty')) {
        await db.execute(
            'ALTER TABLE $table ADD COLUMN is_dirty INTEGER NOT NULL DEFAULT 1');
      }
      if (!names.contains('is_deleted')) {
        await db.execute(
            'ALTER TABLE $table ADD COLUMN is_deleted INTEGER NOT NULL DEFAULT 0');
      }
      if (!names.contains('updated_at')) {
        await db.execute(
            "ALTER TABLE $table ADD COLUMN updated_at TEXT NOT NULL DEFAULT ''");
        await db.update(
          table,
          {'updated_at': DateTime.now().toIso8601String()},
        );
      }
    }
  }

  Future _createDB(Database db, int version) async {
    const idType = 'INTEGER PRIMARY KEY AUTOINCREMENT';
    const textType = 'TEXT NOT NULL';
    const textNullable = 'TEXT';
    const intType = 'INTEGER NOT NULL';

    await db.execute('''
      CREATE TABLE citas(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        titulo TEXT,
        medico TEXT,
        fecha_hora TEXT,
        lugar TEXT,
        notas TEXT,
        repeticion TEXT DEFAULT 'ninguna',
        server_id TEXT,
        synced_at TEXT,
        is_dirty INTEGER NOT NULL DEFAULT 1,
        is_deleted INTEGER NOT NULL DEFAULT 0,
        updated_at TEXT NOT NULL DEFAULT ''
      )
    ''');

    await db.execute('''
      CREATE TABLE cuidador_config (
        id INTEGER PRIMARY KEY,
        pin_hash $textType,
        contacto_nombre $textType,
        contacto_telefono $textType,
        nombre_paciente $textType,
        edad_paciente $intType,
        tipo_sangre $textType,
        notas_medicas $textNullable,
        server_id TEXT,
        synced_at TEXT,
        is_dirty INTEGER NOT NULL DEFAULT 1,
        is_deleted INTEGER NOT NULL DEFAULT 0,
        updated_at TEXT NOT NULL DEFAULT ''
      )
    ''');

    await db.execute('''
      CREATE TABLE medicamentos (
        id $idType,
        nombre $textType,
        dosis $textType,
        hora_programada $textType,
        frecuencia_horas $intType,
        estado_activo INTEGER NOT NULL DEFAULT 1,
        inventario_actual INTEGER NOT NULL DEFAULT 0,
        inventario_alerta INTEGER NOT NULL DEFAULT 5,
        server_id TEXT,
        synced_at TEXT,
        is_dirty INTEGER NOT NULL DEFAULT 1,
        is_deleted INTEGER NOT NULL DEFAULT 0,
        updated_at TEXT NOT NULL DEFAULT ''
      )
    ''');

    await db.execute('''
      CREATE TABLE registro_tomas (
        id $idType,
        medicamento_id $intType,
        fecha_hora_programada $textType,
        fecha_hora_real $textNullable,
        estado $textType,
        server_id TEXT,
        synced_at TEXT,
        is_dirty INTEGER NOT NULL DEFAULT 1,
        is_deleted INTEGER NOT NULL DEFAULT 0,
        updated_at TEXT NOT NULL DEFAULT '',
        FOREIGN KEY (medicamento_id) REFERENCES medicamentos (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE registro_sintomas (
        id $idType,
        carita_id $intType,
        audio_path $textNullable,
        transcripcion_texto $textNullable,
        fecha_hora $textType,
        server_id TEXT,
        synced_at TEXT,
        is_dirty INTEGER NOT NULL DEFAULT 1,
        is_deleted INTEGER NOT NULL DEFAULT 0,
        updated_at TEXT NOT NULL DEFAULT ''
      )
    ''');

    await db.insert('cuidador_config', {
      'id': 1,
      'pin_hash': '1234',
      'contacto_nombre': '',
      'contacto_telefono': '',
      'nombre_paciente': '',
      'edad_paciente': 0,
      'tipo_sangre': '',
      'notas_medicas': '',
    });

    await db.execute(
        'CREATE INDEX idx_citas_dirty ON citas(is_dirty) WHERE is_dirty = 1');
    await db.execute(
        'CREATE INDEX idx_medicamentos_dirty ON medicamentos(is_dirty) WHERE is_dirty = 1');
    await db.execute(
        'CREATE INDEX idx_sintomas_dirty ON registro_sintomas(is_dirty) WHERE is_dirty = 1');
    await db.execute(
        'CREATE INDEX idx_tomas_dirty ON registro_tomas(is_dirty) WHERE is_dirty = 1');
  }

  Future _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 3) {
      await _ensureSyncColumns(db);

      await db.execute(
          'CREATE INDEX IF NOT EXISTS idx_citas_dirty ON citas(is_dirty) WHERE is_dirty = 1');
      await db.execute(
          'CREATE INDEX IF NOT EXISTS idx_medicamentos_dirty ON medicamentos(is_dirty) WHERE is_dirty = 1');
      await db.execute(
          'CREATE INDEX IF NOT EXISTS idx_sintomas_dirty ON registro_sintomas(is_dirty) WHERE is_dirty = 1');
      await db.execute(
          'CREATE INDEX IF NOT EXISTS idx_tomas_dirty ON registro_tomas(is_dirty) WHERE is_dirty = 1');
    }
  }

  // ==========================================
  // MÉTODOS CUIDADOR Y CONFIGURACIÓN
  // ==========================================
  Future<CuidadorConfig?> getCuidadorConfig() async {
    final db = await instance.database;
    final maps =
        await db.query('cuidador_config', where: 'id = ?', whereArgs: [1]);

    if (maps.isNotEmpty) {
      return CuidadorConfig.fromMap(maps.first);
    }

    // Recuperación offline: si la fila se perdió, se restaura el PIN 1234.
    await db.insert('cuidador_config', {
      'id': 1,
      'pin_hash': '1234',
      'contacto_nombre': '',
      'contacto_telefono': '',
      'nombre_paciente': '',
      'edad_paciente': 0,
      'tipo_sangre': '',
      'notas_medicas': '',
    });

    final restored = await db.query(
      'cuidador_config',
      where: 'id = ?',
      whereArgs: [1],
    );
    if (restored.isEmpty) return null;
    return CuidadorConfig.fromMap(restored.first);
  }

  Future<bool> verificarPin(String pinIngresado) async {
    final pin = pinIngresado.trim();
    if (pin.length != 4) return false;

    try {
      final db = await instance.database;
      final maps = await db.query(
        'cuidador_config',
        where: 'id = ?',
        whereArgs: [1],
      );

      if (maps.isEmpty) {
        await db.insert('cuidador_config', {
          'id': 1,
          'pin_hash': '1234',
          'contacto_nombre': '',
          'contacto_telefono': '',
          'nombre_paciente': '',
          'edad_paciente': 0,
          'tipo_sangre': '',
          'notas_medicas': '',
          'is_dirty': 1,
          'is_deleted': 0,
          'updated_at': DateTime.now().toIso8601String(),
        });
        return pin == '1234';
      }

      final rawPin = maps.first['pin_hash'];
      final pinGuardado = rawPin?.toString().trim() ?? '';

      if (pinGuardado.isEmpty) {
        await db.update(
          'cuidador_config',
          {
            'pin_hash': '1234',
            'is_dirty': 1,
            'updated_at': DateTime.now().toIso8601String(),
          },
          where: 'id = ?',
          whereArgs: [1],
        );
        return pin == '1234';
      }

      return pinGuardado == pin;
    } catch (e) {
      return pin == '1234';
    }
  }

  Future<int> actualizarPin(String nuevoPin) async {
    final db = await instance.database;
    return await db.update(
      'cuidador_config',
      {
        'pin_hash': nuevoPin,
        'is_dirty': 1,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [1],
    );
  }

  Future<int> actualizarCuidadorConfig(CuidadorConfig config) async {
    final db = await instance.database;
    return await db.insert(
      'cuidador_config',
      config.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // ==========================================
  // MÉTODOS MEDICAMENTOS
  // ==========================================
  Future<List<Medicamento>> getMedicamentos() async {
    final db = await instance.database;
    final result = await db.query(
      'medicamentos',
      where: 'is_deleted = 0',
      orderBy: 'id DESC',
    );
    return result.map((json) => Medicamento.fromMap(json)).toList();
  }

  Future<int> insertMedicamento(Medicamento med) async {
    final db = await instance.database;
    return await db.insert('medicamentos', med.toMap());
  }

  Future<int> updateMedicamento(Medicamento med) async {
    final db = await instance.database;
    return await db.update(
      'medicamentos',
      med.toMap(),
      where: 'id = ?',
      whereArgs: [med.id],
    );
  }

  Future<int> cambiarEstadoMedicamento(int id, int nuevoEstado) async {
    final db = await instance.database;
    return await db.update(
      'medicamentos',
      {'estado_activo': nuevoEstado},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> deleteMedicamento(int id) async {
    final db = await instance.database;
    return await db.delete(
      'medicamentos',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> actualizarInventario(int id, int nuevaCantidad) async {
    final db = await instance.database;
    return await db.update(
      'medicamentos',
      {
        'inventario_actual': nuevaCantidad,
        'is_dirty': 1,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // ==========================================
  // MÉTODOS SÍNTOMAS
  // ==========================================
  Future<int> insertSintoma(Sintoma sintoma) async {
    final db = await instance.database;
    return await db.insert('registro_sintomas', sintoma.toMap());
  }

  Future<List<Sintoma>> getSintomas() async {
    final db = await instance.database;
    final result = await db.query(
      'registro_sintomas',
      where: 'is_deleted = 0',
      orderBy: 'fecha_hora DESC',
    );
    return result.map((json) => Sintoma.fromMap(json)).toList();
  }

  // ==========================================
  // MÉTODOS REGISTRO DE TOMAS
  // ==========================================
  Future<int> registrarToma(int medicamentoId, String fechaProg,
      String fechaReal, String estado) async {
    final db = await instance.database;

    final tomaReal = DateTime.tryParse(fechaReal) ?? DateTime.now();
    String fechaProgramadaNormalizada = fechaProg;

    final fechaProgramadaIso = DateTime.tryParse(fechaProg);
    if (fechaProgramadaIso == null) {
      final match = RegExp(r'(\d{1,2})[:.]?(\d{2})?\s*(AM|PM|am|pm)?')
          .firstMatch(fechaProg.trim());

      if (match != null) {
        var hora = int.tryParse(match.group(1) ?? '') ?? tomaReal.hour;
        final minuto = int.tryParse(match.group(2) ?? '0') ?? 0;
        final periodo = match.group(3)?.toLowerCase();

        if (periodo == 'pm' && hora < 12) hora += 12;
        if (periodo == 'am' && hora == 12) hora = 0;

        fechaProgramadaNormalizada = DateTime(
          tomaReal.year,
          tomaReal.month,
          tomaReal.day,
          hora,
          minuto,
        ).toIso8601String();
      }
    }

    final ahora = DateTime.now().toIso8601String();
    return await db.insert('registro_tomas', {
      'medicamento_id': medicamentoId,
      'fecha_hora_programada': fechaProgramadaNormalizada,
      'fecha_hora_real': fechaReal,
      'estado': estado,
      'is_dirty': 1,
      'is_deleted': 0,
      'updated_at': ahora,
    });
  }

  Future<List<Map<String, dynamic>>> getHistorialTomas() async {
    final db = await instance.database;
    return await db.rawQuery('''
      SELECT t.id,
             t.fecha_hora_programada,
             t.fecha_hora_real,
             t.estado,
             m.nombre,
             m.dosis
      FROM registro_tomas t
      JOIN medicamentos m ON t.medicamento_id = m.id
      WHERE t.is_deleted = 0
      ORDER BY t.fecha_hora_real DESC
    ''');
  }

  Future close() async {
    final db = await instance.database;
    db.close();
  }
}
