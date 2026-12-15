import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/database/app_database.dart';
import '../domain/annotation_history.dart';
import '../domain/stroke.dart';
import '../domain/stroke_codec.dart';

class AnnotationRepository {
  AnnotationRepository(this._db);
  final AppDatabase _db;

  /// Loads all strokes of [page]. Rows with corrupt point data are skipped
  /// (and reported in debug builds) rather than failing the whole page.
  Future<List<Stroke>> load(int page) async {
    final rows = await _db.annotationsForPage(page);
    final out = <Stroke>[];
    for (final r in rows) {
      try {
        out.add(
          Stroke(
            id: r.id,
            type: StrokeType
                .values[r.type.clamp(0, StrokeType.values.length - 1)],
            color: r.color,
            width: r.strokeWidth,
            points: StrokeCodec.decode(r.pointsData),
            createdAt: r.createdAt,
            updatedAt: r.updatedAt,
            seq: r.seq,
          ),
        );
      } on FormatException catch (e) {
        debugPrint('Skipping corrupt annotation ${r.id}: $e');
      }
    }
    return out;
  }

  Future<void> write(List<PendingStroke> upserts, List<String> deleteIds) {
    return _db.applyAnnotationChanges(
      upserts: [
        for (final u in upserts)
          annotationCompanion(
            id: u.stroke.id,
            page: u.page,
            type: u.stroke.type.index,
            color: u.stroke.color,
            width: u.stroke.width,
            seq: u.stroke.seq,
            createdAt: u.stroke.createdAt,
            updatedAt: u.stroke.updatedAt,
            points: StrokeCodec.encode(u.stroke.points),
          ),
      ],
      deleteIds: deleteIds,
    );
  }
}

class PendingStroke {
  const PendingStroke(this.page, this.stroke);
  final int page;
  final Stroke stroke;
}

/// Collects stroke changes and writes them to storage in batches, so pointer
/// handling never waits on SQLite. Only *completed* edits are enqueued.
class AnnotationWriteBehind {
  AnnotationWriteBehind(
    this._repo, {
    this.delay = const Duration(milliseconds: 300),
  });

  final AnnotationRepository _repo;
  final Duration delay;

  // id -> pending upsert, or null for a pending delete.
  final Map<String, PendingStroke?> _pending = {};
  Timer? _timer;
  Future<void> _inFlight = Future.value();

  bool get hasPending => _pending.isNotEmpty;

  void enqueue(int page, StrokeChange change) {
    for (final s in change.upserts) {
      _pending[s.id] = PendingStroke(page, s);
    }
    for (final id in change.deleteIds) {
      _pending[id] = null;
    }
    _timer?.cancel();
    _timer = Timer(delay, () => unawaited(flush()));
  }

  /// Writes everything queued so far. Safe to call at any time (app pause,
  /// page disposal, tests); concurrent flushes are serialised.
  Future<void> flush() {
    _timer?.cancel();
    if (_pending.isEmpty) return _inFlight;
    final upserts = <PendingStroke>[];
    final deletes = <String>[];
    _pending.forEach((id, v) {
      if (v == null) {
        deletes.add(id);
      } else {
        upserts.add(v);
      }
    });
    _pending.clear();
    _inFlight = _inFlight.then((_) => _repo.write(upserts, deletes)).catchError(
      (Object e, StackTrace st) {
        // Put the work back so the next flush retries it.
        for (final u in upserts) {
          _pending.putIfAbsent(u.stroke.id, () => u);
        }
        for (final id in deletes) {
          _pending.putIfAbsent(id, () => null);
        }
        debugPrint('Annotation write failed: $e');
      },
    );
    return _inFlight;
  }

  void dispose() => _timer?.cancel();
}
