import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

import 'screens/workspace_screen.dart';
import 'state/circuit_library_store.dart';
import 'theme/app_theme.dart';

/// Registers Vazirmatn's bundled SIL OFL 1.1 license with Flutter's
/// [LicenseRegistry]. Safe to call once at startup.
void registerVazirmatnLicense() {
  LicenseRegistry.addLicense(() async* {
    final license = await rootBundle.loadString('assets/fonts/OFL.txt');
    yield LicenseEntryWithLineBreaks(const ['vazirmatn'], license);
  });
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  registerVazirmatnLicense();
  runApp(const CircuitApp());
}

class CircuitApp extends StatefulWidget {
  const CircuitApp({super.key, this.libraryStore});

  final CircuitLibraryStore? libraryStore;

  @override
  State<CircuitApp> createState() => _CircuitAppState();
}

class _CircuitAppState extends State<CircuitApp> {
  ThemeMode _themeMode = ThemeMode.system;

  void _setThemeMode(ThemeMode mode) {
    if (_themeMode == mode) return;
    setState(() => _themeMode = mode);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'تحلیلگر آموزشی مدارهای الکتریکی',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(Brightness.light),
      darkTheme: buildAppTheme(Brightness.dark),
      themeMode: _themeMode,
      builder: (context, child) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: WorkspaceScreen(
        libraryStore: widget.libraryStore,
        themeMode: _themeMode,
        onThemeModeChanged: _setThemeMode,
      ),
    );
  }
}
