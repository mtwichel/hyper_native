import 'dart:async';

import 'package:material_ui/material_ui.dart' hide Element;

import '../core/hyper_app.dart';
import 'registry.dart';

/// The tabs with [content] beside them: a rail at the side of a large window, or else a bar at the bottom.
///
/// The content has the same place in both, so it keeps its state when the window is resized.
class TabShell extends StatelessWidget {
  const TabShell({super.key, required this.app, required this.content});
  final HyperApp app;
  final Widget content;

  @override
  Widget build(BuildContext context) {
    final icons = HyperScope.of(context).registry;
    final size = MediaQuery.sizeOf(context);
    // Material has neither for one tab.
    final hasTabs = app.tabs.length > 1;
    // Material's own limits. A phone on its side is wide enough, but has no room for a rail.
    final isLarge = hasTabs && size.width >= 600 && size.height >= 480;
    final selected = app.tabs.indexWhere((tab) => tab.id == app.selectedTab);

    void choose(int index) {
      final tab = app.tabs[index];
      // Tapping the current tab goes back to its start.
      unawaited(index == selected ? app.setPath(const [], tab.layer) : app.select(tab.id));
    }

    final tabs = [
      for (final tab in app.tabs)
        (
          title: tab.element['title'] ?? '',
          icon: Badge(
            isLabelVisible: tab.element['badge'] != null,
            label: Text(tab.element['badge'] ?? ''),
            child: Icon(icons.iconNamed(tab.element['icon'] ?? '')),
          ),
        ),
    ];
    final isRightToLeft = Directionality.of(context) == TextDirection.rtl;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isLarge)
            NavigationRail(
              key: const ValueKey('rail'),
              selectedIndex: selected,
              onDestinationSelected: choose,
              labelType: NavigationRailLabelType.all,
              scrollable: true,
              destinations: [
                for (final (:title, :icon) in tabs)
                  NavigationRailDestination(
                    icon: icon,
                    label: Text(title, textAlign: TextAlign.center),
                  ),
              ],
            ),
          Expanded(
            key: const ValueKey('content'),
            // The rail has left room for the camera already.
            child: MediaQuery.removePadding(
              context: context,
              removeLeft: isLarge && !isRightToLeft,
              removeRight: isLarge && isRightToLeft,
              child: content,
            ),
          ),
        ],
      ),
      bottomNavigationBar: !hasTabs || isLarge
          ? null
          : NavigationBar(
              selectedIndex: selected,
              onDestinationSelected: choose,
              destinations: [
                for (final (:title, :icon) in tabs) NavigationDestination(icon: icon, label: title),
              ],
            ),
    );
  }
}
