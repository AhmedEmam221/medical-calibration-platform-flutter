import 'package:material_ui/material_ui.dart';

import 'model.dart';
import 'api.dart';
import 'repository.dart';
import 'common.dart';
import 'editor.dart';
import 'documents.dart';

class VisitPage extends StatefulWidget {
  final Repository repo;
  final int id;
  const VisitPage(this.repo, this.id, {super.key});
  @override
  State<VisitPage> createState() => _VisitPageState();
}

class _VisitPageState extends State<VisitPage> {
  Repository get repo => widget.repo;
  Visit get visit => repo.visit(widget.id);
  bool busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    if (!repo.offline) run(() => repo.read('engineer/tasks/${widget.id}'));
  }

  Future<void> run(Future<void> Function() fn) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await fn();
    } catch (e) {
      error = '$e';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit(int equipment) async {
    final key = '${visit.id}/$equipment';
    final s = visit.report(equipment);
    Report? r;
    if (s != null) {
      final path = 'reports/${s['id']}';
      Json? data = repo.reports['${s['id']}'];
      if (!repo.offline) {
        try {
          data = await repo.read(path);
        } on Fault catch (e) {
          if (e.status != 0 || data == null) rethrow;
        }
      }
      if (data == null) throw Fault(0, 'Open this report online first');
      r = Report(data);
    }
    if (!mounted) return;
    final d = repo.drafts[key] != null
        ? Draft(repo.drafts[key])
        : Draft.open(visit.id, equipment, r);
    if (r != null && !r.editable(repo.owner)) {
      await push(
        context,
        Scaffold(
          appBar: bar('Report ${r.id}'),
          body: SafeArea(
            child: ListView(
              padding: pad,
              children: [heading(pretty(r.j['status'])), gap, history(r.j)],
            ),
          ),
        ),
      );
    } else {
      await push(context, Editor(repo, d));
    }
  }

  Widget device(Json item) {
    final int id = item['equipment_id'];
    final e = item['equipment'] ?? {}, r = visit.report(id);
    final own = r == null || r['engineer_id'] == repo.owner;
    final saved = repo.drafts['${visit.id}/$id'] != null;
    final name = e['name'] ?? 'Equipment $id';
    return panel([
      diagram(name),
      gap,
      heading(name),
      Text(
        info([
          e['manufacturer'],
          e['model'],
          e['asset_tag'],
          e['serial_number'],
        ]),
      ),
      Text(
        'Operating status · ${pretty(e['equipment_operational_status'] ?? 'Unavailable')}',
      ),
      if (info([e['notes'], item['notes']]).isNotEmpty)
        Text(info([e['notes'], item['notes']])),
      const Divider(height: 28),
      if (r != null) ...[
        Text(
          "Report ${r['id']} · Rev ${r['current_version_number'] ?? '—'} · ${own ? 'You' : 'Author #${r['engineer_id']}'}",
        ),
        Text(info([pretty(r['status']), r['overall_result']])),
        gap,
      ],
      if (own && (r != null || visit.canCreate(repo.owner, id)))
        FilledButton(
          onPressed: busy ? null : () => run(() => edit(id)),
          child: Text(
            saved
                ? 'Open device draft'
                : r == null
                ? 'Create report'
                : r['status'] == 'DRAFT'
                ? 'Edit report'
                : r['status'] == returned
                ? 'Revise report'
                : 'View report',
          ),
        )
      else
        Text(
          !own
              ? 'Only the author can open this report.'
              : 'No report available.',
        ),
      TextButton.icon(
        onPressed: busy ? null : () => push(context, Documents(repo, id)),
        icon: const Icon(Icons.folder_outlined),
        label: const Text('Documents & history'),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final j = visit.j, a = j['appointment'], b = j['branch'];
    return Scaffold(
      appBar: bar(j['request_number']),
      body: SafeArea(
        child: ListView(
          padding: pad,
          children: [
            if (busy) const LinearProgressIndicator(),
            if (error != null) Text(error!),
            panel([
              Align(
                alignment: Alignment.centerLeft,
                child: tag(pretty(visit.status)),
              ),
              gap,
              heading(j['organization']?['name'] ?? 'Customer unavailable', 23),
              Text(info([b?['name'], b?['address'], b?['city']])),
              Text(
                info([
                  j['requested_by']?['name'],
                  b?['phone'] ?? 'No branch phone',
                ]),
              ),
              gap,
              heading(
                info([
                  visit.day ?? 'Unscheduled',
                  a?['start_time'],
                  a?['end_time'],
                ]),
                17,
              ),
              if (a != null)
                Text(
                  info([a['location'], 'Appointment ${pretty(a['status'])}']),
                ),
              Text(
                info([
                  j['active_assignment']?['engineer']?['name'],
                  visit.assigned(repo.owner)
                      ? 'Assigned to you'
                      : 'Historical assignment',
                ]),
              ),
              gap,
              Text(
                info([
                  j['description'],
                  a?['notes'],
                  j['active_assignment']?['notes'],
                ]),
              ),
              if (visit.canStart(repo.owner)) ...[
                gap,
                FilledButton(
                  onPressed: busy || repo.offline
                      ? null
                      : () => run(() async {
                          try {
                            await repo.start(visit.id);
                          } catch (_) {
                            await repo.read('engineer/tasks/${visit.id}');
                            if (visit.status != 'IN_PROGRESS') rethrow;
                          }
                        }),
                  child: Text(
                    repo.offline ? 'Connect to start' : 'Start visit',
                  ),
                ),
              ],
            ]),
            heading('Equipment · ${visit.items.length}'),
            gap,
            for (final item in visit.items) device(item),
          ],
        ),
      ),
    );
  }
}
