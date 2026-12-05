import 'package:flutter/widgets.dart';

/// For the home screen's tabs, which stay alive while another tab is shown
/// (the hidden ones get `TickerMode(enabled: false)`).
///
/// [isTabShown] says whether this tab is on screen, and [onTabShownAgain]
/// runs each time it comes back, to pick up changes made elsewhere.
mixin TabReactivation<T extends StatefulWidget> on State<T> {
  bool _tabShown = true;

  bool get isTabShown => _tabShown;

  void onTabShownAgain();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shown = TickerMode.valuesOf(context).enabled;
    final cameBack = shown && !_tabShown;
    _tabShown = shown;
    if (cameBack) onTabShownAgain();
  }
}
