import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

import 'screens/workspace_screen.dart';
import 'state/circuit_library_store.dart';
import 'utils/typography.dart';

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

class CircuitApp extends StatelessWidget {
  const CircuitApp({super.key, this.libraryStore});

  final CircuitLibraryStore? libraryStore;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF0F4C81),
      brightness: Brightness.light,
    );

    return MaterialApp(
      title: 'تحلیلگر آموزشی مدارهای الکتریکی',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        fontFamily: kPersianFontFamily,
        colorScheme: colorScheme,
        scaffoldBackgroundColor: const Color(0xFFF6F8FB),
        appBarTheme: AppBarTheme(
          backgroundColor: colorScheme.surface,
          foregroundColor: colorScheme.onSurface,
          elevation: 0,
          scrolledUnderElevation: 1,
          surfaceTintColor: Colors.transparent,
        ),
        cardTheme: CardThemeData(
          elevation: 0,
          color: colorScheme.surface,
        ),
      ),
      builder: (context, child) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: WorkspaceScreen(libraryStore: libraryStore),
    );
  }
}
