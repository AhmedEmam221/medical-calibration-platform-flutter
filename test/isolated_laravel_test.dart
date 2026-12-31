import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:medcalibrate_mobile/api.dart';
import 'package:medcalibrate_mobile/model.dart';
import 'package:medcalibrate_mobile/repository.dart';

// Explicit opt-in for a fresh, disposable loopback fixture only.
void main() {
  final env = Platform.environment;
  test(
    'Laravel sandbox visit, equipment file, report and correction',
    () async {
      final api = Api('http://127.0.0.1:8000/api/v1');
      final user = await api.login(env['LAB_EMAIL']!, env['LAB_PASSWORD']!);
      addTearDown(() async {
        await api.post('auth/logout');
        api.client.close();
      });
      final repo = Repository(api, user['id'], {}, (_) async {});
      final day = date(today);
      final tasks = await repo.load({
        'scheduled_from': day,
        'scheduled_to': day,
        'search': 'Disposable Flutter verification',
      });
      final v = Visit(
        tasks.singleWhere((a) => a['id'].toString() == env['LAB_REQUEST']),
      );
      expect(v.j['description'], 'Disposable Flutter verification');
      final int equipment = v.items.single['equipment_id'];
      if (v.canStart(repo.owner)) await repo.start(v.id);
      final task = Visit(await repo.read('engineer/tasks/${v.id}'));
      final summary = task.report(equipment);
      final report = summary == null
          ? null
          : Report(await repo.read('reports/${summary['id']}'));
      if (report != null) {
        expect(report.j['status'], returned);
        expect(rows(report.j['reviews']).last['comments'], isNotEmpty);
      }
      final d = Draft.open(task.id, equipment, report);
      if (report == null) {
        final bytes = base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
        );
        final doc = (await api.call(
          'equipment/$equipment/documents',
          filename: 'fixture.png',
          bytes: bytes,
          body: {'document_type': 'other', 'title': 'Isolated test'},
        ))['data'];
        expect(
          (await api.call(
            "equipment-documents/${doc['id']}/download",
            binary: true,
          ))['data'],
          bytes,
        );
        d.form.addAll(
          content({
            'calibration_date': day,
            'next_due_date': date(today.add(const Duration(days: 30))),
            'overall_result': 'INCONCLUSIVE',
            'summary': 'Disposable test fixture only',
            'measurements': [
              {
                'parameter_name': 'Test input',
                'unit': 'mV',
                'measured_value': '0',
                'tolerance_min': '-1.25',
              },
            ],
          }),
        );
      } else {
        d.form['summary'] =
            'Corrected training reference for disposable test fixture';
      }
      await repo.sync(d);
      expect(d.id, isNotNull);
      await repo.sync(d, submit: true);
      final saved = repo.reports['${d.id}'];
      expect(saved['status'], 'SUBMITTED');
      expect(saved['submission_count'], report == null ? 1 : 2);
      final replay = await api.call(
        'reports/${d.id}/submit',
        method: 'POST',
        body: d.j['submit'],
      );
      expect(replay['meta']['idempotent_replay'], true);
      expect(replay['data']['submission_count'], saved['submission_count']);
      // ignore: avoid_print
      print(
        "Report ${d.id} · ${saved['submission_count']} submission(s) · replay confirmed",
      );
    },
    skip: env['LAB_CONFIRM'] != 'disposable-loopback',
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
