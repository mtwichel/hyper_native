import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide Element;

import '../core/local_date.dart';
import 'input_error.dart';
import 'registry.dart';

/// Opens Material's pickers for a date, a time, or one after the other.
class DateFieldView extends StatefulWidget {
  const DateFieldView(this.node, {super.key});
  final Node node;

  @override
  State<DateFieldView> createState() => _DateFieldViewState();
}

class _DateFieldViewState extends State<DateFieldView> {
  Node get node => widget.node;

  Future<void> _choose() async {
    final kind = DateKind.of(node.string('kind'));
    final (min, max) = (node.string('min'), node.string('max'));
    var value = kind.clamp(kind.parse(node.value) ?? kind.parse(kind.format(DateTime.now()))!, min, max);
    if (kind.hasDate) {
      final first = kind.parse(min) ?? DateTime.utc(math.min(1900, value.year));
      final last = kind.parse(max) ?? DateTime.utc(math.max(2100, value.year), 12, 31);
      final date = await showDatePicker(
        context: context,
        initialDate: value,
        firstDate: first,
        // The picker fails if the server mixed them up.
        lastDate: last.isBefore(first) ? first : last,
        builder: (_, child) => _InDeviceLanguage(child: child!),
      );
      if (date == null || !mounted) return;
      value = DateTime.utc(date.year, date.month, date.day, value.hour, value.minute);
    }
    if (kind.hasTime) {
      final time = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime(value),
        builder: (_, child) => _InDeviceLanguage(child: child!),
      );
      if (time == null || !mounted) return;
      value = DateTime.utc(value.year, value.month, value.day, time.hour, time.minute);
    }
    // The time picker has no limits of its own.
    node.value = kind.format(kind.clamp(value, min, max));
  }

  @override
  Widget build(BuildContext context) => _InDeviceLanguage(
    child: Builder(
      builder: (context) {
        final ThemeData(:textTheme) = Theme.of(context);
        final kind = DateKind.of(node.string('kind'));
        final value = kind.parse(node.value);
        final label = node.string('label') ?? '';
        final words = MaterialLocalizations.of(context);
        final text = value == null
            ? node.string('placeholder') ?? node.words.choose
            : [
                if (kind.hasDate) words.formatShortDate(value),
                if (kind.hasTime)
                  words.formatTimeOfDay(
                    TimeOfDay.fromDateTime(value),
                    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
                  ),
              ].join(', ');
        return ListTile(
          enabled: !node.isDisabled,
          onTap: _choose,
          title: Text(label),
          subtitle: ErrorText.of(node),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(text, style: textTheme.bodyLarge?.copyWith(color: valueColor(context, node))),
              if (value != null && node.boolean('clearable'))
                IconButton(
                  onPressed: node.isDisabled ? null : () => node.value = '',
                  tooltip: node.words.clear(label),
                  icon: const Icon(Icons.close),
                ),
            ],
          ),
        );
      },
    ),
  );
}

/// Dates follow the device's language, even in an app that has set up no translations.
class _InDeviceLanguage extends StatelessWidget {
  const _InDeviceLanguage({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final locale = View.of(context).platformDispatcher.locales
        .where(GlobalMaterialLocalizations.delegate.isSupported)
        .firstOrNull;
    if (locale == null) return child;
    return Localizations.override(
      context: context,
      locale: locale,
      delegates: GlobalMaterialLocalizations.delegates,
      child: child,
    );
  }
}
