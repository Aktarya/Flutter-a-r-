import 'package:flutter/material.dart';

void main() {
  runApp(const TestPipelineApp());
}

class TestPipelineApp extends StatefulWidget {
  const TestPipelineApp({super.key});

  @override
  State<TestPipelineApp> createState() => _TestPipelineAppState();
}

class _TestPipelineAppState extends State<TestPipelineApp> {
  bool _darkMode = false;
  int _counter = 0;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Flutter Test APK',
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
      home: Scaffold(
        appBar: AppBar(
          title: const Text('Flutter APK Test'),
          centerTitle: true,
          actions: [
            IconButton(
              tooltip: 'Tema Degistir',
              icon: Icon(_darkMode ? Icons.light_mode : Icons.dark_mode),
              onPressed: () => setState(() => _darkMode = !_darkMode),
            ),
          ],
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Card(
              elevation: 2,
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.check_circle_outline, size: 64, color: Colors.green),
                    const SizedBox(height: 16),
                    const Text(
                      'Uctan Uca Derleme Basarili!',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Bu APK, Gemini -> GitHub Actions -> Google Drive hattiyla otomatik uretildi.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 24),
                    Text(
                      '$_counter',
                      style: const TextStyle(fontSize: 48, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: () => setState(() => _counter = 0),
                          icon: const Icon(Icons.refresh),
                          label: const Text('Sifirla'),
                        ),
                        const SizedBox(width: 12),
                        FilledButton.icon(
                          onPressed: () => setState(() => _counter++),
                          icon: const Icon(Icons.add),
                          label: const Text('Artir'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
