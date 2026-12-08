import 'dart:convert';

import 'package:floor_plan_kit/floor_plan_kit.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

void main() => runApp(const ExampleApp());

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'floor_plan_kit',
    theme: ThemeData(colorSchemeSeed: const Color(0xFF2563EB)),
    home: const PlanScreen(),
  );
}

class PlanScreen extends StatefulWidget {
  const PlanScreen({super.key});

  @override
  State<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends State<PlanScreen> {
  // The whole plan is one JSON document. Load it from wherever you keep it.
  final _controller = PlanController();
  bool _editing = true;

  @override
  void initState() {
    super.initState();
    // Save on every change. Here it is only printed.
    _controller.addListener(() => debugPrint(jsonEncode(_controller.document.toJson())));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Floor plan'),
        actions: [
          TextButton(onPressed: () => setState(() => _editing = !_editing), child: Text(_editing ? 'Preview' : 'Edit')),
        ],
      ),
      body: _editing
          ? PlanEditor(
              controller: _controller,
              // Lets you add your own mark types from the palette. A real
              // app would save `catalog.legendToJson()` here.
              onCatalogChanged: (catalog) {},
              onMarkPlaced: (mark) => ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text('Placed ${mark.label.isEmpty ? mark.type : mark.label}'))),
            )
          : PlanView(
              document: _controller.document,
              floorId: _controller.floorId,
              onRoomTap: (room) => ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text('${room.name}: ${room.area} sq ft'))),
            ),
    );
  }
}
