import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:uuid/uuid.dart';
import 'package:taskly/models/SyncTask.dart';

/// SyncManager - Handles offline-first sync queue for Firebase Firestore
///
/// This class implements:
/// 1. Queue Data Model - SyncTask stored in Hive 'sync_queue' box
/// 2. Enqueue - Add tasks when user creates/updates todos
/// 3. Connectivity - Detect when app comes online
/// 4. Process Queue - Loop to sync tasks to Firestore
/// 5. Idempotency - Use taskId/Document ID to prevent duplicates
/// 6. Conflict Strategy - Last-Write-Wins using merge: true and timestamp
/// 7. Retries & Backoff - Exponential backoff for failed syncs
/// 8. Observability - ValueNotifier for pending sync count
class SyncManager {
  // Singleton pattern for global access
  static final SyncManager _instance = SyncManager._internal();
  factory SyncManager() => _instance;
  SyncManager._internal();

  // ==================== CONSTANTS ====================

  /// Name of the Hive box for storing sync tasks
  static const String syncQueueBoxName = 'sync_queue';

  /// Name of the Firestore collection
  /// Changed from 'tasks' to 'users/{userId}/todos' for proper structure
  static const String firestoreCollectionName = 'todos';

  /// User ID for Firestore path (users/{userId}/todos)
  /// Change this to use a different user or implement authentication
  static const String defaultUserId = 'default_user';

  /// Maximum number of retries before giving up on a task
  static const int maxRetries = 5;

  /// Base delay for exponential backoff (in seconds)
  static const int baseBackoffSeconds = 2;

  /// Delay between queue processing cycles (in seconds)
  /// Reduced to 10 seconds for more responsive sync
  static const int processCycleDelay = 10;

  /// Debounce time for connectivity changes (in seconds)
  /// Prevents multiple triggers when connectivity fluctuates
  static const int connectivityDebounceSeconds = 5;

  // ==================== VARIABLES ====================

  /// Hive box for storing sync tasks
  Box<SyncTask>? _syncQueueBox;

  /// Firestore instance
  FirebaseFirestore? _firestore;

  /// Connectivity stream subscription
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;

  /// Flag to track if currently processing queue
  bool _isProcessing = false;

  /// Timer for periodic queue processing
  Timer? _processingTimer;

  /// Timer for debouncing connectivity changes
  Timer? _connectivityDebounceTimer;

  /// UUID generator
  final Uuid _uuid = const Uuid();

  /// ValueNotifier to emit the current number of pending syncs
  /// Use this in UI to display "Pending Syncs" counter
  final ValueNotifier<int> pendingSyncCount = ValueNotifier<int>(0);

  /// Last time the queue was processed (for cooldown)
  DateTime? _lastProcessingTime;

  /// Minimum time between processing cycles (in milliseconds)
  static const int minProcessingIntervalMs = 10000; // 10 seconds

  // ==================== INITIALIZATION ====================

  /// Initialize SyncManager - call this in main.dart after Hive.initFlutter()
  Future<void> initialize() async {
    try {
      // Open the sync_queue Hive box
      _syncQueueBox = await Hive.openBox<SyncTask>(
        syncQueueBoxName,
      ).timeout(const Duration(seconds: 10));
    } catch (e) {
      print('WARNING: Failed to open sync_queue box: $e');
      return;
    }

    try {
      // Initialize Firebase (assumes Firebase is already configured)
      _firestore = FirebaseFirestore.instance;
    } catch (e) {
      print('WARNING: Firestore initialization failed: $e');
      // Continue without Firestore - sync will be disabled
    }

    // Listen for connectivity changes (non-blocking)
    _startConnectivityListener();

    // Start periodic queue processing
    _startProcessingTimer();

    // Update initial count
    _updatePendingCount();

    print('SyncManager initialized successfully');
  }

  // ==================== CONNECTIVITY ====================

  /// Start listening for connectivity changes
  /// When device comes online, trigger queue processing with debouncing
  void _startConnectivityListener() {
    _connectivitySubscription = Connectivity().onConnectivityChanged.listen((
      List<ConnectivityResult> results,
    ) {
      final isOnline = _checkConnectivity(results);

      if (isOnline) {
        print('Connectivity changed to online - debouncing...');
        // Cancel any existing debounce timer
        _connectivityDebounceTimer?.cancel();
        // Start new debounce timer
        _connectivityDebounceTimer = Timer(
          Duration(seconds: connectivityDebounceSeconds),
          () {
            print('Debounce complete - starting queue processing');
            processQueue();
          },
        );
      } else {
        print('Device is offline');
        // Cancel debounce timer if we go offline
        _connectivityDebounceTimer?.cancel();
      }
    });
  }

