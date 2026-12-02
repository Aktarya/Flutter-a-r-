import 'package:flutter/material.dart';
import 'screens/home_screen.dart';
import 'services/command_engine.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const CommandDeckApp());
}

class CommandDeckApp extends StatefulWidget {
  const CommandDeckApp({super.key});

  @override
  State<CommandDeckApp> createState() => _CommandDeckAppState();
}

class _CommandDeckAppState extends State<CommandDeckApp> {
  final CommandEngine _engine = CommandEngine();
  bool _darkMode = true;

  @override
  void initState() {
    super.initState();
    _engine.init();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Komut Paneli',
      themeMode: _darkMode ? ThemeMode.dark : ThemeMode.light,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.indigo,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: HomeScreen(
        engine: _engine,
        darkMode: _darkMode,
        onToggleTheme: () => setState(() => _darkMode = !_darkMode),
      ),
    );
  }
}
