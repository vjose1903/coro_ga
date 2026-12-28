import 'package:flutter/foundation.dart';

import '../helpers/database_helper.dart';
import '../models/partida_finalizada.dart';
import '../shared_preferences/preferences.dart';

class HistorialPartidasService {
  /// Deletes only finished game snapshots older than the selected retention.
  static Future<void> purgeExpired() async {
    final days = Preferences.historyRetentionDays;
    if (days <= 0) return;
    final db = await DatabaseHelper.database;
    await db.delete(
      PartidaFinalizada.tableName,
      where: "datetime(finalizadaAt) < datetime('now', ?)",
      whereArgs: ['-$days days'],
    );
  }

  /// Maintenance must not prevent the app from starting or resuming.
  static Future<void> purgeExpiredSafely() async {
    try {
      await purgeExpired();
    } catch (error) {
      debugPrint('No se pudo limpiar el historial: $error');
    }
  }

  static Future<void> delete(int id) async {
    final db = await DatabaseHelper.database;
    await db.delete(
      PartidaFinalizada.tableName,
      where: 'id = ?',
      whereArgs: [id],
    );
  }
}
