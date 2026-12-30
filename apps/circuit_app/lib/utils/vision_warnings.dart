import 'package:circuit_core/circuit_core.dart';
import 'package:circuit_vision/circuit_vision.dart';
import 'package:material_ui/material_ui.dart';

/// Metadata for a bundled sample `VisionInput` JSON fixture.
class VisionFixture {
  const VisionFixture({
    required this.id,
    required this.title,
    required this.description,
    required this.assetPath,
  });

  final String id;
  final String title;
  final String description;
  final String assetPath;
}

/// Bundled sample `VisionInput` JSON fixtures under `assets/vision/`.
const List<VisionFixture> kVisionFixtures = [
  VisionFixture(
    id: 'clean',
    title: 'تمیز',
    description: 'تقسیم‌کننده ولتاژ بدون هشدار تشخیص',
    assetPath: 'assets/vision/clean.json',
  ),
  VisionFixture(
    id: 'polarity_unknown',
    title: 'قطبیت نامشخص',
    description: 'منبع ولتاژ با قطبیت نامشخص برای بررسی و تایید',
    assetPath: 'assets/vision/polarity_unknown.json',
  ),
  VisionFixture(
    id: 'dependent_source',
    title: 'منبع وابسته',
    description: 'دارای منبع وابسته نیازمند انتخاب نوع و مرجع کنترل',
    assetPath: 'assets/vision/dependent_source.json',
  ),
  VisionFixture(
    id: 'no_ground',
    title: 'بدون زمین',
    description: 'مدار بسته بدون گره زمین (GND)',
    assetPath: 'assets/vision/no_ground.json',
  ),
  VisionFixture(
    id: 'dangling_pin',
    title: 'پین آزاد',
    description: 'یک پین مقاومت به هیچ سیم یا المانی متصل نیست',
    assetPath: 'assets/vision/dangling_pin.json',
  ),
];

/// Persian presentation metadata for a [VisionWarning].
class VisionWarningDescription {
  const VisionWarningDescription({
    required this.title,
    required this.message,
    required this.icon,
    required this.severityColor,
  });

  final String title;
  final String message;
  final IconData icon;
  final Color severityColor;
}

/// Returns the short Persian title for a [VisionWarningCode].
String visionWarningTitle(VisionWarningCode code) {
  return switch (code) {
    VisionWarningCode.noComponents => 'المان قابل قبولی تشخیص داده نشد',
    VisionWarningCode.lowScoreDropped => 'تشخیص با اطمینان پایین حذف شد',
    VisionWarningCode.unsupported => 'المان پشتیبانی‌نشده',
    VisionWarningCode.diagonalSegment => 'سیم مورب نادیده گرفته شد',
    VisionWarningCode.degenerateComponent => 'المان فشرده (پین‌های منطبق) حذف شد',
    VisionWarningCode.unconnectedCrossing => 'تقاطع سیم بدون نقطه اتصال',
    VisionWarningCode.unusedJunction => 'نقطه اتصال بلااستفاده',
    VisionWarningCode.danglingPin => 'پین آزاد (متصل‌نشده)',
    VisionWarningCode.noGround => 'گره زمین (GND) تشخیص داده نشد',
    VisionWarningCode.polarityUnknown => 'قطبیت منبع نامشخص است',
    VisionWarningCode.controlKindUnknown => 'نوع کنترل منبع وابسته نامشخص است',
  };
}

