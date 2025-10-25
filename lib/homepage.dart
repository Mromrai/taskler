import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:taskly/models/Task.dart';

class Homepage extends StatefulWidget {
  const Homepage({super.key});

  @override
  State<Homepage> createState() => _HomepageState();
}

class _HomepageState extends State<Homepage> {
  late double _deviceheight, _devicewidth;
  String? _newtaskrecord;
  Box? _box;
  @override
  Widget build(BuildContext context) {
    _deviceheight = MediaQuery.of(context).size.height;
    _devicewidth = MediaQuery.of(context).size.width;
    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        toolbarHeight: _deviceheight * 0.15,
        backgroundColor: Colors.redAccent,
        title: Text(
          "Taskly",
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 43),
        ),
      ),
      body: _tasksview(),
      floatingActionButton: _addtask(),
    );
  }

  Widget _addtask() {
    return FloatingActionButton(
      backgroundColor: Colors.red,
      onPressed: () {
        _displaytask(); // This calls the pop-up function
      },
      child: Icon(Icons.add, color: Colors.black),
    );
  }

  Widget _tasksview() {
    return FutureBuilder(
      future: Hive.openBox("task"),
      builder: (BuildContext _context, AsyncSnapshot _snapshot) {
        if (_snapshot.connectionState == ConnectionState.done) {
          _box = _snapshot.data;

          // --- THIS IS THE CRITICAL WRAPPER ---
          // It listens for changes to the box and rebuilds
          return ValueListenableBuilder(
            valueListenable: _box!.listenable(),
            builder: (context, Box box, _) {
              // Now, when you tap the ListTile, this builder will
              // re-run and call _tasklist() again.
              return _tasklist();
            },
          );
          // --- END OF WRAPPER ---
        } else {
          return Center(child: CircularProgressIndicator.adaptive());
        }
      },
    );
  }

  Widget _tasklist() {
    List tasks = _box!.values.toList();

    return ListView.builder(
      itemCount: tasks.length,
      itemBuilder: (BuildContext _context, int _index) {
        final task = tasks[_index] as Task;

        // --- WRAP YOUR LISTTILE WITH THE DISMISSIBLE WIDGET ---
        return Dismissible(
          // --- 1. PROVIDE A UNIQUE KEY ---
          // This is essential for Flutter to track the widget.
          key: Key(task.timestamp.toString() + _index.toString()),

          // --- 2. SET THE SWIPE DIRECTION ---
          direction: DismissDirection.endToStart, // Swipe from right-to-left
          // --- 3. THIS IS THE FUNCTION THAT RUNS AFTER SWIPING ---
          onDismissed: (direction) {
            // Delete the task from the Hive box at its index
            _box!.deleteAt(_index);
          },

          // --- 4. THIS IS THE RED "DELETE" BACKGROUND ---
          background: Container(
            color: Colors.red,
            alignment: Alignment.centerRight,
            padding: EdgeInsets.symmetric(horizontal: 20.0),
            child: Icon(Icons.delete, color: Colors.white),
          ),

          // --- 5. YOUR LISTTILE IS THE 'CHILD' ---
          child: ListTile(
            onTap: () {
              // This is your existing code to toggle the task
              Task updatedTask = Task(
                content: task.content,
                timestamp: task.timestamp,
                done: !task.done,
              );
              _box!.putAt(_index, updatedTask);
            },

            // Your existing UI code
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

  // Add this function inside your _HomepageState class
  void _addTask() {
    // Check if the user actually typed something
    if (_newtaskrecord != null && _newtaskrecord!.isNotEmpty) {
      // Create a new Task object
      final newTask = Task(
        content: _newtaskrecord!,
        timestamp: DateTime.now(),
        done: false,
      );

      // Add the new task to the box
      _box!.add(newTask);

      // Reset the text field for the next time
      setState(() {
        _newtaskrecord = null;
      });

      // Close the pop-up dialog
      Navigator.pop(context);
    }
  }

  void _displaytask() {
    showDialog(
      context: context,
      builder: (BuildContext _context) {
        return AlertDialog(
          title: Text("Add new Task!"),
          content: TextField(
            // --- UPDATED THIS ---
            // This saves the task when the user presses 'submit' on the keyboard
            onSubmitted: (_value) {
              _addTask(); // Call your new save function
            },
            // ---
            onChanged: (_value) {
              setState(() {
                _newtaskrecord = _value;
              });
            },
          ),

          // --- ADD THESE ACTIONS (BUTTONS) ---
          actions: [
            // Cancel Button
            TextButton(
              child: Text("Cancel"),
              onPressed: () {
                Navigator.pop(context); // Just close the dialog
              },
            ),
            // Add Button
            TextButton(
              child: Text("Add"),
              onPressed: () {
                _addTask(); // Call your new save function
              },
            ),
          ],
          // --- END OF ADDITION ---
        );
      },
    );
  }
}
