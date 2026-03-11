import 'package:hive/hive.dart';

part 'SyncTask.g.dart';

/// SyncTask Model for Offline-First Sync Queue
///
/// This model represents a sync operation that needs to be performed
/// when the device is back online. It is stored in the 'sync_queue' Hive box.
@HiveType(typeId: 1)
class SyncTask extends HiveObject {
  /// Unique identifier for this sync task (UUID).
  /// Used for idempotency - ensures the same task isn't processed twice.
  @HiveField(0)
  String taskId;

  /// The action type: 'ADD', 'UPDATE', or 'DELETE'
  @HiveField(1)
  String action;

  /// The todo data to be synced. Contains the Task's content, timestamp, and done status.
  @HiveField(2)
  Map<String, dynamic> payload;

  /// Number of times this task has been retried
  @HiveField(3)
  int retryCount;

  /// When this sync task was created
  @HiveField(4)
  DateTime timestamp;

  SyncTask({
    required this.taskId,
    required this.action,
    required this.payload,
    this.retryCount = 0,
    required this.timestamp,
  });

  /// Factory constructor to create a SyncTask from a Todo action
  factory SyncTask.fromTodo({
    required String taskId,
    required String action,
    required String todoId,
    required String content,
    required DateTime timestamp,
    required bool done,
  }) {
    return SyncTask(
      taskId: taskId,
      action: action,
      payload: {
        'id': todoId, // Document ID for Firestore
        'content': content,
        'timestamp': timestamp,
        'done': done,
        'lastModified':
            DateTime.now().millisecondsSinceEpoch, // For Last-Write-Wins
      },
      retryCount: 0,
      timestamp: DateTime.now(),
    );
  }
}
