import 'package:circuit_core/circuit_core.dart';
import 'package:material_ui/material_ui.dart';

import '../utils/equation_formatter.dart';
import '../utils/typography.dart';

/// Opens a Persian modal bottom sheet to add, edit, and delete [SchematicQuery]
/// entries without editing raw JSON. Every mutation fires its callback
/// immediately so the workspace persists and re-runs `answer(netlist)` live.
Future<void> showQueryManagerSheet(
  BuildContext context, {
  required Schematic schematic,
  required ValueChanged<SchematicQuery> onAdd,
  required void Function(int index, SchematicQuery query) onUpdate,
  required ValueChanged<int> onDelete,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (context) => _QueryManagerSheet(
      schematic: schematic,
      onAdd: onAdd,
      onUpdate: onUpdate,
      onDelete: onDelete,
    ),
  );
}

class _QueryManagerSheet extends StatefulWidget {
  const _QueryManagerSheet({
    required this.schematic,
    required this.onAdd,
    required this.onUpdate,
    required this.onDelete,
  });

  final Schematic schematic;
  final ValueChanged<SchematicQuery> onAdd;
  final void Function(int index, SchematicQuery query) onUpdate;
  final ValueChanged<int> onDelete;

  @override
  State<_QueryManagerSheet> createState() => _QueryManagerSheetState();
}

class _QueryManagerSheetState extends State<_QueryManagerSheet> {
  late List<SchematicQuery> _queries;
  late final List<PinRef> _pinOptions;
  late final List<String> _elementOptions;
  late final List<SchematicPart> _twoPinParts;

  bool _formOpen = false;
  int? _editingIndex;

  QueryKind _selectedKind = QueryKind.voltage;
  PinRef? _pinA;
  PinRef? _pinB;
  String? _selectedElement;
  Set<String> _excluded = {};
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _queries = List<SchematicQuery>.from(widget.schematic.queries);

