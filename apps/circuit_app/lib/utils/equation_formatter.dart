import 'dart:math' as math;

import 'package:circuit_core/circuit_core.dart';

const List<(double, String)> _siPrefixes = [
  (1e9, 'G'),
  (1e6, 'M'),
  (1e3, 'k'),
  (1.0, ''),
  (1e-3, 'm'),
  (1e-6, 'µ'),
  (1e-9, 'n'),
  (1e-12, 'p'),
];

double cleanZero(double value, {double epsilon = 1e-15}) {
  if (!value.isFinite) return value;
  return value.abs() < epsilon ? 0.0 : value;
}

/// Formats a numeric value using SI engineering prefixes (`n`, `µ`, `m`, `k`, `M`).
String formatEngineering(
  double value,
  String unit, {
  int significantDigits = 4,
}) {
  final cleaned = cleanZero(value);
  if (!cleaned.isFinite) {
    return cleaned.isNaN ? 'NaN $unit' : '${cleaned.isNegative ? '-' : ''}∞ $unit';
  }
  if (cleaned == 0.0) {
    return unit.isEmpty ? '0' : '0 $unit';
  }

  final abs = cleaned.abs();
  double scale = 1.0;
  String prefix = '';

  if (abs >= 1e12 || abs < 1e-12) {
    return unit.isEmpty
        ? _formatSci(cleaned, significantDigits)
        : '${_formatSci(cleaned, significantDigits)} $unit';
  }

  for (final (factor, sym) in _siPrefixes) {
    if (abs >= factor * 0.999999) {
      scale = factor;
      prefix = sym;
      break;
    }
  }

  final scaled = cleaned / scale;
  final formatted = _formatCompactNumber(scaled, significantDigits: significantDigits);
  return unit.isEmpty ? '$formatted$prefix' : '$formatted $prefix$unit';
}

String formatVoltage(double volts) => formatEngineering(volts, 'V');
String formatCurrent(double amps) => formatEngineering(amps, 'A');
String formatResistance(double ohms) => formatEngineering(ohms, 'Ω');
String formatPower(double watts) => formatEngineering(watts, 'W');

/// Short Persian note shown alongside negative current values.
const String kNegativeCurrentNote = 'جهت واقعی خلاف پیکان مرجع';

/// Returns `true` when [amps] is strictly negative after cleaning tiny float
/// noise around zero.
bool isNegativeCurrent(double amps) {
  final cleaned = cleanZero(amps);
  return cleaned.isFinite && cleaned < 0.0;
}

String formatPartUnit(PartType type) {
  switch (type) {
    case PartType.r:
      return 'Ω';
    case PartType.c:
      return 'F';
    case PartType.l:
      return 'H';
    case PartType.v:
      return 'V';
    case PartType.i:
      return 'A';
    case PartType.vcvs:
      return 'V/V';
    case PartType.vccs:
      return 'S';
    case PartType.ccvs:
      return 'Ω';
    case PartType.cccs:
      return 'A/A';
    case PartType.gnd:
    case PartType.opamp:
      return '';
  }
}

String formatPartValue(PartType type, double? value) {
  if (!type.hasValue) return '';
  if (value == null) return '?';
  switch (type) {
    case PartType.r:
      return formatResistance(value);
    case PartType.c:
      return formatEngineering(value, 'F');
    case PartType.l:
      return formatEngineering(value, 'H');
    case PartType.v:
      return formatVoltage(value);
    case PartType.i:
      return formatCurrent(value);
    case PartType.vcvs:
    case PartType.cccs:
      return '${_formatCompactNumber(cleanZero(value))}×';
    case PartType.vccs:
      return formatEngineering(value, 'S');
    case PartType.ccvs:
      return formatResistance(value);
    case PartType.gnd:
    case PartType.opamp:
      return '';
  }
}