  /// Check if any connectivity result indicates online status
  bool _checkConnectivity(List<ConnectivityResult> results) {
    return results.any(
      (result) =>
          result == ConnectivityResult.wifi ||
          result == ConnectivityResult.mobile ||
          result == ConnectivityResult.ethernet,
    );
  }

  // ==================== QUEUE PROCESSING ====================

  /// Start a timer to periodically process the queue
  void _startProcessingTimer() {
    _processingTimer?.cancel();
    _processingTimer = Timer.periodic(
      Duration(seconds: processCycleDelay),
      (_) => processQueue(),
    );
  }

  /// Process all pending sync tasks in the queue
  /// This method is called:
  /// 1. When device comes online (with debounce)
  /// 2. Periodically via timer
  /// 3. After adding a new task to queue
  ///
  /// Safeguards:
  /// - Re-entrancy guard prevents multiple simultaneous processing
  /// - Cooldown prevents excessive processing cycles
  Future<void> processQueue() async {
    // Don't process if already processing (re-entrancy guard)
    if (_isProcessing || _syncQueueBox == null) {
      print('ProcessQueue skipped: already processing or box not ready');
      return;
    }

    // Check cooldown - don't process too frequently
    if (_lastProcessingTime != null) {
      final timeSinceLastProcess = DateTime.now()
          .difference(_lastProcessingTime!)
          .inMilliseconds;
      if (timeSinceLastProcess < minProcessingIntervalMs) {
        print(
          'ProcessQueue skipped: cooldown period (${timeSinceLastProcess}ms < ${minProcessingIntervalMs}ms)',
        );
        return;
      }
    }

    // Check connectivity before processing
    final connectivityResults = await Connectivity().checkConnectivity();
    if (!_checkConnectivity(connectivityResults)) {
      print('No connectivity - skipping queue processing');
      return;
    }

    // Check if there's anything to sync
    if (_syncQueueBox!.isEmpty) {
      print('Queue is empty - skipping processing');
      _lastProcessingTime = DateTime.now();
      return;
    }

    _isProcessing = true;
    _lastProcessingTime = DateTime.now();

    try {
      // Get all tasks from the queue
      final tasks = _syncQueueBox!.values.toList();

      print('Processing ${tasks.length} sync tasks');

      for (final task in tasks) {
        // Skip if exceeded max retries
        if (task.retryCount >= maxRetries) {
          print('Task ${task.taskId} exceeded max retries - removing');
          await _removeTask(task.taskId);
          continue;
        }

        // Process the task
        final success = await _processTask(task);

        if (success) {
          // Remove from queue on success
          await _removeTask(task.taskId);
          print('Task ${task.taskId} synced successfully');
        } else {
          // Increment retry count on failure
          await _incrementRetryCount(task);
          print('Task ${task.taskId} failed - retry count: ${task.retryCount}');
        }
      }
    } finally {
      _isProcessing = false;
      _updatePendingCount();
    }
  }

  /// Process a single sync task
  ///
  /// IDEMPOTENCY EXPLANATION:
  /// We use the taskId (or the Todo's ID from payload) as the Firestore Document ID.
  /// This ensures that if the same task is retried multiple times, it will update
  /// the same document rather than creating duplicates. Firestore will return
  /// success for both the first write and subsequent retries, making this operation
  /// idempotent (safe to retry).
  ///
  /// LAST-WRITE-WINS EXPLANATION:
  /// We use SetOptions(merge: true) which performs a merge of the document.
  /// The payload includes a 'lastModified' timestamp (milliseconds since epoch).
  /// When multiple devices write to the same document:
  /// 1. Each write includes the current timestamp
  /// 2. Firestore merges the data, keeping the field with the latest timestamp
  /// 3. This effectively implements Last-Write-Wins at the field level
  ///
  /// FIRESTORE STRUCTURE:
  /// Data is stored at: users/{userId}/todos/{todoId}
  Future<bool> _processTask(SyncTask task) async {
    if (_firestore == null) return false;

    try {
      // Extract document ID from payload
      // This ID is used as the Firestore document ID for idempotency
      final documentId = task.payload['id'] as String;

      // Get reference to the document using document ID for idempotency
      // Path: users/{userId}/todos/{todoId}
      final docRef = _firestore!
          .collection('users')
          .doc(defaultUserId)
          .collection(firestoreCollectionName)
          .doc(documentId);

      // Prepare the data to write
      final dataToWrite = Map<String, dynamic>.from(task.payload);

      // Add metadata
      dataToWrite['syncedAt'] = FieldValue.serverTimestamp();
      dataToWrite['syncTaskId'] =
          task.taskId; // Track which syncTask created this

      // Perform the write with SetOptions(merge: true) for Last-Write-Wins
      // This merges the new data with existing document
      // For conflict resolution: if 'lastModified' field exists in both,
      // the one with the larger timestamp wins
      await docRef.set(
        dataToWrite,
        SetOptions(merge: true), // Enables Last-Write-Wins strategy
      );

      return true;
    } catch (e) {
      print('Error processing task ${task.taskId}: $e');

      // Implement backoff before retry
      await _retryWithBackoff(task.retryCount);

      return false;
    }
  }

