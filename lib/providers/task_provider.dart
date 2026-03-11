import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:taskly/models/Task.dart';
import 'package:taskly/services/sync_manager.dart';

/// TaskProvider - State management for tasks using Provider pattern
///
/// This provider manages:
/// - Loading tasks from Hive
/// - Adding, updating, and deleting tasks
/// - Syncing with Firestore via SyncManager
/// - Notifying listeners when tasks change
class TaskProvider extends ChangeNotifier {
  List<Task> _tasks = [];
  bool _isLoading = false;
  Box? _box;
  final SyncManager _syncManager = SyncManager();

  // Getters
  List<Task> get tasks => _tasks;
  bool get isLoading => _isLoading;
  int get pendingSyncCount => _syncManager.pendingCount;
  ValueNotifier<int> get pendingSyncCountNotifier =>
      _syncManager.pendingSyncCount;

  /// Initialize the provider and load tasks from Hive
  Future<void> initialize() async {
    _isLoading = true;
    notifyListeners();

    try {
      _box = await Hive.openBox("task");
      _loadTasks();
    } catch (e) {
      print('Error initializing TaskProvider: $e');
    }

    _isLoading = false;
    notifyListeners();
  }

  /// Load all tasks from Hive box
  void _loadTasks() {
    if (_box != null) {
      _tasks = _box!.values.toList().cast<Task>();
      // Sort by timestamp (newest first)
      _tasks.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    }
  }

  /// Add a new task
  Future<void> addTask(String content) async {
    if (content.isEmpty) return;

    final newTask = Task(
      content: content,
      timestamp: DateTime.now(),
      done: false,
    );

    // Add to Hive
    await _box!.add(newTask);

    // Reload tasks
    _loadTasks();
    notifyListeners();

    // Enqueue sync to Firestore
    _syncManager.enqueueSync(
      action: 'ADD',
      todoId: DateTime.now().millisecondsSinceEpoch.toString(),
      content: content,
      timestamp: newTask.timestamp,
      done: false,
    );
  }

  /// Toggle task done status
  Future<void> toggleTask(int index) async {
    if (index < 0 || index >= _tasks.length) return;

    final task = _tasks[index];
    final updatedTask = Task(
      content: task.content,
      timestamp: task.timestamp,
      done: !task.done,
    );

    // Update in Hive
    await _box!.putAt(index, updatedTask);

    // Reload tasks
    _loadTasks();
    notifyListeners();

    // Enqueue sync to Firestore
    _syncManager.enqueueSync(
      action: 'UPDATE',
      todoId: task.timestamp.toString(),
      content: task.content,
      timestamp: task.timestamp,
      done: !task.done,
    );
  }

  /// Delete a task
  Future<void> deleteTask(int index) async {
    if (index < 0 || index >= _tasks.length) return;

    final task = _tasks[index];

    // Delete from Hive
    await _box!.deleteAt(index);

    // Reload tasks
    _loadTasks();
    notifyListeners();

    // Enqueue sync to Firestore (DELETE)
    _syncManager.enqueueSync(
      action: 'DELETE',
      todoId: task.timestamp.toString(),
      content: task.content,
      timestamp: task.timestamp,
      done: task.done,
    );
  }

  /// Refresh tasks from Hive
  void refresh() {
    _loadTasks();
    notifyListeners();
  }

  /// Clear all tasks
  Future<void> clearAll() async {
    await _box!.clear();
    _tasks = [];
    notifyListeners();
  }
}
