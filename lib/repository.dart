import 'dart:convert';
import 'dart:math';

import 'api.dart';
import 'demo.dart';
import 'model.dart';

class Repository {
  final Api api;
  final int owner;
  final Json state;
  final Future<void> Function(Json) persist;
  final Simulator? sim;
  bool closed = false, busy = false;
  int generation = 0;
  Repository(
    this.api,
    this.owner,
    this.state,
    this.persist, {
    bool simulate = false,
  }) : sim = simulate
           ? Simulator(state.putIfAbsent('demo', () => seed(owner)), owner)
           : null;
  Json get visits => state.putIfAbsent('tasks', () => <String, dynamic>{});
  Json get reports => state.putIfAbsent('reports', () => <String, dynamic>{});
  Json get drafts => state.putIfAbsent('drafts', () => <String, dynamic>{});
  bool get offline => state['offline'] == true;
  Future<void> store() {
    check();
    return persist(state);
  }

  void bind(Draft draft) {
    check();
    final ownerKey = '${api.url}|$owner';
    if (draft.j.putIfAbsent('owner', () => ownerKey) != ownerKey) {
      throw Fault(403, 'Sign in as the draft owner');
    }
  }

  void check() {
    if (closed) throw Fault(401, 'Session closed');
  }

  void online() {
    check();
    if (offline) throw Fault(0, 'Offline · use Profile to reconnect');
  }

  String deviceName(Draft d) =>
      rows(visits['${d.task}']?['items'])
          .where((i) => i['equipment_id'] == d.equipment)
          .firstOrNull?['equipment']?['name'] ??
      'Equipment ${d.equipment}';
  Visit visit(int id) => Visit(visits['$id']);
  Future<List<Json>> load([Map<String, String> filters = const {}]) async {
    online();
    final request = ++generation;
    final list = sim == null
        ? await api.tasks(filters)
        : rows(sim!.state['visits']);
    check();
    if (request != generation) return list;
    if (filters.isEmpty) visits.clear();
    for (final j in list) {
      visits['${j['id']}'] = copy(taskContext(j));
    }
    await store();
    return list;
  }

  Json taskContext(Json raw) => {
    for (final field in [
      'id',
      'request_number',
      'organization',
      'branch',
      'requested_by',
      'priority',
      'description',
      'appointment',
      'scheduled_date',
      'active_assignment',
      'status',
      'items',
      'reports',
    ])
      field: raw[field],
  };
  Future<Json> read(String path) async {
    online();
    generation++;
    final j = sim == null ? await api.get(path) : copy(sim!.read(path));
    check();
    if (path.startsWith('reports')) {
      if (j['engineer_id'] != owner) throw Fault(403, 'Not your report');
      reports['${j['id']}'] = j;
    } else {
      visits['${j['id']}'] = taskContext(j);
    }
    await store();
    return j;
  }

  Future<void> start(int id) async {
    final v = Visit(await read('engineer/tasks/$id'));
    if (!v.canStart(owner)) {
      throw Fault(409, 'Check assignment and visit status');
    }
    online();
    final j = sim?.start(id) ?? await api.post('engineer/tasks/$id/start');
    visits['$id'] = copy(taskContext(j));
    await store();
  }

  Future<void> local(Draft d) {
    bind(d);
    if (d.frozen) throw StateError('Pending operation');
    d.j.addAll({'stage': 'local', 'saved': now});
    drafts[d.key] = d.j;
    return store();
  }

  Future<void> refresh(Draft d) async {
    final v = Visit(await read('engineer/tasks/${d.task}'));
    final r = v.report(d.equipment);
    if (r != null && r['engineer_id'] == owner) {
      await read('reports/${r['id']}');
    }
  }

