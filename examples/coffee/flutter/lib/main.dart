import 'package:hyper_native/hyper_native.dart';
import 'package:material_ui/material_ui.dart' hide Element;

import 'components.dart';

/// run.sh can change it.
const _server = String.fromEnvironment('SERVER', defaultValue: 'http://localhost:4100/');

final _hyper = HyperController();

void main() {
  _hyper.listenForLinks();
  runApp(const CoffeeApp());
}

class CoffeeApp extends StatelessWidget {
  const CoffeeApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Coffee',
    restorationScopeId: 'app',
    theme: _theme(Brightness.light),
    darkTheme: _theme(Brightness.dark),
    home: HyperView(url: Uri.parse(_server), registry: _coffee, controller: _hyper),
  );

  static ThemeData _theme(Brightness brightness) => ThemeData(
    colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF7B4F2E), brightness: brightness),
  );
}

/// The coffee shop's own components, on top of the built-in ones.
final _coffee = Registry(catalog: 'coffee/1')
  ..icon('cup', Icons.local_cafe)
  ..component(
    'drink-card',
    (context, node) => DrinkCard(
      name: node.string('name') ?? '',
      note: node.string('note') ?? '',
      price: node.string('price') ?? '',
      color: _color(node.string('color')),
      isFavorite: node.boolean('favorite'),
    ),
  )
  ..component(
    'drink-hero',
    (context, node) => DrinkHero(color: _color(node.string('color')), price: node.string('price') ?? ''),
  )
  ..component(
    'order-progress',
    (context, node) => OrderProgress(step: node.integer('step') ?? 0, label: node.string('label') ?? ''),
  )
  ..input(
    'cup-size',
    initial: (_) => 'm',
    (context, node) => CupSizePicker(size: node.value, onSelect: (size) => node.value = size),
  );

Color _color(String? hex) => Color(0xFF000000 | (int.tryParse(hex ?? '', radix: 16) ?? 0x888888));