/// Returns Persian title, explanatory message, icon, and accent color for a
/// [VisionWarning].
VisionWarningDescription describeVisionWarning(VisionWarning warning) {
  final ids = warning.partIds;
  final idsSuffix = ids.isNotEmpty ? ' (${ids.join(', ')})' : '';
  return switch (warning.code) {
    VisionWarningCode.noComponents => const VisionWarningDescription(
        title: 'المان قابل قبولی تشخیص داده نشد',
        message: 'هیچ المان دوتایی معتبری از تصویر استخراج نشد. ورودی را بررسی کنید یا دوباره اسکن نمایید.',
        icon: Icons.error_outline_rounded,
        severityColor: Color(0xFFB91C1C),
      ),
    VisionWarningCode.lowScoreDropped => const VisionWarningDescription(
        title: 'تشخیص با اطمینان پایین حذف شد',
        message: 'یک المان، سیم یا نقطه اتصال به‌دلیل امتیاز اطمینان کمتر از آستانه کنار گذاشته شد.',
        icon: Icons.low_priority_rounded,
        severityColor: Color(0xFF64748B),
      ),
    VisionWarningCode.unsupported => const VisionWarningDescription(
        title: 'المان پشتیبانی‌نشده',
        message: 'المانی خارج از مجموعه مجاز (مقاومت، منابع مستقل/وابسته، زمین) در این ناحیه شناسایی شد و ساخته نشد.',
        icon: Icons.block_rounded,
        severityColor: Color(0xFFB45309),
      ),
    VisionWarningCode.diagonalSegment => const VisionWarningDescription(
        title: 'سیم مورب نادیده گرفته شد',
        message: 'یک قطعه سیم زاویه‌دار (غیر افقی/عمودی) شناسایی و برای حفظ شبکه عمودبرهم حذف شد.',
        icon: Icons.show_chart_rounded,
        severityColor: Color(0xFF475569),
      ),
    VisionWarningCode.degenerateComponent => const VisionWarningDescription(
        title: 'المان فشرده (پین‌های منطبق) حذف شد',
        message: 'دو پین یک المان روی یک نقطه شبکه افتادند و برای جلوگیری از اتصال کوتاه داخلی حذف شد.',
        icon: Icons.compress_rounded,
        severityColor: Color(0xFFB45309),
      ),
    VisionWarningCode.unconnectedCrossing => const VisionWarningDescription(
        title: 'تقاطع سیم بدون نقطه اتصال',
        message: 'دو سیم از روی هم عبور کرده‌اند ولی نقطه اتصال (گره) در محل تقاطع دیده نشد؛ این دو سیم متصل فرض نشدند.',
        icon: Icons.close_rounded,
        severityColor: Color(0xFF4338CA),
      ),
    VisionWarningCode.unusedJunction => const VisionWarningDescription(
        title: 'نقطه اتصال بلااستفاده',
        message: 'یک نقطه اتصال شناسایی شد ولی به تقاطع یا انشعاب سه‌راهی معتبری مرتبط نبود.',
        icon: Icons.radio_button_unchecked_rounded,
        severityColor: Color(0xFF64748B),
      ),
    VisionWarningCode.danglingPin => VisionWarningDescription(
        title: 'پین آزاد (متصل‌نشده)',
        message: 'حداقل یکی از پین‌های المان$idsSuffix به هیچ سیم یا پین دیگری متصل نیست. مدار را پیش از حل بررسی کنید.',
        icon: Icons.link_off_rounded,
        severityColor: const Color(0xFFC2410C),
      ),
    VisionWarningCode.noGround => const VisionWarningDescription(
        title: 'گره زمین (GND) تشخیص داده نشد',
        message: 'هیچ نماد زمینی در تصویر پیدا نشد و به‌صورت خودکار زمین اضافه نمی‌شود. در صورت نیاز زمین را اضافه کنید.',
        icon: Icons.power_input_rounded,
        severityColor: Color(0xFFB91C1C),
      ),
    VisionWarningCode.polarityUnknown => VisionWarningDescription(
        title: 'قطبیت منبع نامشخص است',
        message: 'جهت یا قطبیت منبع$idsSuffix با اطمینان تشخیص داده نشد. پین‌ها را بررسی کنید و در صورت لزوم وارونه یا تایید نمایید.',
        icon: Icons.swap_horiz_rounded,
        severityColor: const Color(0xFFD97706),
      ),
    VisionWarningCode.controlKindUnknown => VisionWarningDescription(
        title: 'نوع کنترل منبع وابسته نامشخص است',
        message: 'برای منبع وابسته$idsSuffix باید نوع کنترل (ولتاژ یا جریان)، مرجع کنترل و مقدار بهره را مشخص کنید.',
        icon: Icons.tune_rounded,
        severityColor: const Color(0xFF7C3AED),
      ),
  };
}

/// Live checks recomputed directly from the editable draft [Schematic].
///
/// Kept intentionally separate from immutable [VisionResult.warnings] so the
/// user can distinguish original detection warnings from current draft status.
class VisionDraftChecks {
  const VisionDraftChecks({
    required this.missingValueIds,
    required this.missingControlIds,
    required this.hasGround,
    required this.unresolvedPolarityIds,
  });

  factory VisionDraftChecks.fromDraft({
    required Schematic draft,
    required Set<String> unresolvedPolarityIds,
  }) {
    final existingIds = {for (final p in draft.parts) p.id};
    final activePolarity = unresolvedPolarityIds
        .where(existingIds.contains)
        .toList()
      ..sort();
    return VisionDraftChecks(
      missingValueIds: draft.missingValueIds,
      missingControlIds: draft.missingControlIds,
      hasGround: draft.parts.any((p) => p.type == PartType.gnd),
      unresolvedPolarityIds: List<String>.unmodifiable(activePolarity),
    );
  }

  final List<String> missingValueIds;
  final List<String> missingControlIds;
  final bool hasGround;
  final List<String> unresolvedPolarityIds;

  bool get hasUnresolvedItems =>
      missingValueIds.isNotEmpty ||
      missingControlIds.isNotEmpty ||
      !hasGround ||
      unresolvedPolarityIds.isNotEmpty;

  int get unresolvedCount =>
      missingValueIds.length +
      missingControlIds.length +
      (hasGround ? 0 : 1) +
      unresolvedPolarityIds.length;
}
