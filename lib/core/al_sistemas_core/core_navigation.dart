import 'package:flutter/material.dart';

/// Tracks actual top route (including dialogs), not just the router location.
class CoreNavigationObserver extends NavigatorObserver {
  static final instance = CoreNavigationObserver();
  Route<dynamic>? top;
  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    top = topRoute;
  }
  bool get isPage => top is PageRoute && top!.isCurrent;
}
