import 'package:hyper_native/hyper_native.dart';
import 'package:material_ui/material_ui.dart';

/// run.sh can change it.
const _server = String.fromEnvironment('SERVER', defaultValue: 'http://localhost:__PORT__/');

void main() => runApp(const MainApp());

class MainApp extends StatelessWidget {
  const MainApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: '__NAME__',
    // Lets the user return to the same place after the system ends the app.
    restorationScopeId: 'app',
    theme: _theme(Brightness.light),
    darkTheme: _theme(Brightness.dark),
    home: HyperView(url: Uri.parse(_server), registry: _registry),
  );

  static ThemeData _theme(Brightness brightness) =>
      ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo, brightness: brightness));
}

/// This app's own components, on top of the built-in ones.
final _registry = Registry(catalog: '__SLUG__/1');
