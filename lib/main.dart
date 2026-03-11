import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:taskly/homepage.dart';
import 'package:taskly/providers/task_provider.dart';
import 'package:hive_flutter/hive_flutter.dart';

// Import Task model and adapter
import 'package:taskly/models/Task.dart';

// Import SyncTask model and adapter
import 'package:taskly/models/SyncTask.dart';

// Import SyncManager
import 'package:taskly/services/sync_manager.dart';

// Import Firebase
import 'package:firebase_core/firebase_core.dart';

void main() async {
  // Initialize Flutter binding
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize Hive FIRST (no network dependency)
  await Hive.initFlutter();

  // Register Hive adapters
  Hive.registerAdapter(TaskAdapter());
  Hive.registerAdapter(SyncTaskAdapter());

  // Initialize Firebase with a timeout to prevent indefinite hanging
  try {
    await Firebase.initializeApp().timeout(const Duration(seconds: 30));
    print('Firebase initialized successfully');
  } on TimeoutException {
    print(
      'WARNING: Firebase initialization timed out - running in offline mode',
    );
  } catch (e) {
    print('WARNING: Firebase initialization failed: $e');
    print('App will continue in offline mode');
  }

  // Initialize SyncManager (non-blocking, can work offline)
  try {
    await SyncManager().initialize();
  } catch (e) {
    print('WARNING: SyncManager initialization failed: $e');
    print('Sync features disabled');
  }

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => TaskProvider()..initialize()),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        title: "taskly",
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
        ),
        home: const Homepage(),
      ),
    );
  }
}