/// Formats a [SchematicPart]'s display value, rendering AC sources as concise
/// peak phasors (`10∠0° V`, `5∠−45° mA`) and delegating DC parts to
/// [formatPartValue].
String formatSchematicPartValue(SchematicPart part) {
  final ac = part.ac;
  if (ac != null) {
    final unit = part.type == PartType.v ? 'V' : 'A';
    final ampText = formatEngineering(ac.amplitude, '');
    final deg = cleanZero(ac.phaseDeg, epsilon: 1e-9);
    final degText = deg < 0
        ? '−${_formatCompactNumber(deg.abs())}°'
        : '${_formatCompactNumber(deg)}°';
    return '$ampText∠$degText $unit';
  }
  return formatPartValue(part.type, part.value);
}

/// Formats a circuit-level [AcFrequency] concisely (`f = 50 Hz` / `ω = 1000 rad/s`).
String formatAcFrequency(AcFrequency frequency) {
  if (frequency.unit == AcFrequencyUnit.hz) {
    return 'f = ${formatEngineering(frequency.value, 'Hz')}';
  }
  return 'ω = ${formatEngineering(frequency.value, 'rad/s')}';
}

String _formatSci(double value, int sigDigits) {
  final str = value.toStringAsExponential(math.max(0, sigDigits - 1));
  final parts = str.split('e');
  final mantissa = _trimTrailingZeros(parts[0]);
  final exp = int.parse(parts[1]);
  return '${mantissa}e$exp';
}

String _formatCompactNumber(double value, {int significantDigits = 4}) {
  final cleaned = cleanZero(value);
  if (cleaned == 0.0) return '0';
  final abs = cleaned.abs();
  if (abs >= 1e6 || abs < 1e-4) {
    return _formatSci(cleaned, significantDigits);
  }
  final int decimals;
  if (abs >= 100) {
    decimals = math.max(0, significantDigits - 3);
  } else if (abs >= 10) {
    decimals = math.max(0, significantDigits - 2);
  } else if (abs >= 1) {
    decimals = math.max(0, significantDigits - 1);
  } else {
    final lead = (-math.log(abs) / math.ln10).floor() + 1;
    decimals = math.min(6, lead + significantDigits - 1);
  }
  return _trimTrailingZeros(cleaned.toStringAsFixed(decimals));
}

String _trimTrailingZeros(String s) {
  if (!s.contains('.')) return s == '-0' ? '0' : s;
  var out = s.replaceFirst(RegExp(r'0+$'), '');
  if (out.endsWith('.')) out = out.substring(0, out.length - 1);
  return out == '-0' ? '0' : out;
}

String formatEquation(Equation equation) {
  final left = _formatTermList(equation.left);
  final right = _formatTermList(equation.right);
  return '$left = $right';
}

String _formatTermList(List<Term> terms) {
  if (terms.isEmpty) return '0';
  final buffer = StringBuffer();
  for (var i = 0; i < terms.length; i++) {
    final (isNeg, mag) = _formatTermParts(terms[i]);
    if (i == 0) {
      if (isNeg) buffer.write('−');
      buffer.write(mag);
    } else {
      buffer.write(isNeg ? ' − ' : ' + ');
      buffer.write(mag);
    }
  }
  return buffer.toString();
}

/// Formats a single [Term] into a readable mathematical string.
String formatTerm(Term term) {
  final (isNeg, mag) = _formatTermParts(term);
  return isNeg ? '−$mag' : mag;
}

(bool isNegative, String magnitude) _formatTermParts(Term term) {
  switch (term) {
    case Constant(:final value):
      final c = cleanZero(value);
      return (c < 0, _formatCompactNumber(c.abs()));
    case NodeVoltage(:final coef, :final node):
      return _withCoef(coef, 'V$node');
    case ResistorCurrent(:final coef, :final from, :final to, :final elementId):
      return _withCoef(coef, '(V$from − V$to)/$elementId');
    case UnknownCurrent(:final coef, :final elementId):
      return _withCoef(coef, 'I($elementId)');
    case ControlVariable(:final elementId):
      return (false, 'Ctrl($elementId)');
  }
}

