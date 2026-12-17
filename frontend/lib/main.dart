import 'package:flutter/material.dart';
import 'core/theme.dart';
import 'features/map/presentation/map_screen.dart';

void main() => runApp(const JauntApp());

class JauntApp extends StatelessWidget {
  const JauntApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
      title: 'JAUNT', debugShowCheckedModeBanner: false, theme: jauntTheme(Brightness.light), darkTheme: jauntTheme(Brightness.dark),
      home: const MapScreen());
}
