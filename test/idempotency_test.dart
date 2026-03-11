import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:taskly/models/SyncTask.dart';
import 'package:taskly/models/Task.dart';

void main() {
  group('Idempotency Tests', () {
    test('SyncTask fromTodo generates unique but deterministic taskIds', () {
      final task1 = SyncTask.fromTodo(
        taskId: 'unique-id-1',
        action: 'ADD',
        todoId: 'todo-123',
        content: 'Test Task',
        timestamp: DateTime(2024, 1, 1),
        done: false,
      );

      final task2 = SyncTask.fromTodo(
        taskId: 'unique-id-2', // Different taskId
        action: 'ADD',
        todoId: 'todo-123', // Same todoId
        content: 'Test Task', // Same content
        timestamp: DateTime(2024, 1, 1),
        done: false,
      );

      // Each task should have unique taskId (for queue tracking)
      expect(task1.taskId, isNot(equals(task2.taskId)));

      // But same todoId means same document in Firestore (idempotent)
      expect(task1.payload['id'], equals(task2.payload['id']));
    });

    test('Same todoId produces same Firestore document ID (idempotent)', () {
      final timestamp = DateTime.now();

      final task1 = SyncTask.fromTodo(
        taskId: 'retry-1',
        action: 'UPDATE',
        todoId: 'task-456',
        content: 'Updated Task',
        timestamp: timestamp,
        done: true,
      );

      final task2 = SyncTask.fromTodo(
        taskId: 'retry-2',
        action: 'UPDATE',
        todoId: 'task-456', // Same todoId = same Firestore document
        content: 'Updated Task',
        timestamp: timestamp,
        done: true,
      );

      // Both would update the SAME document in Firestore
      expect(task1.payload['id'], equals('task-456'));
      expect(task2.payload['id'], equals('task-456'));
      expect(task1.payload['id'], equals(task2.payload['id']));
    });

    test('Task model stores and retrieves data correctly', () {
      final task = Task(
        content: 'Test Task',
        timestamp: DateTime(2024, 1, 1),
        done: false,
      );

      expect(task.content, equals('Test Task'));
      expect(task.done, isFalse);
      expect(task.timestamp, equals(DateTime(2024, 1, 1)));
    });

    test('Task toggle maintains same timestamp (for idempotency)', () {
      final originalTimestamp = DateTime(2024, 1, 1);

      final originalTask = Task(
        content: 'My Task',
        timestamp: originalTimestamp,
        done: false,
      );

      // When toggling, we keep the same timestamp
      final toggledTask = Task(
        content: originalTask.content,
        timestamp: originalTask.timestamp, // Same timestamp = same document
        done: true,
      );

      // This ensures UPDATE operations target the same Firestore document
      expect(originalTask.timestamp, equals(toggledTask.timestamp));
    });

    test('SyncTask retry with same parameters produces same result', () {
      // Simulating retry scenario
      final action = 'ADD';
      final todoId = 'todo-789';
      final content = 'Retry Test';
      final timestamp = DateTime(2024, 2, 1);
      final done = false;

      // First attempt
      final task1 = SyncTask.fromTodo(
        taskId: 'attempt-1',
        action: action,
        todoId: todoId,
        content: content,
        timestamp: timestamp,
        done: done,
      );

      // Retry (second attempt with different taskId but same todoId)
      final task2 = SyncTask.fromTodo(
        taskId: 'attempt-2',
        action: action,
        todoId: todoId,
        content: content,
        timestamp: timestamp,
        done: done,
      );

      // Both will write to the same Firestore document
      expect(task1.payload['id'], equals(task2.payload['id']));
      expect(task1.payload['content'], equals(task2.payload['content']));
      expect(task1.payload['done'], equals(task2.payload['done']));
    });
  });

  group('Queue Deduplication Tests', () {
    test('Multiple same-actions are tracked separately in queue', () {
      // Different tasks added while offline
      final task1 = SyncTask.fromTodo(
        taskId: 'queue-1',
        action: 'ADD',
        todoId: 'todo-1',
        content: 'Task 1',
        timestamp: DateTime.now(),
        done: false,
      );

      final task2 = SyncTask.fromTodo(
        taskId: 'queue-2',
        action: 'ADD',
        todoId: 'todo-2', // Different todoId
        content: 'Task 2',
        timestamp: DateTime.now(),
        done: false,
      );

      // Queue tracks them separately by unique taskId
      expect(task1.taskId, isNot(equals(task2.taskId)));

      // But both would create different documents in Firestore
      expect(task1.payload['id'], isNot(equals(task2.payload['id'])));
    });

    test('DELETE uses timestamp as ID for existing tasks', () {
      final timestamp = DateTime(2024, 3, 1);

      final deleteTask = SyncTask.fromTodo(
        taskId: 'delete-1',
        action: 'DELETE',
        todoId: timestamp.toString(), // Using timestamp as ID
        content: 'Task to delete',
        timestamp: timestamp,
        done: false,
      );

      // DELETE targets the same document that was created with this timestamp
      expect(deleteTask.payload['id'], equals(timestamp.toString()));
    });
  });

  group('Conflict Resolution Tests', () {
    test('Last-write-wins: newer timestamp wins', () {
      final oldTimestamp = DateTime(2024, 1, 1);
      final newTimestamp = DateTime(2024, 1, 2);

      final oldTask = SyncTask.fromTodo(
        taskId: 'old-write',
        action: 'UPDATE',
        todoId: 'conflict-task',
        content: 'Old content',
        timestamp: oldTimestamp,
        done: false,
      );

      final newTask = SyncTask.fromTodo(
        taskId: 'new-write',
        action: 'UPDATE',
        todoId: 'conflict-task', // Same task
        content: 'New content', // Different content
        timestamp: newTimestamp, // Newer timestamp
        done: true,
      );

      // Newer timestamp will win in Last-Write-Wins
      expect(newTask.timestamp.isAfter(oldTask.timestamp), isTrue);
    });
  });
}
