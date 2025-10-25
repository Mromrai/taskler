// lib/models/Task.dart

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

// This line is required to connect to the generated file
part 'Task.g.dart';

@HiveType(typeId: 0) // This tells Hive this is a class to save
class Task {
  @HiveField(0) // This is field index 0
  String content;

  @HiveField(1) // This is field index 1
  DateTime timestamp;

  @HiveField(2) // This is field index 2
  bool done;

  Task({required this.content, required this.timestamp, required this.done});

  // Your original factory and toMap methods
  // Hive doesn't use these, but they are fine to keep
  // if you use them for other things.
  factory Task.fromMap(Map data) {
    return Task(
      content: data["content"] as String,
      timestamp: data["timestamp"] as DateTime,
      done: data["done"] as bool,
    );
  }

  Map toMap() {
    return {"content": content, "timestamp": timestamp, "done": done};
  }
}
