import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:taskly/models/Task.dart';
import 'package:taskly/providers/task_provider.dart';
import 'package:taskly/services/sync_manager.dart';

class Homepage extends StatefulWidget {
  const Homepage({super.key});

  @override
  State<Homepage> createState() => _HomepageState();
}

class _HomepageState extends State<Homepage> {
  late double _deviceheight, _devicewidth;
  String? _newtaskrecord;

  // Reference to SyncManager for pending syncs indicator
  final SyncManager _syncManager = SyncManager();

  @override
  Widget build(BuildContext context) {
    _deviceheight = MediaQuery.of(context).size.height;
    _devicewidth = MediaQuery.of(context).size.width;

    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        toolbarHeight: _deviceheight * 0.15,
        backgroundColor: Colors.redAccent,
        title: Column(
          children: [
            const Text(
              "Taskly",
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 43),
            ),
            // Display pending syncs counter
            _buildPendingSyncsIndicator(),
          ],
        ),
      ),
      body: _tasksview(),
      floatingActionButton: _addtask(),
    );
  }

  /// Widget to display pending syncs counter
  Widget _buildPendingSyncsIndicator() {
    return ValueListenableBuilder<int>(
      valueListenable: _syncManager.pendingSyncCount,
      builder: (context, count, child) {
        if (count == 0) {
          return const SizedBox.shrink();
        }
        return Container(
          margin: const EdgeInsets.only(top: 4),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.orange,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.sync, size: 14, color: Colors.white),
              const SizedBox(width: 4),
              Text(
                '$count pending',
                style: const TextStyle(
                  fontSize: 12,
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _addtask() {
    return FloatingActionButton(
      backgroundColor: Colors.red,
      onPressed: () {
        _displaytask();
      },
      child: const Icon(Icons.add, color: Colors.black),
    );
  }

  Widget _tasksview() {
    return Consumer<TaskProvider>(
      builder: (context, taskProvider, child) {
        if (taskProvider.isLoading) {
          return const Center(child: CircularProgressIndicator.adaptive());
        }
        return _tasklist(taskProvider.tasks);
      },
    );
  }

  Widget _tasklist(List<Task> tasks) {
    return ListView.builder(
      itemCount: tasks.length,
      itemBuilder: (BuildContext context, int index) {
        final task = tasks[index];

        return Dismissible(
          key: Key(task.timestamp.toString() + index.toString()),
          direction: DismissDirection.endToStart,
          onDismissed: (direction) {
            // Delete task using Provider
            context.read<TaskProvider>().deleteTask(index);
          },
          background: Container(
            color: Colors.red,
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.symmetric(horizontal: 20.0),
            child: const Icon(Icons.delete, color: Colors.white),
          ),
          child: ListTile(
            onTap: () {
              // Toggle task using Provider
              context.read<TaskProvider>().toggleTask(index);
            },
            title: Text(
              task.content,
              style: TextStyle(
                decoration: task.done
                    ? TextDecoration.lineThrough
                    : TextDecoration.none,
              ),
            ),
            subtitle: Text(task.timestamp.toString()),
            trailing: Icon(
              task.done ? Icons.check_box : Icons.check_box_outline_blank,
              color: Colors.red,
            ),
          ),
        );
      },
    );
  }

  void _addTask() {
    if (_newtaskrecord != null && _newtaskrecord!.isNotEmpty) {
      // Add task using Provider
      context.read<TaskProvider>().addTask(_newtaskrecord!);

      setState(() {
        _newtaskrecord = null;
      });

      Navigator.pop(context);
    }
  }

  void _displaytask() {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text("Add new Task!"),
          content: TextField(
            onSubmitted: (_value) {
              _addTask();
            },
            onChanged: (_value) {
              setState(() {
                _newtaskrecord = _value;
              });
            },
          ),
          actions: [
            TextButton(
              child: const Text("Cancel"),
              onPressed: () {
                Navigator.pop(context);
              },
            ),
            TextButton(
              child: const Text("Add"),
              onPressed: () {
                _addTask();
              },
            ),
          ],
        );
      },
    );
  }
}