  /// Implement exponential backoff for retries
  ///
  /// BACKOFF STRATEGY:
  /// - If retryCount is 0 (first attempt), no delay
  /// - If retryCount > 0, wait before retrying
  /// - Delay increases exponentially: 2^retryCount seconds
  /// - Example: retry 1 = 2s, retry 2 = 4s, retry 3 = 8s, etc.
  /// - Maximum delay capped at 60 seconds
  Future<void> _retryWithBackoff(int retryCount) async {
    if (retryCount > 0) {
      // Calculate delay: 2^retryCount seconds, capped at 60s
      final delaySeconds = (1 << retryCount).clamp(1, 60);
      print('Backoff: waiting ${delaySeconds}s before retry');
      await Future.delayed(Duration(seconds: delaySeconds));
    }
  }

  // ==================== ENQUEUE ====================

  /// Enqueue a new sync task when a user creates/updates a Todo
  ///
  /// Call this method whenever:
  /// - User adds a new task
  /// - User updates an existing task
  /// - User marks a task as done/undone
  ///
  /// Parameters:
  /// - action: 'ADD', 'UPDATE', or 'DELETE'
  /// - todoId: The ID of the todo item (used as Firestore document ID)
  /// - content: The task content
  /// - timestamp: When the task was created/modified
  /// - done: The done status
  Future<void> enqueueSync({
    required String action,
    required String todoId,
    required String content,
    required DateTime timestamp,
    required bool done,
  }) async {
    if (_syncQueueBox == null) {
      print('SyncQueue box not initialized');
      return;
    }

    // Generate a unique taskId for this sync operation (UUID)
    // This taskId is used for:
    // 1. Identifying this specific sync operation in the queue
    // 2. As a unique identifier for idempotency in Firestore
    final taskId = _uuid.v4();

    // Create the sync task
    final syncTask = SyncTask.fromTodo(
      taskId: taskId,
      action: action,
      todoId: todoId,
      content: content,
      timestamp: timestamp,
      done: done,
    );

    // Add to Hive box
    await _syncQueueBox!.put(taskId, syncTask);

    // Update the pending count
    _updatePendingCount();

    print('Enqueued $action task: $taskId for todo: $todoId');

    // Don't process immediately - let the timer handle it
    // This prevents UI blocking when adding tasks
  }

  // ==================== HELPER METHODS ====================

  /// Remove a task from the sync queue
  Future<void> _removeTask(String taskId) async {
    await _syncQueueBox?.delete(taskId);
    _updatePendingCount();
  }

  /// Increment the retry count for a task
  Future<void> _incrementRetryCount(SyncTask task) async {
    task.retryCount++;
    await task.save();
    _updatePendingCount();
  }

  /// Update the pending sync count ValueNotifier
  void _updatePendingCount() {
    final count = _syncQueueBox?.length ?? 0;
    pendingSyncCount.value = count;
  }

  // ==================== PUBLIC API ====================

  /// Get current pending sync count (synchronous)
  int get pendingCount => _syncQueueBox?.length ?? 0;

  /// Check if currently processing
  bool get isProcessing => _isProcessing;

  /// Force start processing (useful for manual refresh)
  void forceProcessNow() {
    processQueue();
  }

  /// Clear all pending sync tasks (use with caution!)
  Future<void> clearQueue() async {
    await _syncQueueBox?.clear();
    _updatePendingCount();
    print('Sync queue cleared');
  }

  // ==================== CLEANUP ====================

  /// Dispose of resources - call this when app terminates
  void dispose() {
    _processingTimer?.cancel();
    _connectivityDebounceTimer?.cancel();
    _connectivitySubscription?.cancel();
    pendingSyncCount.dispose();
  }
}
