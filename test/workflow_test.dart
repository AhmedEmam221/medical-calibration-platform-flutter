import 'package:flutter_test/flutter_test.dart';
import 'package:medcalibrate_mobile/api.dart';
import 'package:medcalibrate_mobile/demo.dart';
import 'package:medcalibrate_mobile/model.dart';
import 'package:medcalibrate_mobile/repository.dart';

import 'dart:convert';

import 'package:http/http.dart';
import 'package:http/testing.dart';

Response ok(dynamic data, {Json meta = const {}}) => Response.bytes(
  utf8.encode(jsonEncode({'success': true, 'data': data, 'meta': meta})),
  200,
);
Api mock(MockClientHandler fn) =>
    Api('https://test.invalid/api/v1', MockClient(fn));
Draft filled() {
  final d = Draft.open(100, 1001);
  d.form.addAll(content(seed(1)['reports']['1000']['current_version']));
  return d;
}

void main() {
  test('owner and endpoint isolation blocks leaking pending work', () async {
    final first = Repository(Api('demo'), 1, {}, (_) async {}, simulate: true);
    final d = filled();
    await first.local(d);
    for (final other in [
      Repository(Api('demo'), 2, {}, (_) async {}, simulate: true),
      Repository(Api('https://other.invalid/api/v1'), 1, {}, (_) async {}),
    ]) {
      await expectLater(other.sync(d), throwsA(isA<Fault>()));
      expect(other.drafts, isEmpty);
    }
    first.closed = true;
    await expectLater(first.sync(d), throwsA(isA<Fault>()));
  });
  test('returned revision can be saved first and submitted later using a fresh key', () async {
    final repo = Repository(Api('demo'), 1, {}, (_) async {}, simulate: true);
    final d = Draft.open(101, 1010, Report(await repo.read('reports/1010')));
    d.form['summary'] = 'Revised training case';
    await repo.sync(d);
    expect(repo.reports['1010']['status'], returned);
    expect(repo.reports['1010']['permissions']['can_submit'], true);
    await repo.sync(d, submit: true);
    expect(repo.reports['1010']['status'], 'SUBMITTED');
    expect(repo.reports['1010']['current_version_number'], 2);
  });
  test('uncertain PUT reconciles exact content before retry', () async {
    final sim = Simulator(seed(1), 1);
    final d = Draft.open(100, 1000, Report(sim.read('reports/1000')));
    final stamp = d.j['stamp'];
    d.form['summary'] = 'Corrected demo notes';
    int writes = 0;
    final api = mock((r) async {
      final path = r.url.path.split('/api/v1/').last;
      if (r.method == 'GET') return ok(sim.read(path));
      writes++;
      final Json body = jsonDecode(r.body);
      if (body.remove('expected_updated_at') != stamp) {
        throw StateError('Wrong timestamp');
      }
      sim.save(d, body);
      throw ClientException('lost');
    });
    final repo = Repository(api, 1, {}, (_) async {});
    await expectLater(repo.sync(d), throwsA(isA<Fault>()));
    await repo.sync(d);
    expect(writes, 1);
    expect(d.stage, 'confirmed');
  });

  test('UTC week boundary, date only and strict dates', () {
    expect(date(monday(DateTime.utc(2027, 1, 3))), '2026-12-28');
    expect(calendar('2027-02-29'), false);
    expect(calendar('2028-02-29'), true);
    final f = filled().form;
    f['calibration_date'] = date(today.add(const Duration(days: 1)));
    expect(validate(f), contains('calibration_date'));
  });
  test('file and URL limits', () {
    expect(validFile('scan.PDF', 5120 * 1024), true);
    expect(validFile('x.pdf', 5120 * 1024 + 1), false);
    expect(validFile('x.exe', 1), false);
    expect(
      endpoint('https://test.invalid/api/v1/api/v1/'),
      'https://test.invalid/api/v1',
    );
    expect(() => endpoint(base, debug: false), throwsA(isA<Fault>()));
  });
  test('content preserves row order, raw partial values and zero; omits derived keys', () {
    final d = filled(), a = rows(d.form['measurements']).single;
    a.addAll({'tolerance_min': '-1.5', 'measured_value': '0', 'deviation': 99});
    expect(validate(d.form), isEmpty);
    final wire = content(d.form, wire: true);
    expect(wire['measurements'][0]['measured_value'], 0);
    expect(wire['measurements'][0], isNot(contains('deviation')));
    a['tolerance_max'] = '-2';
    expect(validate(d.form), contains('measurements.0.tolerance_max'));
    a['measured_value'] = '-.';
    expect(copy(d.j)['form']['measurements'][0]['measured_value'], '-.');
    expect(validate(d.form), contains('measurements.0.measured_value'));
    d.form['measurements'] = List.filled(201, a);
    expect(validate(d.form), contains('measurements'));
  });
  test('server filters and all pages', () async {
    final requests = <Uri>[];
    final api = mock((r) async {
      requests.add(r.url);
      return ok(
        [
          {'id': requests.length},
        ],
        meta: {'last_page': 2},
      );
    });
    final list = await api.tasks({
      'search': 'A B',
      'status': 'SCHEDULED',
      'scheduled_from': '2026-12-28',
      'scheduled_to': '2027-01-03',
    });
    expect(list.length, 2);
    expect(requests.last.queryParameters['page'], '2');
    expect(requests.last.queryParameters['search'], 'A B');
  });
  test(
    'login checks role and revokes denied session; 401 expires a bearer',
    () async {
      final calls = <String>[];
      final api = mock((r) async {
        calls.add(r.url.path);
        if (r.url.path.endsWith('/login')) return ok({'token': 'test'});
        if (r.url.path.endsWith('/me')) {
          return ok({'role': 'customer', 'is_active': true});
        }
        if (r.url.path.endsWith('/logout')) return ok(null);
        return Response('{"error":{"code":"UNAUTHENTICATED"}}', 401);
      });
      await expectLater(api.login('x', 'y'), throwsA(isA<Fault>()));
      expect(calls.last, endsWith('/logout'));
      bool expired = false;
      api
        ..token = 'test'
        ..expired = () {
          expired = true;
        };
      await expectLater(api.get('private'), throwsA(isA<Fault>()));
      expect(expired, true);
    },
  );
  test(
    'historical assignment, start, partial device submission and revision',
    () async {
      final repo = Repository(Api('demo'), 1, {}, (_) async {}, simulate: true);
      await repo.load();
      expect(repo.visit(104).canStart(1), false);
      await repo.start(102);
      expect(repo.visit(102).status, 'IN_PROGRESS');
      final d = filled();
      await repo.sync(d, submit: true);
      expect(repo.visit(100).status, 'IN_PROGRESS');
      expect(repo.visit(100).report(1001)!['status'], 'SUBMITTED');
      final revision = Draft.open(
        101,
        1010,
        Report(await repo.read('reports/1010')),
      );
      revision.form['summary'] = 'Corrected field notes';
      await repo.sync(revision, submit: true);
      expect(repo.reports['1010']['current_version_number'], 2);
      expect(repo.reports['1010']['status'], 'SUBMITTED');
    },
  );
  test('offline save stays a draft after reconnect; conflict preserves local value', () async {
    final repo = Repository(
      Api('demo'),
      1,
      {'offline': true},
      (_) async {},
      simulate: true,
    );
    final d = filled();
    await expectLater(repo.sync(d), throwsA(isA<Fault>()));
    expect(d.stage, 'save');
    repo.state['offline'] = false;
    await repo.sync(d);
    expect(repo.reports['1001']['status'], 'DRAFT');
    d.form['summary'] = 'Local change';
    repo.sim!.read('reports/1001')['updated_at'] = 'newer';
    await expectLater(repo.sync(d), throwsA(isA<Fault>()));
    expect(d.stage, 'conflict');
    expect(d.form['summary'], 'Local change');
  });
  test('lost create and lost submit: restart reconciles then replays exact durable JSON', () async {
    final sim = Simulator(seed(1), 1);
    final draft = filled();
    int creates = 0;
    final submits = <String>[];
    Json disk = {};
    final api = mock((r) async {
      final path = r.url.path.split('/api/v1/').last;
      if (r.method == 'GET') return ok(sim.read(path));
      if (path.endsWith('/reports')) {
        creates++;
        final Json data = jsonDecode(r.body);
        data.remove('equipment_id');
        sim.save(draft, data);
        throw ClientException('lost');
      }
      submits.add(r.body);
      if (submits.length == 1) throw ClientException('lost');
      return ok(
        {...sim.read('reports/1001'), 'status': 'SUBMITTED'},
        meta: {'idempotent_replay': true},
      );
    });
    Repository restore() => Repository(api, 1, copy(disk), (j) async {
      disk = copy(j);
    });
    await expectLater(
      restore().sync(draft, submit: true),
      throwsA(isA<Fault>()),
    );
    final r = restore();
    await expectLater(
      r.sync(Draft(r.drafts[draft.key])),
      throwsA(isA<Fault>()),
    );
    final last = restore();
    final pending = Draft(last.drafts[draft.key]);
    expect(pending.stage, 'submit');
    await Future.wait([last.sync(pending), last.sync(pending)]);
    expect(creates, 1);
    expect(submits.length, 2);
    expect(submits.first, submits.last);
    expect(last.drafts, isEmpty);
  });
  test('422 nested messages stop retries', () async {
    final api = mock(
      (r) async => r.method == 'GET'
          ? ok(Simulator(seed(1), 1).read('engineer/tasks/100'))
          : Response(
              '{"error":{"code":"VALIDATION_ERROR","details":{"measurements.0.unit":["Invalid unit"]}}}',
              422,
            ),
    );
    final d = filled();
    await expectLater(
      Repository(api, 1, {}, (_) async {}).sync(d),
      throwsA(isA<Fault>()),
    );
    expect(d.stage, 'invalid');
    expect(d.j['errors']['measurements.0.unit'], ['Invalid unit']);
  });
}
