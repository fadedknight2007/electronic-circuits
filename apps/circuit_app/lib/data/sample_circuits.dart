import 'package:circuit_core/circuit_core.dart';

class CircuitPreset {
  const CircuitPreset({
    required this.id,
    required this.title,
    required this.description,
    required this.category,
    required this.schematic,
  });

  final String id;
  final String title;
  final String description;
  final String category;
  final Schematic schematic;
}

final List<CircuitPreset> sampleCircuits = List.unmodifiable([
  CircuitPreset(
    id: 'voltage_divider',
    title: 'تقسیم‌کننده ولتاژ ساده',
    description:
        'یک منبع ولتاژ ۱۲ ولتی متصل به دو مقاومت سری ۲ و ۴ کیلواهم؛ ولتاژ خروجی گره میانی برابر ۸ ولت است.',
    category: 'پایه',
    schematic: Schematic(
      version: 2,
      parts: [
        SchematicPart(
          id: 'V1',
          type: PartType.v,
          pins: const [GridPoint(1, 2), GridPoint(1, 4)],
          value: 12,
        ),
        SchematicPart(
          id: 'R1',
          type: PartType.r,
          pins: const [GridPoint(3, 1), GridPoint(5, 1)],
          value: 2000,
        ),
        SchematicPart(
          id: 'R2',
          type: PartType.r,
          pins: const [GridPoint(7, 2), GridPoint(7, 4)],
          value: 4000,
        ),
        SchematicPart(
          id: 'G1',
          type: PartType.gnd,
          pins: const [GridPoint(4, 5)],
        ),
      ],
      wires: const [
        [GridPoint(1, 2), GridPoint(1, 1), GridPoint(3, 1)],
        [GridPoint(5, 1), GridPoint(7, 1), GridPoint(7, 2)],
        [GridPoint(7, 4), GridPoint(7, 5), GridPoint(1, 5), GridPoint(1, 4)],
      ],
    ),
  ),
  CircuitPreset(
    id: 'thevenin_divider',
    title: 'معادل تونن و نورتون (با بار RL)',
    description:
        'مقاومت بار RL برای محاسبه معادل تونن و نورتون حذف می‌شود (Vth = 6 V, Isc = 5 mA, Rth = 1.2 kΩ).',
    category: 'تونن/نورتون',
    schematic: Schematic(
      version: 2,
      parts: [
        SchematicPart(
          id: 'V1',
          type: PartType.v,
          pins: const [GridPoint(1, 2), GridPoint(1, 4)],
          value: 10,
        ),
        SchematicPart(
          id: 'R1',
          type: PartType.r,
          pins: const [GridPoint(2, 1), GridPoint(4, 1)],
          value: 2000,
        ),
        SchematicPart(
          id: 'R2',
          type: PartType.r,
          pins: const [GridPoint(6, 2), GridPoint(6, 4)],
          value: 3000,
        ),
        SchematicPart(
          id: 'RL',
          type: PartType.r,
          pins: const [GridPoint(9, 2), GridPoint(9, 4)],
          value: 1000,
        ),
        SchematicPart(
          id: 'G1',
          type: PartType.gnd,
          pins: const [GridPoint(6, 5)],
        ),
      ],
      wires: const [
        [GridPoint(1, 2), GridPoint(1, 1), GridPoint(2, 1)],
        [GridPoint(4, 1), GridPoint(9, 1), GridPoint(9, 2)],
        [GridPoint(6, 1), GridPoint(6, 2)],
        [GridPoint(1, 4), GridPoint(1, 5), GridPoint(9, 5), GridPoint(9, 4)],
        [GridPoint(6, 4), GridPoint(6, 5)],
      ],
      queries: [
        SchematicVoltageQuery([
          PinRef(part: 'RL', pin: 'a'),
          PinRef(part: 'G1', pin: 'g'),
        ]),
        SchematicTheveninQuery(
          [
            PinRef(part: 'RL', pin: 'a'),
            PinRef(part: 'G1', pin: 'g'),
          ],
          exclude: const ['RL'],
        ),
        SchematicNortonQuery(
          [
            PinRef(part: 'RL', pin: 'a'),
            PinRef(part: 'G1', pin: 'g'),
          ],
          exclude: const ['RL'],
        ),
      ],
    ),
  ),
  CircuitPreset(
    id: 'multi_node_mixed',
    title: 'مدار چندگره‌ای (منابع ولتاژ و جریان)',
    description:
        'تحلیل هم‌زمان سه گره غیرمرجع با حضور منبع ولتاژ مستقل و منبع جریان مستقل.',
    category: 'چندگره‌ای',
    schematic: Schematic(
      version: 2,
      parts: [
        SchematicPart(
          id: 'V1',
          type: PartType.v,
          pins: const [GridPoint(1, 2), GridPoint(1, 4)],
          value: 10,
        ),
        SchematicPart(
          id: 'R1',
          type: PartType.r,
          pins: const [GridPoint(2, 1), GridPoint(4, 1)],
          value: 1000,
        ),
        SchematicPart(
          id: 'R2',
          type: PartType.r,
          pins: const [GridPoint(5, 2), GridPoint(5, 4)],
          value: 2000,
        ),
        SchematicPart(
          id: 'R3',
          type: PartType.r,
          pins: const [GridPoint(6, 1), GridPoint(8, 1)],
          value: 4000,
        ),
        SchematicPart(
          id: 'I1',
          type: PartType.i,
          pins: const [GridPoint(9, 4), GridPoint(9, 2)],
          value: 0.005,
        ),
        SchematicPart(
          id: 'R4',
          type: PartType.r,
          pins: const [GridPoint(11, 2), GridPoint(11, 4)],
          value: 4000,
        ),
        SchematicPart(
          id: 'G1',
          type: PartType.gnd,
          pins: const [GridPoint(5, 5)],
        ),
      ],
      wires: const [
        [GridPoint(1, 2), GridPoint(1, 1), GridPoint(2, 1)],
        [GridPoint(4, 1), GridPoint(6, 1)],
        [GridPoint(5, 1), GridPoint(5, 2)],
        [GridPoint(8, 1), GridPoint(11, 1), GridPoint(11, 2)],
        [GridPoint(9, 1), GridPoint(9, 2)],
        [GridPoint(1, 4), GridPoint(1, 5), GridPoint(11, 5), GridPoint(11, 4)],
        [GridPoint(5, 4), GridPoint(5, 5)],
        [GridPoint(9, 4), GridPoint(9, 5)],
      ],
    ),
  ),
  CircuitPreset(
    id: 'supernode_floating_v',
    title: 'مدار با ابرگره (منبع ولتاژ شناور)',
    description:
        'منبع ولتاژ ۶ ولتی بین دو گره غیرمرجع یک ابرگره تشکیل می‌دهد که با KCL مشترک و معادله قیدی حل می‌شود.',
    category: 'ابرگره',
    schematic: Schematic(
      version: 2,
      parts: [
        SchematicPart(
          id: 'I1',
          type: PartType.i,
          pins: const [GridPoint(1, 4), GridPoint(1, 2)],
          value: 0.007,
        ),
        SchematicPart(
          id: 'R1',
          type: PartType.r,
          pins: const [GridPoint(3, 2), GridPoint(3, 4)],
          value: 2000,
        ),
        SchematicPart(
          id: 'V1',
          type: PartType.v,
          pins: const [GridPoint(4, 1), GridPoint(6, 1)],
          value: 6,
        ),
        SchematicPart(
          id: 'R2',
          type: PartType.r,
          pins: const [GridPoint(7, 2), GridPoint(7, 4)],
          value: 4000,
        ),
        SchematicPart(
          id: 'I2',
          type: PartType.i,
          pins: const [GridPoint(9, 2), GridPoint(9, 4)],
          value: 0.001,
        ),
        SchematicPart(
          id: 'G1',
          type: PartType.gnd,
          pins: const [GridPoint(5, 5)],
        ),
      ],
      wires: const [
        [GridPoint(1, 2), GridPoint(1, 1), GridPoint(4, 1)],
        [GridPoint(3, 1), GridPoint(3, 2)],
        [GridPoint(6, 1), GridPoint(9, 1), GridPoint(9, 2)],
        [GridPoint(7, 1), GridPoint(7, 2)],
        [GridPoint(1, 4), GridPoint(1, 5), GridPoint(9, 5), GridPoint(9, 4)],
        [GridPoint(3, 4), GridPoint(3, 5)],
        [GridPoint(7, 4), GridPoint(7, 5)],
      ],
    ),
  ),
  CircuitPreset(
    id: 'dependent_vcvs',
    title: 'منبع وابسته ولتاژ به ولتاژ (VCVS)',
    description:
        'مدار شامل منبع ولتاژ وابسته به ولتاژ با بهره ۳ برابر ولتاژ دو سر مقاومت R2.',
    category: 'منبع وابسته',
    schematic: Schematic(
      version: 2,
      parts: [
        SchematicPart(
          id: 'V1',
          type: PartType.v,
          pins: const [GridPoint(1, 2), GridPoint(1, 4)],
          value: 6,
        ),
        SchematicPart(
          id: 'R1',
          type: PartType.r,
          pins: const [GridPoint(2, 1), GridPoint(4, 1)],
          value: 1000,
        ),
        SchematicPart(
          id: 'R2',
          type: PartType.r,
          pins: const [GridPoint(5, 2), GridPoint(5, 4)],
          value: 2000,
        ),
        SchematicPart(
          id: 'E1',
          type: PartType.vcvs,
          pins: const [GridPoint(8, 2), GridPoint(8, 4)],
          value: 3,
          control: SchematicControl.voltage([
            PinRef(part: 'R2', pin: 'a'),
            PinRef(part: 'R2', pin: 'b'),
          ]),
        ),
        SchematicPart(
          id: 'R3',
          type: PartType.r,
          pins: const [GridPoint(11, 2), GridPoint(11, 4)],
          value: 1000,
        ),
        SchematicPart(
          id: 'G1',
          type: PartType.gnd,
          pins: const [GridPoint(5, 5)],
        ),
      ],
      wires: const [
        [GridPoint(1, 2), GridPoint(1, 1), GridPoint(2, 1)],
        [GridPoint(4, 1), GridPoint(5, 1), GridPoint(5, 2)],
        [GridPoint(1, 4), GridPoint(1, 5), GridPoint(5, 5), GridPoint(5, 4)],
        [GridPoint(8, 2), GridPoint(8, 1), GridPoint(11, 1), GridPoint(11, 2)],
        [GridPoint(8, 4), GridPoint(8, 5), GridPoint(11, 5), GridPoint(11, 4)],
        [GridPoint(5, 5), GridPoint(8, 5)],
      ],
    ),
  ),
  CircuitPreset(
    id: 'dependent_cccs',
    title: 'منبع وابسته جریان به جریان (CCCS)',
    description:
        'منبع جریان وابسته که ۲ برابر جریان عبوری از مقاومت R1 را به مقاومت بار R3 تزریق می‌کند.',
    category: 'منبع وابسته',
    schematic: Schematic(
      version: 2,
      parts: [
        SchematicPart(
          id: 'V1',
          type: PartType.v,
          pins: const [GridPoint(1, 2), GridPoint(1, 4)],
          value: 10,
        ),
        SchematicPart(
          id: 'R1',
          type: PartType.r,
          pins: const [GridPoint(2, 1), GridPoint(4, 1)],
          value: 1000,
        ),
        SchematicPart(
          id: 'R2',
          type: PartType.r,
          pins: const [GridPoint(5, 2), GridPoint(5, 4)],
          value: 1000,
        ),
        SchematicPart(
          id: 'F1',
          type: PartType.cccs,
          pins: const [GridPoint(8, 4), GridPoint(8, 2)],
          value: 2,
          control: SchematicControl.current('R1'),
        ),
        SchematicPart(
          id: 'R3',
          type: PartType.r,
          pins: const [GridPoint(11, 2), GridPoint(11, 4)],
          value: 500,
        ),
        SchematicPart(
          id: 'G1',
          type: PartType.gnd,
          pins: const [GridPoint(5, 5)],
        ),
      ],
      wires: const [
        [GridPoint(1, 2), GridPoint(1, 1), GridPoint(2, 1)],
        [GridPoint(4, 1), GridPoint(5, 1), GridPoint(5, 2)],
        [GridPoint(1, 4), GridPoint(1, 5), GridPoint(11, 5), GridPoint(11, 4)],
        [GridPoint(5, 4), GridPoint(5, 5)],
        [GridPoint(8, 4), GridPoint(8, 5)],
        [GridPoint(8, 2), GridPoint(8, 1), GridPoint(11, 1), GridPoint(11, 2)],
      ],
    ),
  ),
  CircuitPreset(
    id: 'opamp_inverting',
    title: 'تقویت‌کننده معکوس‌کننده (آپ‌امپ)',
    description:
        'تقویت‌کننده معکوس‌کننده ایده‌آل با بهره −۱۰ (V_out = −10 V, I_out = −6 mA).',
    category: 'آپ‌امپ',
    schematic: Schematic(
      version: 2,
      parts: [
        SchematicPart(
          id: 'U1',
          type: PartType.opamp,
          pins: const [GridPoint(6, 5), GridPoint(6, 3), GridPoint(8, 4)],
        ),
        SchematicPart(
          id: 'V1',
          type: PartType.v,
          pins: const [GridPoint(1, 4), GridPoint(1, 6)],
          value: 1,
        ),
        SchematicPart(
          id: 'R1',
          type: PartType.r,
          pins: const [GridPoint(2, 3), GridPoint(4, 3)],
          value: 1000,
        ),
        SchematicPart(
          id: 'RF',
          type: PartType.r,
          pins: const [GridPoint(6, 1), GridPoint(8, 1)],
          value: 10000,
        ),
        SchematicPart(
          id: 'RL',
          type: PartType.r,
          pins: const [GridPoint(10, 5), GridPoint(10, 7)],
          value: 2000,
        ),
        SchematicPart(
          id: 'GND',
          type: PartType.gnd,
          pins: const [GridPoint(4, 7)],
        ),
      ],
      wires: const [
        [GridPoint(1, 4), GridPoint(1, 3), GridPoint(2, 3)],
        [GridPoint(4, 3), GridPoint(5, 3), GridPoint(6, 3)],
        [GridPoint(5, 3), GridPoint(5, 1), GridPoint(6, 1)],
        [GridPoint(8, 1), GridPoint(9, 1), GridPoint(9, 4), GridPoint(8, 4)],
        [GridPoint(9, 4), GridPoint(10, 4), GridPoint(10, 5)],
        [GridPoint(6, 5), GridPoint(6, 7)],
        [GridPoint(1, 6), GridPoint(1, 7)],
        [GridPoint(1, 7), GridPoint(10, 7)],
      ],
    ),
  ),
  CircuitPreset(
    id: 'opamp_noninverting',
    title: 'تقویت‌کننده غیرمعکوس‌کننده (آپ‌امپ)',
    description:
        'تقویت‌کننده غیرمعکوس‌کننده ایده‌آل با بهره +۴ (V_out = 8 V, I_out = 6 mA).',
    category: 'آپ‌امپ',
    schematic: Schematic(
      version: 2,
      parts: [
        SchematicPart(
          id: 'U1',
          type: PartType.opamp,
          pins: const [GridPoint(6, 3), GridPoint(6, 5), GridPoint(8, 4)],
        ),
        SchematicPart(
          id: 'V1',
          type: PartType.v,
          pins: const [GridPoint(1, 4), GridPoint(1, 6)],
          value: 2,
        ),
        SchematicPart(
          id: 'R1',
          type: PartType.r,
          pins: const [GridPoint(6, 6), GridPoint(6, 8)],
          value: 1000,
        ),
        SchematicPart(
          id: 'RF',
          type: PartType.r,
          pins: const [GridPoint(6, 6), GridPoint(8, 6)],
          value: 3000,
        ),
        SchematicPart(
          id: 'RL',
          type: PartType.r,
          pins: const [GridPoint(10, 5), GridPoint(10, 7)],
          value: 2000,
        ),
        SchematicPart(
          id: 'GND',
          type: PartType.gnd,
          pins: const [GridPoint(4, 8)],
        ),
      ],
      wires: const [
        [GridPoint(1, 4), GridPoint(1, 3), GridPoint(6, 3)],
        [GridPoint(6, 5), GridPoint(6, 6)],
        [GridPoint(8, 6), GridPoint(9, 6), GridPoint(9, 4), GridPoint(8, 4)],
        [GridPoint(9, 4), GridPoint(10, 4), GridPoint(10, 5)],
        [GridPoint(10, 7), GridPoint(10, 8)],
        [GridPoint(1, 6), GridPoint(1, 8)],
        [GridPoint(1, 8), GridPoint(10, 8)],
      ],
    ),
  ),
  CircuitPreset(
    id: 'ac_rc_divider',
    title: 'مدار RC متناوب (فازور و تونن)',
    description:
        'تقسیم‌کننده RC در ω = 1000 rad/s؛ ولتاژ خروجی 5 − 5j V و جریان 5 + 5j mA است.',
    category: 'متناوب (AC)',
    schematic: Schematic(
      version: 3,
      acFrequency: AcFrequency(
        value: 1000,
        unit: AcFrequencyUnit.radPerSec,
      ),
      parts: [
        SchematicPart(
          id: 'V1',
          type: PartType.v,
          pins: const [GridPoint(1, 3), GridPoint(1, 5)],
          ac: AcSource(amplitude: 10, phaseDeg: 0),
        ),
        SchematicPart(
          id: 'R1',
          type: PartType.r,
          pins: const [GridPoint(3, 2), GridPoint(5, 2)],
          value: 1000,
        ),
        SchematicPart(
          id: 'C1',
          type: PartType.c,
          pins: const [GridPoint(7, 3), GridPoint(7, 5)],
          value: 1e-6,
        ),
        SchematicPart(
          id: 'GND',
          type: PartType.gnd,
          pins: const [GridPoint(4, 6)],
        ),
      ],
      wires: const [
        [GridPoint(1, 3), GridPoint(1, 2), GridPoint(3, 2)],
        [GridPoint(5, 2), GridPoint(7, 2), GridPoint(7, 3)],
        [
          GridPoint(1, 5),
          GridPoint(1, 6),
          GridPoint(4, 6),
          GridPoint(7, 6),
          GridPoint(7, 5),
        ],
      ],
    ),
  ),
  CircuitPreset(
    id: 'ac_rlc_series',
    title: 'تشدید RLC سری (AC)',
    description:
        'در ω = 2 rad/s، امپدانس سلف و خازن یکدیگر را خنثی می‌کنند (I = 1∠0° A، PF = 1).',
    category: 'متناوب (AC)',
    schematic: Schematic(
      version: 3,
      acFrequency: AcFrequency(
        value: 2,
        unit: AcFrequencyUnit.radPerSec,
      ),
      parts: [
        SchematicPart(
          id: 'V1',
          type: PartType.v,
          pins: const [GridPoint(1, 3), GridPoint(1, 5)],
          ac: AcSource(amplitude: 10, phaseDeg: 0),
        ),
        SchematicPart(
          id: 'R1',
          type: PartType.r,
          pins: const [GridPoint(2, 2), GridPoint(4, 2)],
          value: 10,
        ),
        SchematicPart(
          id: 'L1',
          type: PartType.l,
          pins: const [GridPoint(5, 2), GridPoint(7, 2)],
          value: 1,
        ),
        SchematicPart(
          id: 'C1',
          type: PartType.c,
          pins: const [GridPoint(8, 3), GridPoint(8, 5)],
          value: 0.25,
        ),
        SchematicPart(
          id: 'GND',
          type: PartType.gnd,
          pins: const [GridPoint(4, 6)],
        ),
      ],
      wires: const [
        [GridPoint(1, 3), GridPoint(1, 2), GridPoint(2, 2)],
        [GridPoint(4, 2), GridPoint(5, 2)],
        [GridPoint(7, 2), GridPoint(8, 2), GridPoint(8, 3)],
        [
          GridPoint(1, 5),
          GridPoint(1, 6),
          GridPoint(4, 6),
          GridPoint(8, 6),
          GridPoint(8, 5),
        ],
      ],
    ),
  ),
  CircuitPreset(
    id: 'ac_active_filter',
    title: 'فیلتر فعال RC با آپ‌امپ (AC)',
    description:
        'فیلتر پایین‌گذر فعال معکوس‌کننده در ω = 1000 rad/s (V_out = −5 + 5j V، I_out = −1 mA).',
    category: 'متناوب (AC)',
    schematic: Schematic(
      version: 3,
      acFrequency: AcFrequency(
        value: 1000,
        unit: AcFrequencyUnit.radPerSec,
      ),
      parts: [
        SchematicPart(
          id: 'U1',
          type: PartType.opamp,
          pins: const [GridPoint(6, 6), GridPoint(6, 4), GridPoint(8, 5)],
        ),
        SchematicPart(
          id: 'V1',
          type: PartType.v,
          pins: const [GridPoint(1, 5), GridPoint(1, 7)],
          ac: AcSource(amplitude: 1, phaseDeg: 0),
        ),
        SchematicPart(
          id: 'R1',
          type: PartType.r,
          pins: const [GridPoint(2, 4), GridPoint(4, 4)],
          value: 1000,
        ),
        SchematicPart(
          id: 'RF',
          type: PartType.r,
          pins: const [GridPoint(6, 2), GridPoint(8, 2)],
          value: 10000,
        ),
        SchematicPart(
          id: 'CF',
          type: PartType.c,
          pins: const [GridPoint(6, 0), GridPoint(8, 0)],
          value: 1e-7,
        ),
        SchematicPart(
          id: 'GND',
          type: PartType.gnd,
          pins: const [GridPoint(4, 8)],
        ),
      ],
      wires: const [
        [GridPoint(1, 5), GridPoint(1, 4), GridPoint(2, 4)],
        [GridPoint(4, 4), GridPoint(5, 4), GridPoint(6, 4)],
        [GridPoint(5, 4), GridPoint(5, 2), GridPoint(6, 2)],
        [GridPoint(5, 2), GridPoint(5, 0), GridPoint(6, 0)],
        [GridPoint(8, 0), GridPoint(9, 0), GridPoint(9, 2), GridPoint(8, 2)],
        [GridPoint(9, 2), GridPoint(9, 5), GridPoint(8, 5)],
        [GridPoint(6, 6), GridPoint(6, 8)],
        [GridPoint(1, 7), GridPoint(1, 8)],
        [GridPoint(1, 8), GridPoint(4, 8), GridPoint(6, 8)],
      ],
    ),
  ),
]);
