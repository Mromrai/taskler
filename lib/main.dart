import 'package:flutter/material.dart';
import 'package:taskly/homepage.dart';
import 'package:hive_flutter/hive_flutter.dart';
// Add this import to get the TaskAdapter
// --- ADD THIS IMPORT ---
import 'package:taskly/models/Task.dart'; // Import your Task class

// -----------------------

void main() async {
  // --- ADD THIS LINE ---

  WidgetsFlutterBinding.ensureInitialized();
  // -------------------

  // initFlutter() doesn't need an argument unless you're
  // specifying a sub-directory.
  await Hive.initFlutter();

  // --- THIS IS THE CRITICAL LINE YOU ARE MISSING ---
  Hive.registerAdapter(TaskAdapter());
  // ------------------------------------------------

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: "taskly",
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
      ),
      home: Homepage(),
    );
  }
}