  bool matches(Json a, Json b) =>
      jsonEncode(content(a, wire: true)) ==
          jsonEncode(content(b, wire: true)) ||
      const JsonEncoder().convert(normalize(content(a, wire: true))) ==
          jsonEncode(normalize(content(b, wire: true)));
  dynamic normalize(dynamic a) => switch (a) {
    num n => n.toDouble(),
    List l => l.map(normalize).toList(),
    Json m => m.map((k, v) => MapEntry(k, normalize(v))),
    _ => a,
  };
  Future<void> sync(Draft d, {bool submit = false}) async {
    bind(d);
    if (busy || d.stage == 'conflict') return;
    busy = true;
    final j = d.j;
    try {
      check();
      if (!d.frozen) {
        if (validate(d.form).isNotEmpty) {
          throw Fault(422, 'Incomplete', validate(d.form));
        }
        j.addAll({
          'stage': 'save',
          'intent': submit,
          'saved': now,
          'errors': <String, dynamic>{},
        });
        drafts[d.key] = j;
      }
      j['tries'] = (j['tries'] ?? 0) + 1;
      j['attempt'] = now;
      j.remove('error');
      await store();
      online();
      if (d.stage == 'save') {
        final v = Visit(await read('engineer/tasks/${d.task}'));
        final summary = v.report(d.equipment);
        Report? remote;
        if (summary != null) {
          if (summary['engineer_id'] != owner) {
            throw Fault(409, 'REPORT_ALREADY_EXISTS');
          }
          remote = Report(await read('reports/${summary['id']}'));
          if (!remote.editable(owner)) throw Fault(409, 'REPORT_LOCKED');
        } else if (d.id != null || !v.canCreate(owner, d.equipment)) {
          throw Fault(409, 'INVALID_STATE_TRANSITION');
        }
        final changed = remote?.id != d.id || remote?.stamp != j['stamp'];
        final same =
            remote != null &&
            matches(d.form, remote.j['current_version'] ?? {});
        if (changed &&
            !(j['uncertain'] == true && same && remote.submittable(owner))) {
          throw Fault(409, 'STALE_WRITE');
        }
        if (remote?.j['status'] == returned &&
            same &&
            !remote.submittable(owner)) {
          throw Fault(409, 'REVISION_REQUIRED');
        }
        final body = content(d.form, wire: true);
        if (!same || !remote.submittable(owner)) {
          j['uncertain'] = true;
          await store();
          online();
          final saved =
              sim?.save(d, body) ??
              (d.id == null
                  ? await api.post('calibration-requests/${d.task}/reports', {
                      'equipment_id': d.equipment,
                      ...body,
                    })
                  : (await api.call(
                      'reports/${d.id}/draft',
                      method: 'PUT',
                      body: {...body, 'expected_updated_at': j['stamp']},
                    ))['data']);
          remote = Report(copy(saved));
        }
        check();
        reports['${remote.id}'] = remote.j;
        j.addAll({
          'id': remote.id,
          'stamp': remote.stamp,
          'uncertain': false,
          'synced': now,
          'stage': 'confirmed',
        });
        if (j['intent'] == true) {
          if (!remote.submittable(owner)) throw Fault(409, 'REVISION_REQUIRED');
          final random = Random.secure();
          j['submit'] = {
            'idempotency_key': base64UrlEncode(
              List.generate(24, (_) => random.nextInt(256)),
            ),
            'expected_updated_at': remote.stamp,
          };
          j['stage'] = 'submit';
        }
        await store();
      }
      if (d.stage == 'submit') {
        online();
        final result =
            sim?.submit(d) ??
            await api.post('reports/${d.id}/submit', j['submit']);
        check();
        reports['${d.id}'] = copy(result);
        drafts.remove(d.key);
        j.addAll({
          'synced': now,
          'stamp': result['updated_at'],
          'stage': 'confirmed',
        });
        await store();
      }
      try {
        await refresh(d);
      } on Fault catch (e) {
        if (e.status == 401) rethrow;
      }
    } on Fault catch (e) {
      if (closed) rethrow;
      j['error'] = e.toString();
      if ([403, 404, 409, 422].contains(e.status)) {
        j['stage'] = e.status == 422 ? 'invalid' : 'conflict';
        j['errors'] = e.fields;
        j['uncertain'] = false;
        try {
          await refresh(d);
        } on Fault catch (_) {}
      }
      if (!closed) await store();
      rethrow;
    } finally {
      busy = false;
    }
  }
}