(bool isNegative, String magnitude) _withCoef(double coef, String symbol) {
  final c = cleanZero(coef);
  if (c == 0.0) return (false, '0');
  final isNeg = c < 0;
  final abs = c.abs();
  if ((abs - 1.0).abs() < 1e-12) {
    return (isNeg, symbol);
  }
  return (isNeg, '${_formatCompactNumber(abs)}·$symbol');
}

String stepKindTitle(StepKind kind) {
  switch (kind) {
    case StepKind.reference:
      return 'انتخاب گره مرجع (زمین)';
    case StepKind.dcSteadyState:
      return 'حالت ماندگار DC خازن و سلف';
    case StepKind.knownVoltages:
      return 'ولتاژ گره‌های معلوم';
    case StepKind.controlVariables:
      return 'تعریف متغیرهای کنترلی';
    case StepKind.opampIdeal:
      return 'آپ‌امپ ایده‌آل';
    case StepKind.supernode:
      return 'شناسایی ابرگره';
    case StepKind.kcl:
      return 'قانون جریان کیرشهف (KCL)';
    case StepKind.constraint:
      return 'معادله قیدی منبع ولتاژ';
    case StepKind.solution:
      return 'دستگاه معادلات خطی (MNA)';
    case StepKind.opampOutput:
      return 'جریان و توان خروجی آپ‌امپ';
    case StepKind.results:
      return 'نتایج نهایی تحلیل';
  }
}

String stepKindDescription(StepKind kind) {
  switch (kind) {
    case StepKind.reference:
      return 'پتانسیل گره زمین برابر صفر ولت فرض می‌شود تا مرجع سنجش سایر گره‌ها باشد.';
    case StepKind.dcSteadyState:
      return 'در حالت ماندگار DC، خازن مدار باز (I = 0) و سلف اتصال کوتاه (ΔV = 0) است.';
    case StepKind.knownVoltages:
      return 'گره‌هایی که مستقیماً با منبع ولتاژ به زمین متصل‌اند مقدار ولتاژ مشخص دارند.';
    case StepKind.controlVariables:
      return 'متغیر کنترلی منابع وابسته بر حسب ولتاژ گره‌ها یا جریان شاخه‌ها بیان می‌شود.';
    case StepKind.opampIdeal:
      return 'جریان هر دو ورودی صفر است و به‌دلیل فیدبک منفی، ولتاژ دو ورودی برابر است. برای گره خروجی (و گره‌هایی که با منبع ولتاژ به آن وصل‌اند) KCL نمی‌نویسیم، چون جریان خروجی آپ‌امپ مجهول است.';
    case StepKind.supernode:
      return 'گره‌های متصل به یک منبع ولتاژ شناور در یک ابرگره ادغام می‌شوند تا KCL مشترک نوشته شود.';
    case StepKind.kcl:
      return 'مجموع جبری جریان‌های خروجی از گره (یا ابرگره) برابر صفر است.';
    case StepKind.constraint:
      return 'اختلاف پتانسیل دو سر منبع ولتاژ معادله قیدی اضافی را ایجاد می‌کند.';
    case StepKind.solution:
      return 'تمام معادلات KCL و قیدی در قالب یک دستگاه خطی هم‌زمان حل می‌شوند.';
    case StepKind.opampOutput:
      return 'پس از یافتن ولتاژ گره‌ها، I_out از KCL گره خروجی به دست می‌آید و توان جذب‌شده P = −V_out · I_out است؛ مقدار منفی یعنی آپ‌امپ از تغذیه‌ی خود توان تحویل می‌دهد.';
    case StepKind.results:
      return 'ولتاژ تمام گره‌ها و جریان و توان مصرفی/تولیدی تمام المان‌ها محاسبه شد.';
  }
}

