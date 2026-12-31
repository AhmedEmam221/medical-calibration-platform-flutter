import 'dart:convert';

typedef Json = Map<String, dynamic>;
Json copy(Json j) => jsonDecode(jsonEncode(j));
List<Json> rows(dynamic a) => (a as List? ?? []).cast<Json>();
String date(DateTime d) => d.toIso8601String().substring(0, 10);
DateTime get today =>
    DateTime.parse('${date(DateTime.now().toUtc())}T00:00:00Z');
DateTime monday(DateTime d) => d.subtract(Duration(days: d.weekday - 1));
String get now => DateTime.now().toUtc().toIso8601String();
String pretty(String s) => s.isEmpty
    ? s
    : s[0].toUpperCase() + s.substring(1).toLowerCase().replaceAll('_', ' ');
const returned = 'RETURNED_FOR_CORRECTION',
    results = ['PASS', 'FAIL', 'INCONCLUSIVE'];
const measures = [
  'parameter_name',
  'unit',
  'measured_value',
  'reference_value',
  'tolerance_min',
  'tolerance_max',
  'remarks',
];
const standards = ['name', 'certificate_number', 'valid_until'];
const environment = ['temperature_c', 'humidity_percent'];
const extensions = ['pdf', 'jpg', 'jpeg', 'png', 'doc', 'docx'];
bool validFile(String name, int size) =>
    size > 0 &&
    size <= 5120 * 1024 &&
    name.contains('.') &&
    extensions.contains(name.split('.').last.toLowerCase());

class Visit {
  final Json j;
  Visit(this.j);
  int get id => j['id'];
  String get status => j['status'];
  String? get day => j['scheduled_date'];
  List<Json> get items => rows(j['items']);
  Json? report(int equipment) =>
      rows(j['reports'])
          .where((r) => r['equipment_id'] == equipment)
          .firstOrNull;
  bool assigned(int owner) =>
      j['active_assignment']?['engineer']?['id'] == owner;
  bool get cancelled =>
      status == 'CANCELLED' || j['appointment']?['status'] == 'CANCELLED';
  bool canStart(int owner) =>
      assigned(owner) && status == 'SCHEDULED' && !cancelled;
  bool canCreate(int owner, int equipment) =>
      assigned(owner) &&
      items.any((i) => i['equipment_id'] == equipment) &&
      report(equipment) == null &&
      [
        'IN_PROGRESS',
        'REPORT_SUBMITTED',
        'TECHNICAL_REVIEW',
        'TECHNICALLY_APPROVED',
        returned,
      ].contains(status);
}

class Report {
  final Json j;
  Report(this.j);
  int get id => j['id'];
  String get stamp => j['updated_at'];
  bool editable(int owner) =>
      j['engineer_id'] == owner &&
      ['DRAFT', returned].contains(j['status']) &&
      j['permissions']?['can_edit'] == true;
  bool submittable(int owner) =>
      editable(owner) && j['permissions']?['can_submit'] == true;
}

class Draft {
  final Json j;
  Draft(this.j);
  int get task => j['task'];
  int get equipment => j['equipment'];
  int? get id => j['id'];
  String get key => '$task/$equipment';
  Json get form => j['form'];
  String get stage => j['stage'] ?? 'local';
  bool get frozen => ['save', 'submit', 'conflict'].contains(stage);
  String get label => switch (stage) {
    'save' || 'submit' => 'Pending sync',
    'confirmed' => 'Confirmed',
    'local' => 'Saved on device',
    _ => 'Needs attention',
  };
  factory Draft.open(int task, int equipment, [Report? r]) => Draft({
    'task': task,
    'equipment': equipment,
    'id': r?.id,
    'stamp': r?.stamp,
    'form': content(r?.j['current_version'] ?? {}),
    'stage': r == null ? 'local' : 'confirmed',
  });
}

Json content(Json raw, {bool wire = false}) {
  Json fields(Json x, List<String> names) => {
    for (final n in names) n: convert(n, x[n], wire),
  };
  final m = rows(raw['measurements']);
  return {
    ...fields(raw, [
      'calibration_date',
      'next_due_date',
      'summary',
      'overall_result',
    ]),
    'environmental_conditions': fields(
      raw['environmental_conditions'] ?? {},
      environment,
    ),
    'standards_used': [
      for (final s in rows(raw['standards_used'])) fields(s, standards),
    ],
    'measurements': [
      for (final a in m) fields(a, measures),
      if (m.isEmpty && !wire) <String, dynamic>{},
    ],
  };
}

dynamic convert(String n, dynamic value, bool wire) {
  final s = (value ?? '').toString();
  if (!wire) return s;
  if (s.trim().isEmpty) return null;
  if (environment.contains(n) || measures.sublist(2, 6).contains(n)) {
    return num.parse(s.trim());
  }
  return s.trim();
}

bool calendar(String s) {
  final d = DateTime.tryParse('${s}T00:00:00Z');
  return d != null && date(d) == s;
}

Json validate(Json f) {
  final e = <String, dynamic>{};
  void length(String key, dynamic value, int min, int max) {
    final count = (value ?? '').toString().trim().runes.length;
    if (count < min || count > max) e[key] = 'Use $min–$max characters';
  }

  double? number(
    String key,
    dynamic value, [
    double low = -1e9,
    double high = 1e9,
  ]) {
    final s = (value ?? '').toString().trim();
    if (s.isEmpty && !key.endsWith('measured_value')) return null;
    final n = double.tryParse(s);
    if (n == null || !n.isFinite || n < low || n > high || s.endsWith('.')) {
      e[key] = 'Enter a number from $low to $high';
    }
    return n;
  }

  final String start = f['calibration_date'] ?? '',
      due = f['next_due_date'] ?? '';
  if (!calendar(start) || start.compareTo(date(today)) > 0) {
    e['calibration_date'] = 'Use YYYY-MM-DD, through today (UTC)';
  }
  if (!calendar(due) || due.compareTo(start) <= 0) {
    e['next_due_date'] = 'Use YYYY-MM-DD after calibration';
  }
  if (!results.contains(f['overall_result'])) {
    e['overall_result'] = 'Choose a result';
  }
  length('summary', f['summary'], 5, 5000);
  for (final n in environment) {
    number(
      'environmental_conditions.$n',
      f['environmental_conditions']?[n],
      n == 'temperature_c' ? -50 : 0,
      100,
    );
  }
  final s = rows(f['standards_used']), m = rows(f['measurements']);
  if (s.length > 20) e['standards_used'] = 'At most 20 standards';
  for (final (i, a) in s.indexed) {
    length('standards_used.$i.name', a['name'], 1, 255);
    length(
      'standards_used.$i.certificate_number',
      a['certificate_number'],
      0,
      255,
    );
    if ((a['valid_until'] ?? '') != '' && !calendar(a['valid_until'])) {
      e['standards_used.$i.valid_until'] = 'Use YYYY-MM-DD';
    }
  }
  if (m.isEmpty || m.length > 200) e['measurements'] = 'Use 1–200 measurements';
  for (final (i, a) in m.indexed) {
    final k = 'measurements.$i.';
    length('${k}parameter_name', a['parameter_name'], 1, 255);
    length('${k}unit', a['unit'], 0, 32);
    length('${k}remarks', a['remarks'], 0, 500);
    for (final n in measures.sublist(2, 4)) {
      number(k + n, a[n]);
    }
    final low = number('${k}tolerance_min', a['tolerance_min']),
        high = number('${k}tolerance_max', a['tolerance_max']);
    if (low != null && high != null && low > high) {
      e['${k}tolerance_max'] = 'Below minimum';
    }
  }
  return e;
}
