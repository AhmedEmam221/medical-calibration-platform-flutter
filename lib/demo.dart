import 'model.dart';

const people = ['Maya Samir', 'Omar Nabil'];
Json seed(int owner) {
  final visits = <Json>[], reports = <String, dynamic>{};
  for (final (i, status) in [
    'IN_PROGRESS',
    returned,
    'SCHEDULED',
    'CERTIFICATE_ISSUED',
    'SCHEDULED',
    'SCHEDULED',
    'CANCELLED',
  ].indexed) {
    final day = i == 5
        ? null
        : date(today.add(Duration(days: [0, -1, 0, -6, 1, 0, 2][i])));
    final id = owner * 100 + i;
    final equipment = id * 10;
    final name = [
      'Patient monitor M8',
      'Infusion pump P2',
      'ECG recorder E4',
      'Ventilator V3',
      'Syringe pump S6',
      'Patient monitor M5',
      'ECG recorder E3',
    ][i];
    final assigned = i == 4 ? 3 - owner : owner;
    final visit = <String, dynamic>{
      'id': id,
      'request_number': 'CR-${today.year}-00$id',
      'scheduled_date': day,
      'status': status,
      'priority': i == 1 ? 'URGENT' : 'NORMAL',
      'organization': {
        'name': i.isEven ? 'Cedar Medical Center' : 'Riverbend Hospital',
      },
      'branch': {
        'name': i.isEven ? 'East campus' : 'Main clinic',
        'address': '14 Garden Street',
        'phone': 'Demo only',
      },
      'description':
          'Verify asset tag with the unit supervisor before testing.',
      'active_assignment': {
        'engineer': {'id': assigned, 'name': people[assigned - 1]},
      },
      'appointment': day == null
          ? null
          : {
              'location': i.isEven ? 'ICU · Bay 4' : 'Room 207',
              'start_time': i == 2 ? '14:30' : '09:00',
              'end_time': i == 2 ? '16:00' : '10:30',
              'status': i == 6 ? 'CANCELLED' : 'SCHEDULED',
            },
      'items': [
        for (int k = 0; k < (i == 0 ? 2 : 1); k++)
          {
            'equipment_id': equipment + k,
            'equipment': {
              'name': k == 0 ? name : 'Infusion pump P4',
              'asset_tag': 'MC-${equipment + k}',
              'serial_number': 'DM-${equipment + k}',
              'equipment_operational_status': 'operational',
            },
          },
      ],
      'reports': <Json>[],
    };
    visits.add(visit);
    if ([0, 1, 3].contains(i)) {
      final version = {
        'version_number': 1,
        'calibration_date': day,
        'next_due_date': date(today.add(const Duration(days: 180))),
        'summary': 'Demo fixture for field training only.',
        'overall_result': 'INCONCLUSIVE',
        'measurements': [
          {
            'parameter_name': 'Training signal',
            'unit': 'mV',
            'measured_value': 0.0,
          },
        ],
      };
      final report = <String, dynamic>{
        'id': equipment,
        'equipment_id': equipment,
        'engineer_id': owner,
        'calibration_request_id': id,
        'status': i == 0 ? 'DRAFT' : status,
        'permissions': {'can_edit': i != 3, 'can_submit': i == 0},
        'current_version': version,
        'current_version_number': 1,
        'versions': [version],
        'reviews': [
          if (i == 1)
            {
              'decision': 'RETURNED',
              'comments': 'Add the reference certificate and check the unit.',
            },
        ],
        'updated_at': now,
      };
      reports['$equipment'] = report;
      visit['reports'].add(report);
    }
  }
  return {'visits': visits, 'reports': reports};
}

class Simulator {
  final Json state;
  final int owner;
  Simulator(this.state, this.owner);
  Json read(String path) {
    if (path.startsWith('reports/')) {
      return state['reports'][path.split('/')[1]];
    }
    return rows(state['visits'])
        .firstWhere((a) => 'engineer/tasks/${a['id']}' == path);
  }

  Json start(int id) {
    final v = read('engineer/tasks/$id');
    if (!Visit(v).canStart(owner)) throw FaultDemo();
    v['status'] = 'IN_PROGRESS';
    return v;
  }

  Json save(Draft d, Json body) {
    final task = read('engineer/tasks/${d.task}');
    final r = <String, dynamic>{...?state['reports']['${d.equipment}']};
    final version =
        (r['current_version_number'] ?? 1) +
        (r['status'] == returned && r['permissions']['can_submit'] != true
            ? 1
            : 0);
    final v = {...body, 'version_number': version};
    r.addAll({
      'id': d.equipment,
      'engineer_id': owner,
      'equipment_id': d.equipment,
      'calibration_request_id': d.task,
      'permissions': {'can_edit': true, 'can_submit': true},
      'updated_at': now,
      'current_version_number': version,
      'status': r['status'] ?? 'DRAFT',
      'versions': [
        ...rows(r['versions']).where((a) => a['version_number'] != version),
        v,
      ],
      'current_version': v,
    });
    state['reports']['${d.equipment}'] = r;
    task['reports'] = [
      ...rows(task['reports']).where((a) => a['id'] != r['id']),
      r,
    ];
    return r;
  }

  Json submit(Draft d) {
    final r = read('reports/${d.id}');
    if (r['lastKey'] == d.j['submit']['idempotency_key']) return r;
    r.addAll({
      'status': 'SUBMITTED',
      'lastKey': d.j['submit']['idempotency_key'],
      'permissions': {'can_edit': false, 'can_submit': false},
      'updated_at': now,
    });
    final v = read('engineer/tasks/${d.task}');
    v['reports'] = [...rows(v['reports']).where((a) => a['id'] != r['id']), r];
    v['status'] =
        rows(v['reports']).length == rows(v['items']).length &&
            rows(v['reports']).every((a) => a['status'] == 'SUBMITTED')
        ? 'REPORT_SUBMITTED'
        : 'IN_PROGRESS';
    return r;
  }
}

class FaultDemo implements Exception {}