String partTypeLabel(PartType type) {
  switch (type) {
    case PartType.r:
      return 'مقاومت (R)';
    case PartType.c:
      return 'خازن (C)';
    case PartType.l:
      return 'سلف (L)';
    case PartType.v:
      return 'منبع ولتاژ (V)';
    case PartType.i:
      return 'منبع جریان (I)';
    case PartType.vcvs:
      return 'منبع ولتاژ وابسته به ولتاژ (VCVS)';
    case PartType.vccs:
      return 'منبع جریان وابسته به ولتاژ (VCCS)';
    case PartType.ccvs:
      return 'منبع ولتاژ وابسته به جریان (CCVS)';
    case PartType.cccs:
      return 'منبع جریان وابسته به جریان (CCCS)';
    case PartType.opamp:
      return 'آپ‌امپ (OPAMP)';
    case PartType.gnd:
      return 'زمین (GND)';
  }
}

String partTypeShortLabel(PartType type) {
  switch (type) {
    case PartType.r:
      return 'مقاومت';
    case PartType.c:
      return 'خازن';
    case PartType.l:
      return 'سلف';
    case PartType.v:
      return 'منبع V';
    case PartType.i:
      return 'منبع I';
    case PartType.vcvs:
      return 'VCVS';
    case PartType.vccs:
      return 'VCCS';
    case PartType.ccvs:
      return 'CCVS';
    case PartType.cccs:
      return 'CCCS';
    case PartType.opamp:
      return 'آپ‌امپ';
    case PartType.gnd:
      return 'زمین';
  }
}

String formatPinRef(PinRef ref) => '${ref.part}.${ref.pin}';

/// Formats a [PinRef] for picker dropdowns, labelling op-amp pins explicitly
/// as `+ (inp)`, `− (inn)`, and `خروجی (out)`.
String formatPinPickerLabel(Schematic schematic, PinRef ref) {
  for (final part in schematic.parts) {
    if (part.id == ref.part) {
      if (part.type == PartType.opamp) {
        return switch (ref.pin) {
          'inp' => '${ref.part}.+ (inp)',
          'inn' => '${ref.part}.− (inn)',
          'out' => '${ref.part}.خروجی (out)',
          _ => formatPinRef(ref),
        };
      }
      break;
    }
  }
  return formatPinRef(ref);
}

String formatVoltageControlSummary(List<PinRef> refs) {
  if (refs.length == 2 && refs[0].part == refs[1].part) {
    return 'V(${refs[0].part}.${refs[0].pin}−${refs[1].pin})';
  }
  return 'V(${refs.map(formatPinRef).join('−')})';
}

String queryKindLabel(QueryKind kind) {
  switch (kind) {
    case QueryKind.voltage:
      return 'ولتاژ';
    case QueryKind.current:
      return 'جریان';
    case QueryKind.power:
      return 'توان';
    case QueryKind.thevenin:
      return 'معادل تونن';
    case QueryKind.norton:
      return 'معادل نورتون';
  }
}

/// Pure LTR engineering specification string for a [SchematicQuery].
String formatSchematicQuerySpec(SchematicQuery query) {
  switch (query) {
    case SchematicVoltageQuery(:final between):
      return 'V(${formatPinRef(between[0])}, ${formatPinRef(between[1])})';
    case SchematicCurrentQuery(:final element):
      return 'I($element)';
    case SchematicPowerQuery(:final element):
      return 'P($element)';
    case SchematicTheveninQuery(:final port):
    case SchematicNortonQuery(:final port):
      return 'port (${formatPinRef(port[0])}, ${formatPinRef(port[1])})';
  }
}

String formatSchematicQuery(SchematicQuery query) {
  switch (query) {
    case SchematicVoltageQuery(:final between):
      return 'ولتاژ V(${formatPinRef(between[0])}, ${formatPinRef(between[1])})';
    case SchematicCurrentQuery(:final element):
      return 'جریان I($element)';
    case SchematicPowerQuery(:final element):
      return 'توان P($element)';
    case SchematicTheveninQuery(:final port, :final exclude):
      final ex = exclude.isEmpty ? '' : ' [حذف: ${exclude.join(', ')}]';
      return 'تونن (${formatPinRef(port[0])}, ${formatPinRef(port[1])})$ex';
    case SchematicNortonQuery(:final port, :final exclude):
      final ex = exclude.isEmpty ? '' : ' [حذف: ${exclude.join(', ')}]';
      return 'نورتون (${formatPinRef(port[0])}, ${formatPinRef(port[1])})$ex';
  }
}