    final pins = <PinRef>[];
    final elements = <String>[];
    final twoPin = <SchematicPart>[];
    for (final p in widget.schematic.parts) {
      for (final pinName in p.type.pinNames) {
        pins.add(PinRef(part: p.id, pin: pinName));
      }
      if (p.type != PartType.gnd) {
        elements.add(p.id);
        if (p.type != PartType.opamp && p.type.pinNames.length >= 2) {
          twoPin.add(p);
        }
      }
    }
    _pinOptions = pins;
    _elementOptions = elements;
    _twoPinParts = twoPin;
  }

  void _openAddForm() {
    setState(() {
      _formOpen = true;
      _editingIndex = null;
      _errorText = null;
      _selectedKind = _pinOptions.length >= 2
          ? QueryKind.voltage
          : QueryKind.current;
      _applyDefaultPins();
      _selectedElement = _elementOptions.isNotEmpty
          ? _elementOptions.first
          : null;
      _excluded = {};
    });
  }

  void _openEditForm(int index) {
    final query = _queries[index];
    setState(() {
      _formOpen = true;
      _editingIndex = index;
      _errorText = null;
      _selectedKind = query.kind;
      _excluded = {};
      _applyDefaultPins();
      _selectedElement = _elementOptions.isNotEmpty
          ? _elementOptions.first
          : null;

      switch (query) {
        case SchematicVoltageQuery(:final between):
          _pinA = between[0];
          _pinB = between[1];
        case SchematicCurrentQuery(:final element):
          _selectedElement = element;
        case SchematicPowerQuery(:final element):
          _selectedElement = element;
        case SchematicTheveninQuery(:final port, :final exclude):
          _pinA = port[0];
          _pinB = port[1];
          _excluded = exclude.toSet();
        case SchematicNortonQuery(:final port, :final exclude):
          _pinA = port[0];
          _pinB = port[1];
          _excluded = exclude.toSet();
      }
    });
  }

  void _applyDefaultPins() {
    if (_pinOptions.length >= 2) {
      _pinA = _pinOptions[0];
      final gndPin = _pinOptions.where((r) => r.pin == 'g').firstOrNull;
      _pinB = (gndPin != null && gndPin != _pinA) ? gndPin : _pinOptions[1];
    } else if (_pinOptions.isNotEmpty) {
      _pinA = _pinOptions.first;
      _pinB = _pinOptions.first;
    } else {
      _pinA = null;
      _pinB = null;
    }
  }

  void _closeForm() {
    setState(() {
      _formOpen = false;
      _editingIndex = null;
      _errorText = null;
    });
  }

  void _saveForm() {
    try {
      final SchematicQuery query;
      switch (_selectedKind) {
        case QueryKind.voltage:
          if (_pinA == null || _pinB == null) {
            setState(
              () => _errorText =
                  'هر دو پین اندازه\u200cگیری ولتاژ را انتخاب کنید.',
            );
            return;
          }
          query = SchematicVoltageQuery([_pinA!, _pinB!]);
        case QueryKind.current:
          if (_selectedElement == null || _selectedElement!.isEmpty) {
            setState(
              () => _errorText = 'یک المان برای محاسبه جریان انتخاب کنید.',
            );
            return;
          }
          query = SchematicCurrentQuery(_selectedElement!);
        case QueryKind.power:
          if (_selectedElement == null || _selectedElement!.isEmpty) {
            setState(
              () => _errorText = 'یک المان برای محاسبه توان انتخاب کنید.',
            );
            return;
          }
          query = SchematicPowerQuery(_selectedElement!);
        case QueryKind.thevenin:
          if (_pinA == null || _pinB == null) {
            setState(() => _errorText = 'دو پین پورت تونن را انتخاب کنید.');
            return;
          }
          final sortedExclude = _elementOptions
              .where(_excluded.contains)
              .toList(growable: false);
          query = SchematicTheveninQuery([
            _pinA!,
            _pinB!,
          ], exclude: sortedExclude);
        case QueryKind.norton:
          if (_pinA == null || _pinB == null) {
            setState(() => _errorText = 'دو پین پورت نورتون را انتخاب کنید.');
            return;
          }
          final sortedExclude = _elementOptions
              .where(_excluded.contains)
              .toList(growable: false);
          query = SchematicNortonQuery([
            _pinA!,
            _pinB!,
          ], exclude: sortedExclude);
      }

      final editIdx = _editingIndex;
      if (editIdx == null) {
        setState(() {
          _queries = [..._queries, query];
          _formOpen = false;
          _errorText = null;
        });
        widget.onAdd(query);
      } else {
        setState(() {
          final next = List<SchematicQuery>.from(_queries);
          next[editIdx] = query;
          _queries = next;
          _formOpen = false;
          _editingIndex = null;
          _errorText = null;
        });
        widget.onUpdate(editIdx, query);
      }
    } on FormatException catch (e) {
      setState(() => _errorText = e.message);
    }
  }

  void _deleteAt(int index) {
    setState(() {
      final next = List<SchematicQuery>.from(_queries)..removeAt(index);
      _queries = next;
    });
    widget.onDelete(index);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.85;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
        padding: EdgeInsets.only(bottom: viewInsets.bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 8, 8),
                child: Row(
                  children: [
                    if (_formOpen)
                      IconButton(
                        tooltip: 'بازگشت به فهرست',
                        icon: const Icon(Icons.arrow_back_rounded),
                        onPressed: _closeForm,
                      )
                    else
                      Icon(
                        Icons.manage_search_rounded,
                        size: 22,
                        color: colorScheme.primary,
                      ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _formOpen
                                ? (_editingIndex == null
                                      ? 'افزودن پرسش جدید'
                                      : 'ویرایش پرسش')
                                : 'مدیریت پرسش‌های مدار',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (!_formOpen)
                            Text(
                              'تغییرات بلافاصله ذخیره و پاسخ‌ها بازمحاسبه می‌شوند.',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'بستن',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: _formOpen ? _buildForm(context) : _buildList(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildList(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final canAdd = _pinOptions.isNotEmpty || _elementOptions.isNotEmpty;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_queries.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colorScheme.outlineVariant),
            ),
            child: Column(
              children: [
                Icon(
                  Icons.quiz_outlined,
                  size: 32,
                  color: colorScheme.onSurfaceVariant,
                ),
                const SizedBox(height: 8),
                const Text(
                  'هنوز پرسشی برای این مدار تعریف نشده است.',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 4),
                Text(
                  'می‌توانید ولتاژ، جریان، توان یا معادل تونن و نورتون را اضافه کنید.',
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          )
        else
          for (var i = 0; i < _queries.length; i++) ...[
            _QueryListTile(
              query: _queries[i],
              onEdit: () => _openEditForm(i),
              onDelete: () => _deleteAt(i),
            ),
            const SizedBox(height: 8),
          ],
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: canAdd ? _openAddForm : null,
          icon: const Icon(Icons.add_rounded, size: 20),
          label: const Text('افزودن پرسش جدید'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        ),
        if (!canAdd) ...[
          const SizedBox(height: 8),
          Text(
            'برای افزودن پرسش، ابتدا حداقل یک المان به طرحواره اضافه کنید.',
            style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
            textAlign: TextAlign.center,
          ),
        ],
      ],
    );
  }

  Widget _buildForm(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final needsPins =
        _selectedKind == QueryKind.voltage ||
        _selectedKind == QueryKind.thevenin ||
        _selectedKind == QueryKind.norton;
    final needsElement =
        _selectedKind == QueryKind.current || _selectedKind == QueryKind.power;
    final needsExclude =
        _selectedKind == QueryKind.thevenin ||
        _selectedKind == QueryKind.norton;

    final kindChoices = <(QueryKind, String)>[
      (QueryKind.voltage, 'ولتاژ'),
      (QueryKind.current, 'جریان'),
      (QueryKind.power, 'توان'),
      (QueryKind.thevenin, 'تونن'),
      (QueryKind.norton, 'نورتون'),
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'نوع پرسش',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (kind, label) in kindChoices)
              ChoiceChip(
                label: Text(label),
                selected: _selectedKind == kind,
                onSelected: (_) => setState(() {
                  _selectedKind = kind;
                  _errorText = null;
                }),
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
        const SizedBox(height: 16),
        if (needsPins) ...[
          Text(
            _selectedKind == QueryKind.voltage
                ? 'پین‌های اندازه‌گیری ولتاژ (V+ و V−)'
                : 'پین‌های پورت (پورت مثبت و منفی)',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
          if (_twoPinParts.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final part in _twoPinParts)
                  ActionChip(
                    label: Text(
                      'دو سر ${part.id}',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      setState(() {
                        _pinA = PinRef(
                          part: part.id,
                          pin: part.type.pinNames[0],
                        );
                        _pinB = PinRef(
                          part: part.id,
                          pin: part.type.pinNames[1],
                        );
                        _errorText = null;
                      });
                    },
                  ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          if (_pinOptions.isEmpty)
            Text(
              'هیچ پینی در طرحواره وجود ندارد.',
              style: TextStyle(fontSize: 12.5, color: colorScheme.error),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final pinADropdown = DropdownButtonFormField<PinRef>(
                  key: ValueKey('pinA_${_selectedKind.name}_$_pinA'),
                  initialValue: _pinOptions.contains(_pinA) ? _pinA : null,
                  decoration: InputDecoration(
                    labelText: _selectedKind == QueryKind.voltage
                        ? 'پین مثبت (V+)'
                        : 'پورت مثبت',
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    for (final ref in _pinOptions)
                      DropdownMenuItem(
                        value: ref,
                        child: Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text(
                            formatPinPickerLabel(widget.schematic, ref),
                            style: engineeringTextStyle(fontSize: 12.5),
                          ),
                        ),
                      ),
                  ],
                  onChanged: (val) => setState(() {
                    _pinA = val;
                    _errorText = null;
                  }),
                );
                final pinBDropdown = DropdownButtonFormField<PinRef>(
                  key: ValueKey('pinB_${_selectedKind.name}_$_pinB'),
                  initialValue: _pinOptions.contains(_pinB) ? _pinB : null,
                  decoration: InputDecoration(
                    labelText: _selectedKind == QueryKind.voltage
                        ? 'پین منفی (V−)'
                        : 'پورت منفی',
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    for (final ref in _pinOptions)
                      DropdownMenuItem(
                        value: ref,
                        child: Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text(
                            formatPinPickerLabel(widget.schematic, ref),
                            style: engineeringTextStyle(fontSize: 12.5),
                          ),
                        ),
                      ),
                  ],
                  onChanged: (val) => setState(() {
                    _pinB = val;
                    _errorText = null;
                  }),
                );
                if (constraints.maxWidth < 420) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      pinADropdown,
                      const SizedBox(height: 10),
                      pinBDropdown,
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: pinADropdown),
                    const SizedBox(width: 10),
                    Expanded(child: pinBDropdown),
                  ],
                );
              },
            ),
        ],
        if (needsElement) ...[
          const Text(
            'انتخاب المان',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          if (_elementOptions.isEmpty)
            Text(
              'هیچ المانی (غیر از زمین) در طرحواره وجود ندارد.',
              style: TextStyle(fontSize: 12.5, color: colorScheme.error),
            )
          else
            Directionality(
              textDirection: TextDirection.ltr,
              child: DropdownButtonFormField<String>(
                key: ValueKey('el_${_selectedKind.name}_$_selectedElement'),
                initialValue: _elementOptions.contains(_selectedElement)
                    ? _selectedElement
                    : null,
                decoration: InputDecoration(
                  labelText: _selectedKind == QueryKind.current
                      ? 'I(element)'
                      : 'P(element)',
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                items: [
                  for (final id in _elementOptions)
                    DropdownMenuItem(
                      value: id,
                      child: Text(
                        id,
                        style: engineeringTextStyle(fontSize: 12.5),
                      ),
                    ),
                ],
                onChanged: (val) => setState(() {
                  _selectedElement = val;
                  _errorText = null;
                }),
              ),
            ),
        ],
        if (needsExclude) ...[
          const SizedBox(height: 16),
          const Text(
            'المان‌های حذف‌شده هنگام محاسبه معادل (exclude)',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            'برای نمونه، مقاومت بار (RL) را انتخاب کنید تا از مدار جدا شود.',
            style: TextStyle(
              fontSize: 11.5,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          if (_elementOptions.isEmpty)
            Text(
              'المانی برای حذف وجود ندارد.',
              style: TextStyle(
                fontSize: 12,
                color: colorScheme.onSurfaceVariant,
              ),
            )
          else
            Directionality(
              textDirection: TextDirection.ltr,
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final id in _elementOptions)
                    FilterChip(
                      label: Text(
                        id,
                        style: engineeringTextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      selected: _excluded.contains(id),
                      visualDensity: VisualDensity.compact,
                      onSelected: (selected) {
                        setState(() {
                          if (selected) {
                            _excluded = {..._excluded, id};
                          } else {
                            _excluded = {..._excluded}..remove(id);
                          }
                        });
                      },
                    ),
                ],
              ),
            ),
        ],
        if (_errorText != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: colorScheme.errorContainer.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              _errorText!,
              style: TextStyle(
                color: colorScheme.onErrorContainer,
                fontSize: 12.5,
              ),
            ),
          ),
        ],
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _closeForm,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                child: const Text('انصراف'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                onPressed: _saveForm,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                child: Text(
                  _editingIndex == null ? 'افزودن پرسش' : 'ذخیره تغییرات',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _QueryListTile extends StatelessWidget {
  const _QueryListTile({
    required this.query,
    required this.onEdit,
    required this.onDelete,
  });

  final SchematicQuery query;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final exclude = switch (query) {
      SchematicTheveninQuery(:final exclude) => exclude,
      SchematicNortonQuery(:final exclude) => exclude,
      _ => const <String>[],
    };

    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  queryKindLabel(query.kind),
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    formatSchematicQuerySpec(query),
                    style: engineeringTextStyle(
                      fontSize: 12,
                      color: colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (exclude.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'حذف‌شده:',
                        style: TextStyle(
                          fontSize: 11,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      for (final id in exclude)
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.secondaryContainer,
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              id,
                              style: engineeringTextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: colorScheme.onSecondaryContainer,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          IconButton(
            tooltip: 'ویرایش پرسش',
            icon: const Icon(Icons.edit_outlined, size: 20),
            style: IconButton.styleFrom(
              minimumSize: const Size(48, 48),
              tapTargetSize: MaterialTapTargetSize.padded,
            ),
            onPressed: onEdit,
          ),
          IconButton(
            tooltip: 'حذف پرسش',
            icon: Icon(
              Icons.delete_outline_rounded,
              size: 20,
              color: colorScheme.error,
            ),
            style: IconButton.styleFrom(
              minimumSize: const Size(48, 48),
              tapTargetSize: MaterialTapTargetSize.padded,
            ),
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}
