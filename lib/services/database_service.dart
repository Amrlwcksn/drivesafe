import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/hazard_marker.dart';
import '../models/trip_alert.dart';
import '../models/trip_point.dart';
import '../models/trip_session.dart';

class DatabaseService {
  static final DatabaseService instance = DatabaseService();

  final DatabaseFactory? factory;
  final String? pathOverride;
  Database? _db;

  DatabaseService({this.factory, this.pathOverride});

  Future<Database> get database async {
    if (_db != null && _db!.isOpen) return _db!;
    _db = await _open();
    return _db!;
  }

  Future<Database> _open() async {
    final String path =
        pathOverride ?? p.join(await getDatabasesPath(), 'drivesafe.db');
    final options = OpenDatabaseOptions(
      version: 1,
      onConfigure: _onConfigure,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
    if (factory != null) {
      return factory!.openDatabase(path, options: options);
    }
    return openDatabase(
      path,
      version: 1,
      onConfigure: _onConfigure,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  static Future<void> _onConfigure(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON');
  }

  static Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE trip_sessions(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        startedAt TEXT NOT NULL,
        endedAt TEXT NOT NULL,
        distanceKm REAL NOT NULL DEFAULT 0,
        durationSec INTEGER NOT NULL DEFAULT 0,
        avgSpeedKmh REAL NOT NULL DEFAULT 0,
        maxSpeedKmh REAL NOT NULL DEFAULT 0,
        notes TEXT NOT NULL DEFAULT '',
        editedManually INTEGER NOT NULL DEFAULT 0,
        createdAt TEXT NOT NULL,
        updatedAt TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE trip_points(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        tripSessionId INTEGER NOT NULL,
        latitude REAL NOT NULL,
        longitude REAL NOT NULL,
        speed REAL,
        altitude REAL,
        accuracy REAL NOT NULL DEFAULT 0,
        recordedAt TEXT NOT NULL,
        FOREIGN KEY (tripSessionId) REFERENCES trip_sessions (id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_trip_points_session ON trip_points (tripSessionId)',
    );

    await db.execute('''
      CREATE TABLE hazard_markers(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        label TEXT NOT NULL,
        type TEXT NOT NULL DEFAULT 'lainnya',
        latitude REAL NOT NULL,
        longitude REAL NOT NULL,
        radiusM REAL NOT NULL DEFAULT 200,
        voiceText TEXT NOT NULL DEFAULT 'ada bahaya',
        active INTEGER NOT NULL DEFAULT 1,
        createdAt TEXT NOT NULL,
        updatedAt TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE trip_alerts(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        tripSessionId INTEGER NOT NULL,
        hazardMarkerId INTEGER,
        triggeredAt TEXT NOT NULL,
        distanceM REAL NOT NULL DEFAULT 0,
        snapshotLabel TEXT NOT NULL DEFAULT '',
        snapshotVoiceText TEXT NOT NULL DEFAULT '',
        FOREIGN KEY (tripSessionId) REFERENCES trip_sessions (id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_trip_alerts_session ON trip_alerts (tripSessionId)',
    );
  }

  static Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    // Skema masih versi 1; tambahkan migrasi bertahap di sini saat versi naik.
  }

  // ---------------- Trip sessions ----------------

  Future<int> insertTripSession(TripSession session) async {
    final db = await database;
    return db.insert('trip_sessions', session.toMap()..remove('id'));
  }

  Future<int> updateTripSession(TripSession session) async {
    final db = await database;
    return db.update(
      'trip_sessions',
      session.toMap()..remove('id'),
      where: 'id = ?',
      whereArgs: [session.id],
    );
  }

  Future<int> deleteTripSession(int id) async {
    final db = await database;
    return db.transaction((txn) async {
      await txn.delete(
        'trip_alerts',
        where: 'tripSessionId = ?',
        whereArgs: [id],
      );
      await txn.delete(
        'trip_points',
        where: 'tripSessionId = ?',
        whereArgs: [id],
      );
      return txn.delete('trip_sessions', where: 'id = ?', whereArgs: [id]);
    });
  }

  Future<List<TripSession>> getTripSessions() async {
    final db = await database;
    final maps = await db.query('trip_sessions', orderBy: 'startedAt DESC');
    return maps.map(TripSession.fromMap).toList();
  }

  Future<TripSession?> getTripSession(int id) async {
    final db = await database;
    final maps = await db.query(
      'trip_sessions',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (maps.isEmpty) return null;
    return TripSession.fromMap(maps.first);
  }

  Future<double> getTotalDistanceKm() async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COALESCE(SUM(distanceKm), 0) AS total FROM trip_sessions',
    );
    final value = result.first['total'];
    if (value is num) return value.toDouble();
    return 0;
  }

  // ---------------- Trip points ----------------

  Future<void> insertTripPoints(List<TripPoint> points) async {
    if (points.isEmpty) return;
    final db = await database;
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (final point in points) {
        batch.insert('trip_points', point.toMap()..remove('id'));
      }
      await batch.commit(noResult: true);
    });
  }

  Future<List<TripPoint>> getTripPoints(int tripSessionId) async {
    final db = await database;
    final maps = await db.query(
      'trip_points',
      where: 'tripSessionId = ?',
      whereArgs: [tripSessionId],
      orderBy: 'recordedAt ASC',
    );
    return maps.map(TripPoint.fromMap).toList();
  }

  // ---------------- Hazard markers ----------------

  Future<int> insertMarker(HazardMarker marker) async {
    final db = await database;
    return db.insert('hazard_markers', marker.toMap()..remove('id'));
  }

  Future<int> updateMarker(HazardMarker marker) async {
    final db = await database;
    return db.update(
      'hazard_markers',
      marker.toMap()..remove('id'),
      where: 'id = ?',
      whereArgs: [marker.id],
    );
  }

  Future<int> deleteMarker(int id) async {
    final db = await database;
    return db.delete('hazard_markers', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<HazardMarker>> getMarkers() async {
    final db = await database;
    final maps = await db.query('hazard_markers', orderBy: 'createdAt DESC');
    return maps.map(HazardMarker.fromMap).toList();
  }

  Future<List<HazardMarker>> getActiveMarkers() async {
    final db = await database;
    final maps = await db.query(
      'hazard_markers',
      where: 'active = ?',
      whereArgs: [1],
      orderBy: 'createdAt DESC',
    );
    return maps.map(HazardMarker.fromMap).toList();
  }

  // ---------------- Trip alerts ----------------

  Future<int> insertTripAlert(TripAlert alert) async {
    final db = await database;
    return db.insert('trip_alerts', alert.toMap()..remove('id'));
  }

  Future<List<TripAlert>> getTripAlerts(int tripSessionId) async {
    final db = await database;
    final maps = await db.query(
      'trip_alerts',
      where: 'tripSessionId = ?',
      whereArgs: [tripSessionId],
      orderBy: 'triggeredAt ASC',
    );
    return maps.map(TripAlert.fromMap).toList();
  }

  Future<void> close() async {
    if (_db != null && _db!.isOpen) {
      await _db!.close();
    }
    _db = null;
  }
}