({String title, String message, List<String> involvedIds}) describeCircuitError(
  Object error,
) {
  if (error is MissingValue) {
    return (
      title: 'مقدار المان‌ها وارد نشده است',
      message:
          'برای تبدیل به نت‌لیست و حل مدار، مقدار عددی تمام المان‌های مشخص‌شده را وارد کنید.',
      involvedIds: error.involvedIds,
    );
  }
  if (error is MissingControl) {
    return (
      title: 'مرجع کنترل منبع وابسته وارد نشده است',
      message:
          'برای تبدیل به نت‌لیست و حل مدار، کنترل ولتاژ یا جریان منابع وابسته مشخص‌شده را انتخاب کنید.',
      involvedIds: error.involvedIds,
    );
  }
  if (error is NoEquivalent) {
    return (
      title: 'معادل تونن/نورتون وجود ندارد',
      message:
          'برای پورت انتخاب‌شده، نه معادل تونن (Vth) و نه معادل نورتون (Isc) تعریف‌پذیر نیست.',
      involvedIds: error.involvedIds,
    );
  }
  if (error is NoGround) {
    return (
      title: 'گره زمین یافت نشد',
      message:
          'حداقل یک المان باید به گره زمین (GND) متصل باشد تا مدار قابل تحلیل شود.',
      involvedIds: error.involvedIds,
    );
  }
  if (error is FloatingNode) {
    return (
      title: 'گره شناور (قطع شده)',
      message:
          'یک یا چند گره هیچ مسیر الکتریکی به زمین ندارند. اتصال سیم‌ها را بررسی کنید.',
      involvedIds: error.involvedIds,
    );
  }
  if (error is VoltageSourceLoop) {
    return (
      title: 'حلقه منابع ولتاژ',
      message:
          'حلقه‌ای تنها شامل منابع ولتاژ وجود دارد که می‌تواند باعث تناقض KVL یا جریان نامعین شود.',
      involvedIds: error.involvedIds,
    );
  }
  if (error is CurrentSourceCutset) {
    return (
      title: 'برش منابع جریان',
      message:
          'بخشی از مدار تنها از طریق منابع جریان به زمین متصل است که باعث نقض یا نامعینی KCL می‌شود.',
      involvedIds: error.involvedIds,
    );
  }
  if (error is SingularCircuit) {
    return (
      title: 'ماتریس مدار منفرد است',
      message:
          'دستگاه معادلات پاسخ یکتایی ندارد (مقادیر یا ضرایب منابع وابسته را بررسی کنید).',
      involvedIds: error.involvedIds,
    );
  }
  if (error is AcCircuit) {
    return (
      title: 'مدار متناوب (AC) است',
      message:
          'تحلیلگر DC نمی‌تواند مداری با منبع AC را حل کند.',
      involvedIds: error.involvedIds,
    );
  }
  if (error is CapacitorCutset) {
    return (
      title: 'برش خازنی در DC',
      message:
          'ولتاژ بخشی از مدار که در DC تنها با خازن به زمین وصل است بدون بار اولیه نامعین است.',
      involvedIds: error.involvedIds,
    );
  }
  if (error is NoAcSource) {
    return (
      title: 'منبع AC یافت نشد',
      message: 'تحلیل AC نیازمند حداقل یک منبع متناوب (AC) است.',
      involvedIds: error.involvedIds,
    );
  }
  if (error is MissingFrequency) {
    return (
      title: 'فرکانس مدار مشخص نشده است',
      message: 'برای تحلیل AC، مقدار و واحد فرکانس (Hz یا rad/s) باید مشخص شود.',
      involvedIds: error.involvedIds,
    );
  }
  if (error is MixedSources) {
    return (
      title: 'ترکیب منابع DC و AC',
      message:
          'منبع مستقل DC غیرصفر در کنار منبع AC در تحلیل تک‌فرکانسه مجاز نیست.',
      involvedIds: error.involvedIds,
    );
  }
  if (error is ExplainNotSupported) {
    return (
      title: 'توضیح گام‌به‌گام پشتیبانی نمی‌شود',
      message:
          'تولید توضیح گام‌به‌گام برای منبع وابسته به جریان خروجی آپ‌امپ هنوز پشتیبانی نمی‌شود، اما حل عددی مدار انجام می‌شود.',
      involvedIds: error.involvedIds,
    );
  }
  if (error is FormatException) {
    return (
      title: 'خطا در ساختار مدار',
      message: error.message,
      involvedIds: const [],
    );
  }
  return (
    title: 'خطای ناشناخته در تحلیل',
    message: error.toString(),
    involvedIds: const [],
  );
}

