import 'dart:convert';
import 'dart:io';
import 'package:jaunt/features/routing/domain/models.dart';

/// Real backend responses captured by scripts/export_frontend_fixtures.py.
Map fixture(String name) => jsonDecode(File('test/fixtures/$name.json').readAsStringSync()) as Map;

CompareResult compareFixture(String name) => CompareResult.fromJson(fixture(name));

List jsonDecodeFile(String name) => jsonDecode(File('test/fixtures/$name.json').readAsStringSync()) as List;
