import 'package:material_ui/material_ui.dart';

import 'model.dart';
import 'api.dart';
import 'repository.dart';
import 'common.dart';

class Editor extends StatefulWidget {
  final Repository repo;
  final Draft draft;
  const Editor(this.repo, this.draft, {super.key});
  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  Draft get d => widget.draft;
  Repository get repo => widget.repo;
  Json get f => d.form;
  Json get errors => d.j['errors'] ?? {};
  Json? get report => repo.reports['${d.id}'];
  bool busy = false, dirty = false, review = false;
  int change = 0;
  final dateRevisions = <String, int>{};
  Future<void> chooseDate(Json map, String name, String key) async {
    FocusScope.of(context).unfocus();
    final current = DateTime.tryParse(map[name] ?? '');
    final last = name == 'calibration_date' ? today : DateTime(9999, 12, 31);
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime(1),
      lastDate: last,
      initialDate: current != null && current.year > 0 && !current.isAfter(last)
          ? current
          : today,
    );
    if (picked != null && mounted) {
      map[name] = date(picked);
      dateRevisions[key] = (dateRevisions[key] ?? 0) + 1;
      changed();
    }
  }

  final scroll = ScrollController();
  String? warning;
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  Future<void> save({bool explicit = false}) async {
    if (d.frozen) return;
    final n = ++change;
    dirty = true;
    try {
      await repo.local(d);
      if (mounted && n == change) {
        setState(() {
          dirty = false;
          warning = null;
        });
        if (explicit) {
          FocusManager.instance.primaryFocus?.unfocus();
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() => warning = 'Save failed. Retry before leaving.');
      }
    }
  }

  void changed() {
    d.j.remove('errors');
    d.j.remove('error');
    save();
    setState(() {});
  }

  Future<void> act(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) {
        if (!d.frozen || d.j['error'] == null) {
          notice(context, e);
        }
        review = false;
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> sync({bool submit = false}) async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (submit &&
        !await confirm(
          context,
          'Submit for review?',
          'This locks the report. If offline, the confirmed request will wait in Drafts for retry.',
          'Confirm submit',
        )) {
      return;
    }
    final sending = submit || d.j['intent'] == true && d.frozen;
    await repo.sync(d, submit: submit);
    if (!mounted) return;
    notice(context, sending ? 'Submission confirmed' : 'Draft confirmed');
    if (sending) Navigator.pop(context);
  }

  Future<void> resolve() async {
    await repo.refresh(d);
    final v = repo.visit(d.task), s = repo.visit(d.task).report(d.equipment);
    final current = s == null ? null : repo.reports['${s['id']}'];
    if (!mounted) return;
    if (current == null && !v.canCreate(repo.owner, d.equipment) ||
        current != null && !Report(current).editable(repo.owner)) {
      throw Fault(403, 'Read only. Your local copy is retained.');
    }
    final useLocal = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: const Text('Compare versions'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            heading('Server'),
            if (current != null)
              summary(current['current_version'])
            else
              const Text('No report yet.'),
            gap,
            heading('Device'),
            summary(f),
            gap,
            const Text(
              'Keeping your copy starts a local edit against this version. Check it before syncing.',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          if (current != null)
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Use server copy'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Keep my edits'),
          ),
        ],
      ),
    );
    if (useLocal == null || !mounted) return;
    final next = Draft.open(
      d.task,
      d.equipment,
      current == null ? null : Report(current),
    );
    final chosen = useLocal ? d.form : next.form;
    d.j
      ..clear()
      ..addAll(next.j)
      ..['form'] = chosen;
    review = false;
    await save();
  }

  String fieldName(String key) {
    final parts = key.split('.');
    if (parts.length == 3 && int.tryParse(parts[1]) != null) {
      return "${parts.first == 'measurements' ? 'Measurement' : 'Standard'} ${int.parse(parts[1]) + 1} · ${pretty(parts.last)}";
    }
    return pretty(parts.last);
  }

  String? error(String key) {
    final e = errors[key];
    return e == null
        ? null
        : e is List
        ? e.join(' ')
        : '$e';
  }

  Widget field(
    Json map,
    String name, {
    String prefix = '',
    String? label,
    bool numeric = false,
    int lines = 1,
  }) {
    final key = prefix + name;
    final unit = numeric ? map['unit'] : null;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: TextFormField(
        key: ValueKey('$key-${identityHashCode(map)}-${dateRevisions[key]}'),
        initialValue: '${map[name] ?? ''}',
        minLines: lines,
        maxLines: name == 'parameter_name' || name == 'unit'
            ? 4
            : lines == 1
            ? 1
            : null,
        enabled: !busy,
        keyboardType: numeric
            ? const TextInputType.numberWithOptions(decimal: true, signed: true)
            : lines > 1
            ? TextInputType.multiline
            : TextInputType.text,
        textInputAction: lines == 1
            ? TextInputAction.next
            : TextInputAction.newline,
        scrollPadding: const EdgeInsets.only(bottom: 92, top: 32),
        decoration: InputDecoration(
          labelText: label ?? pretty(name),
          floatingLabelBehavior: FloatingLabelBehavior.always,
          errorText: error(key),
          suffixText: unit,
          suffixIcon: name.contains('date') || name == 'valid_until'
              ? IconButton(
                  tooltip: 'Choose date',
                  onPressed: busy ? null : () => chooseDate(map, name, key),
                  icon: const Icon(Icons.calendar_month_outlined),
                )
              : null,
          hintText: name.contains('date') || name == 'valid_until'
              ? 'YYYY-MM-DD'
              : null,
        ),
        onChanged: (s) {
          map[name] = s;
          changed();
        },
      ),
    );
  }

  Widget pair(Widget a, Widget b) => LayoutBuilder(
    builder: (c, box) => box.maxWidth < MediaQuery.textScalerOf(c).scale(292)
        ? Column(children: [a, b])
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: a),
              const SizedBox(width: 10),
              Expanded(child: b),
            ],
          ),
  );
  Widget header() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      heading(repo.deviceName(d), 21),
      Text(repo.visits['${d.task}']?['request_number'] ?? 'Visit ${d.task}'),
      gap,
      if (report != null)
        panel([
          heading("Report ${d.id} · ${pretty(report!['status'])}", 17),
          history(report!),
        ]),
      panel([
        heading('Calibration details'),
        field(f, 'calibration_date', label: 'Calibration date · UTC'),
        field(f, 'next_due_date', label: 'Next due date'),
        gap,
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: results.contains(f['overall_result'])
              ? f['overall_result']
              : null,
          decoration: InputDecoration(
            labelText: 'Overall result',
            errorText: error('overall_result'),
          ),
          items: [
            for (final r in results)
              DropdownMenuItem(value: r, child: Text(pretty(r))),
          ],
          onChanged: (s) {
            f['overall_result'] = s;
            changed();
          },
        ),
        field(f, 'summary', lines: 3),
      ]),
      panel([heading('Environment'), pair(forEnv(0), forEnv(1))]),
      panel([
        heading('Reference standards'),
        for (final (i, a) in rows(f['standards_used']).indexed) ...[
          rowTitle('standards_used', i, 'Standard'),
          for (final n in standards) field(a, n, prefix: 'standards_used.$i.'),
        ],
        add('standards_used', 20, 'Add standard'),
      ]),
      heading("Measurements · ${rows(f['measurements']).length}"),
      gap,
    ],
  );
  Widget forEnv(int i) => field(
    f['environmental_conditions'],
    environment[i],
    prefix: 'environmental_conditions.',
    numeric: true,
    label: i == 0 ? 'Temp (°C)' : 'Humidity (%)',
  );
  Widget rowTitle(String group, int i, String label) => Row(
    children: [
      Expanded(child: heading('$label ${i + 1}', 17)),
      IconButton(
        tooltip: 'Remove $label ${i + 1}',
        onPressed: () async {
          if (await confirm(
            context,
            'Remove $label ${i + 1}?',
            'This row will be removed from the local draft.',
            'Remove',
          )) {
            (f[group] as List).removeAt(i);
            changed();
          }
        },
        icon: const Icon(Icons.delete_outline),
      ),
    ],
  );
  Widget add(String group, int limit, String label) => TextButton.icon(
    onPressed: (f[group] as List).length >= limit
        ? null
        : () {
            (f[group] as List).add(<String, dynamic>{});
            changed();
          },
    icon: const Icon(Icons.add),
    label: Text(label),
  );
  Widget measurement(int i) {
    final a = rows(f['measurements'])[i];
    Widget input(int j, String label) => field(
      a,
      measures[j],
      prefix: 'measurements.$i.',
      numeric: j >= 2 && j <= 5,
      label: label,
    );
    final n = '${a['measured_value']}'.endsWith('.')
            ? null
            : double.tryParse('${a['measured_value']}'),
        min = double.tryParse('${a['tolerance_min']}'),
        max = double.tryParse('${a['tolerance_max']}');
    final long = (a['unit'] ?? '').length > 6;
    return panel([
      rowTitle('measurements', i, 'Measurement'),
      pair(input(0, 'Parameter'), input(1, 'Unit')),
      if (long) ...[
        input(2, 'Measured'),
        input(3, 'Reference'),
        input(4, 'Minimum'),
        input(5, 'Maximum'),
      ] else ...[
        pair(input(2, 'Measured'), input(3, 'Reference')),
        pair(input(4, 'Minimum'), input(5, 'Maximum')),
      ],
      input(6, 'Remarks'),
      if (n != null && (min != null || max != null)) ...[
        gap,
        Text(
          'Provisional · ${(min == null || n >= min) && (max == null || n <= max) ? "Within" : "Outside"} entered bounds',
        ),
      ],
    ]);
  }

  void reviewDraft() {
    FocusManager.instance.primaryFocus?.unfocus();
    final e = validate(f);
    setState(() {
      d.j['errors'] = e;
      review = e.isEmpty;
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Widget actions() {
    if (d.stage == 'conflict') {
      return FilledButton(
        onPressed: busy ? null : () => act(resolve),
        child: const Text('Reload & compare'),
      );
    }
    if (d.frozen) {
      return FilledButton(
        onPressed: busy ? null : () => act(sync),
        child: Text(
          d.j['intent'] == true
              ? 'Retry confirmed submission'
              : 'Retry draft sync',
        ),
      );
    }
    return OverflowBar(
      alignment: MainAxisAlignment.spaceEvenly,
      spacing: 4,
      children: review
          ? [
              TextButton(
                onPressed: busy ? null : () => setState(() => review = false),
                child: const Text('Edit'),
              ),
              TextButton(
                onPressed: busy ? null : () => act(sync),
                child: const Text('Sync draft'),
              ),
              FilledButton(
                onPressed: busy ? null : () => act(() => sync(submit: true)),
                child: const Text('Submit'),
              ),
            ]
          : [
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 48),
                ),
                onPressed: busy ? null : () => save(explicit: true),
                icon: const Icon(Icons.save_outlined),
                label: const Text('Save draft'),
              ),
              FilledButton(
                onPressed: busy ? null : reviewDraft,
                child: const Text('Review'),
              ),
            ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = rows(f['measurements']).length;
    final compact =
        MediaQuery.sizeOf(context).height -
            MediaQuery.viewInsetsOf(context).bottom <
        420;
    return PopScope(
      canPop: !busy && !dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && dirty) {
          notice(context, 'Wait for device save, or retry.');
        }
      },
      child: Scaffold(
        appBar: bar(
          review
              ? 'Review report'
              : d.id == null
              ? 'New report'
              : 'Report ${d.id}',
          [
            if (demo && d.id != null && !d.frozen)
              IconButton(
                tooltip: 'Simulate conflict',
                onPressed: busy
                    ? null
                    : () => act(() async {
                        await save();
                        repo.sim!.read('reports/${d.id}')['updated_at'] = now;
                        await repo.store();
                        await sync();
                      }),
                icon: const Icon(Icons.sync_problem),
              ),
          ],
        ),
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: review || d.frozen
                    ? ListView(
                        padding: pad,
                        children: [
                          if (d.j['error'] != null)
                            panel([heading(d.label), Text(d.j['error'])]),
                          panel([heading(repo.deviceName(d)), gap, summary(f)]),
                          if (report != null) history(report!),
                        ],
                      )
                    : ListView.builder(
                        controller: scroll,
                        padding: pad,
                        itemCount: count + 2,
                        itemBuilder: (c, i) => i == 0
                            ? header()
                            : i == count + 1
                            ? add('measurements', 200, 'Add measurement')
                            : measurement(i - 1),
                      ),
              ),
              Material(
                color: Colors.white,
                elevation: 5,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    vertical: compact ? 2 : 8,
                    horizontal: 10,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (errors.isNotEmpty)
                        Text(
                          'Check ${fieldName(errors.keys.first)} · ${error(errors.keys.first)}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      if (!compact || dirty || warning != null)
                        Text(
                          warning ??
                              (busy
                                  ? 'Syncing…'
                                  : dirty
                                  ? 'Saving…'
                                  : d.j['saved'] == null
                                  ? d.j['stamp'] == null
                                        ? 'New report · saved as you type'
                                        : 'Last confirmed · ${stamp(d.j['stamp'])}'
                                  : '${d.label} · ${stamp(d.j['saved'])}'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 12, color: green),
                        ),
                      actions(),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