String acStepKindTitle(AcStepKind kind) {
  switch (kind) {
    case AcStepKind.phasorTransform:
      return 'تبدیل به حوزه فازور و امپدانس';
    case AcStepKind.reference:
      return 'انتخاب گره مرجع (زمین)';
    case AcStepKind.knownVoltages:
      return 'ولتاژ فازوری گره‌های معلوم';
    case AcStepKind.controlVariables:
      return 'تعریف متغیرهای کنترلی';
    case AcStepKind.opampIdeal:
      return 'آپ‌امپ ایده‌آل';
    case AcStepKind.supernode:
      return 'شناسایی ابرگره';
    case AcStepKind.kcl:
      return 'قانون جریان کیرشهف (KCL فازوری)';
    case AcStepKind.constraint:
      return 'معادله قیدی منبع ولتاژ';
    case AcStepKind.solution:
      return 'دستگاه معادلات مختلط (MNA)';
    case AcStepKind.opampOutput:
      return 'جریان و توان خروجی آپ‌امپ';
    case AcStepKind.results:
      return 'نتایج نهایی فازوری';
  }
}

String acStepKindDescription(AcStepKind kind) {
  switch (kind) {
    case AcStepKind.phasorTransform:
      return 'منابع سینوسی به فازور (مقدار پیک، مرجع کسینوس) و عناصر C و L به امپدانس در فرکانس ω تبدیل می‌شوند.';
    case AcStepKind.reference:
      return 'فازور گره زمین برابر صفر فرض می‌شود.';
    case AcStepKind.knownVoltages:
      return 'گره‌هایی که مستقیماً با منبع ولتاژ به زمین متصل‌اند فازور مشخص دارند.';
    case AcStepKind.controlVariables:
      return 'متغیرهای کنترلی منابع وابسته در حوزه فازور بیان می‌شوند.';
    case AcStepKind.opampIdeal:
      return 'جریان هر دو ورودی صفر است و به‌دلیل فیدبک منفی، ولتاژ دو ورودی برابر است.';
    case AcStepKind.supernode:
      return 'گره‌های متصل به منبع ولتاژ شناور در یک ابرگره ادغام می‌شوند.';
    case AcStepKind.kcl:
      return 'مجموع مختلط جریان‌های فازوری خروجی از گره (یا ابرگره) برابر صفر است.';
    case AcStepKind.constraint:
      return 'اختلاف فازور دو سر منبع ولتاژ معادله قیدی را تشکیل می‌دهد.';
    case AcStepKind.solution:
      return 'تمام معادلات KCL و قیدی به‌صورت هم‌زمان در دستگاه مختلط حل می‌شوند.';
    case AcStepKind.opampOutput:
      return 'پس از یافتن فازور گره‌ها، I_out از KCL گره خروجی محاسبه می‌شود و S = −½·V_out·I_out* است.';
    case AcStepKind.results:
      return 'فازور ولتاژ گره‌ها، جریان شاخه‌ها و توان مختلط تمام المان‌ها محاسبه شد.';
  }
}

String formatComplexRect(Complex z, {int significantDigits = 4}) {
  final r = cleanZero(z.re, epsilon: 1e-12);
  final i = cleanZero(z.im, epsilon: 1e-12);
  if (i == 0.0) return _formatCompactNumber(r, significantDigits: significantDigits);
  if (r == 0.0) {
    final absI = _formatCompactNumber(i.abs(), significantDigits: significantDigits);
    return i < 0 ? '−j$absI' : 'j$absI';
  }
  final rs = _formatCompactNumber(r, significantDigits: significantDigits);
  final ims = _formatCompactNumber(i.abs(), significantDigits: significantDigits);
  return i < 0 ? '$rs − j$ims' : '$rs + j$ims';
}

String formatComplexPolar(Complex z, {String unit = ''}) {
  final mag = cleanZero(z.abs, epsilon: 1e-12);
  final deg = mag == 0.0 ? 0.0 : cleanZero(z.arg * 180.0 / math.pi, epsilon: 1e-9);
  final magStr = _formatCompactNumber(mag);
  final degStr = deg < 0
      ? '−${_formatCompactNumber(deg.abs())}'
      : _formatCompactNumber(deg);
  return unit.isEmpty ? '$magStr∠$degStr°' : '$magStr∠$degStr° $unit';
}

/// Formats an AC peak phasor with SI engineering prefix on the magnitude
/// (e.g., `7.07∠−45° V`, `7.07∠45° mA`, `0 A` when `|z| <= 1e-12`).
String formatAcPhasorPolar(
  Complex z,
  String unit, {
  int significantDigits = 3,
}) {
  final mag = cleanZero(z.abs, epsilon: 1e-12);
  if (mag == 0.0) {
    return unit.isEmpty ? '0' : '0 $unit';
  }
  final abs = mag;
  double scale = 1.0;
  String prefix = '';
  String magStr;
  if (abs >= 1e12 || abs < 1e-12) {
    magStr = _formatSci(mag, significantDigits);
  } else {
    for (final (factor, sym) in _siPrefixes) {
      if (abs >= factor * 0.999999) {
        scale = factor;
        prefix = sym;
        break;
      }
    }
    magStr = _formatCompactNumber(
      mag / scale,
      significantDigits: significantDigits,
    );
  }
  final deg = cleanZero(z.arg * 180.0 / math.pi, epsilon: 1e-9);
  final degStr = deg < 0
      ? '−${_formatCompactNumber(deg.abs(), significantDigits: 3)}'
      : _formatCompactNumber(deg, significantDigits: 3);
  return unit.isEmpty ? '$magStr$prefix∠$degStr°' : '$magStr∠$degStr° $prefix$unit';
}

/// Formats RMS magnitude `|z| / √2` with SI engineering prefix.
String formatAcRms(Complex z, String unit) {
  final rms = z.abs / math.sqrt2;
  return formatEngineering(rms, unit, significantDigits: 3);
}

/// Formats complex impedance handling open-circuit (`null` -> `∞`) and
/// short-circuit (`|z| <= 1e-12` -> `0 Ω`).
String formatAcImpedance(Complex? z) {
  if (z == null) return '∞';
  if (z.abs <= 1e-12) return '0 Ω';
  return '${formatComplexRect(z)} Ω';
}

/// Classifies complex power `S = P + jQ` for load PF / source / reactive / neutral badges.
({
  String label,
  double? pf,
  String? pfTag,
  bool isSource,
  bool isNeutral,
}) classifyAcPower(Complex s) {
  final p = s.re;
  final q = s.im;
  final app = s.abs;
  if (app <= 1e-9) {
    return (
      label: 'خنثی',
      pf: null,
      pfTag: null,
      isSource: false,
      isNeutral: true,
    );
  }
  if (p < -1e-9) {
    return (
      label: 'تولیدکننده',
      pf: null,
      pfTag: null,
      isSource: true,
      isNeutral: false,
    );
  }
  if (p.abs() <= 1e-9 && q.abs() > 1e-9) {
    final tag = q > 0 ? 'پس‌فاز' : 'پیش‌فاز';
    return (
      label: 'PF = 0 $tag',
      pf: 0.0,
      pfTag: tag,
      isSource: false,
      isNeutral: false,
    );
  }
  final pf = (p / app).clamp(0.0, 1.0);
  final tag = q > 1e-9 ? 'پس‌فاز' : (q < -1e-9 ? 'پیش‌فاز' : 'واحد');
  final pfText = _formatCompactNumber(pf, significantDigits: 3);
  return (
    label: 'PF = $pfText $tag',
    pf: pf,
    pfTag: tag,
    isSource: false,
    isNeutral: false,
  );
}

String formatAcPowerBreakdown(Complex s) {
  final p = formatEngineering(s.re, 'W', significantDigits: 3);
  final qAbs = formatEngineering(s.im.abs(), 'var', significantDigits: 3);
  final qSign = s.im < -1e-12 ? '−' : '+';
  if (s.im.abs() <= 1e-12) return p;
  if (s.re.abs() <= 1e-12) {
    return s.im < 0 ? '−j$qAbs' : 'j$qAbs';
  }
  return '$p $qSign j$qAbs';
}

String formatComplexPower(Complex s) {
  final p = cleanZero(s.re, epsilon: 1e-12);
  final q = cleanZero(s.im, epsilon: 1e-12);
  final app = s.abs;
  final pf = app < 1e-15 ? 1.0 : (p.abs() / app).clamp(0.0, 1.0);
  final base = 'S = ${formatComplexRect(s)} VA';
  if (q == 0.0 || p < 0.0) {
    return '$base (PF = ${_formatCompactNumber(pf)})';
  }
  final lagLead = q > 0 ? 'پس‌فاز' : 'پیش‌فاز';
  return '$base (PF = ${_formatCompactNumber(pf)} $lagLead)';
}

String formatImpedanceEntry(ImpedanceEntry entry) =>
    'Z(${entry.elementId}) = ${formatComplexRect(entry.impedance)} Ω';

String formatPhasorSourceEntry(PhasorSourceEntry entry) {
  final unit = entry.type == ElementType.v ? 'V' : 'A';
  return '${entry.elementId} = ${formatComplexPolar(entry.phasor, unit: unit)}';
}

String formatAcEquation(AcEquation eq) =>
    '${_formatAcTermList(eq.left)} = ${_formatAcTermList(eq.right)}';

String _formatAcTermList(List<AcTerm> terms) {
  if (terms.isEmpty) return '0';
  final buffer = StringBuffer();
  for (var i = 0; i < terms.length; i++) {
    final raw = _formatAcTerm(terms[i]);
    if (i == 0) {
      buffer.write(raw);
    } else if (raw.startsWith('−')) {
      buffer.write(' − ${raw.substring(1)}');
    } else {
      buffer.write(' + $raw');
    }
  }
  return buffer.toString();
}

String _formatAcTerm(AcTerm term) {
  switch (term) {
    case AcConstantTerm(:final value):
      return formatComplexRect(value);
    case AcNodeVoltageTerm(:final coeff, :final node):
      return _withComplexCoeff(coeff, 'V$node');
    case AcUnknownCurrentTerm(:final coeff, :final elementId):
      return _withComplexCoeff(coeff, 'I($elementId)');
  }
}

String _withComplexCoeff(Complex coeff, String symbol) {
  final r = cleanZero(coeff.re, epsilon: 1e-12);
  final i = cleanZero(coeff.im, epsilon: 1e-12);
  if (i == 0.0) {
    if ((r - 1.0).abs() < 1e-12) return symbol;
    if ((r + 1.0).abs() < 1e-12) return '−$symbol';
    return '${_formatCompactNumber(r)}·$symbol';
  }
  return '(${formatComplexRect(coeff)})·$symbol';
}
