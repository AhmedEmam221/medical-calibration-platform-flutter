import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import 'model.dart';
import 'api.dart';
import 'repository.dart';
import 'common.dart';
import 'visit.dart';
import 'editor.dart';

class Planner extends StatefulWidget {
  final Repository repo;
  final String name;
  final void Function(bool) logout;
  const Planner(this.repo, this.name, this.logout, {super.key});
  @override
  State<Planner> createState() => _PlannerState();
}

class _PlannerState extends State<Planner> {
  Repository get repo => widget.repo;
  int index = 0, serial = 0;
  DateTime week = monday(today);
  String? day, error;
  String filter = '', query = '';
  final search = TextEditingController();
  Set<int>? ids;
  bool loading = false;
  @override
  void initState() {
    super.initState();
    refresh();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> refresh({bool all = true}) async {
    final generation = ++serial;
    setState(() {
      loading = true;
      error = null;
      ids = null;
    });
    try {
      if (repo.offline) return;
      if (!demo && all) {
        final me = await repo.api.get('auth/me');
        if (me['role'] != 'field_engineer' ||
            me['id'] != repo.owner ||
            me['is_active'] != true) {
          repo.api.expired?.call();
          return;
        }
      }
      if (generation != serial) return;
      if (all || demo) await repo.load();
      if (!demo && generation == serial) {
        final selected = await repo.load({
          if (filter != 'undated') ...{
            'scheduled_from': date(week),
            'scheduled_to': date(week.add(const Duration(days: 6))),
          },
          if (filter.isNotEmpty && filter != 'undated') 'status': filter,
          if (query.isNotEmpty) 'search': query,
        });
        if (generation == serial) {
          ids = selected.map((a) => a['id'] as int).toSet();
        }
      }
    } catch (e) {
      if (mounted && generation == serial) error = '$e';
    } finally {
      if (mounted && generation == serial) setState(() => loading = false);
    }
  }

  void reset() {
    search.clear();
    query = filter = '';
    day = null;
    week = monday(today);
    refresh();
  }

  Future<void> open(Widget page) async {
    await push(context, page);
    if (mounted) refresh();
  }

  List<Visit> get tasks => repo.visits.values.map((j) => Visit(j)).toList();
  int rank(Visit v) => !v.assigned(repo.owner)
      ? 5
      : v.status == returned
      ? 0
      : v.status == 'IN_PROGRESS'
      ? 1
      : v.status == 'SCHEDULED'
      ? 2
      : 4;
  Widget card(Visit v) {
    final j = v.j, a = j['appointment'];
    final title = v.items
        .map((i) => i['equipment']?['name'] ?? 'Equipment')
        .join(' + ');
    return panel([
      Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          heading(
            v.day == null
                ? 'Unscheduled'
                : info([
                    DateFormat('EEE d MMM').format(DateTime.parse(v.day!)),
                    a?['start_time'],
                  ]),
            15,
          ),
          tag(pretty(v.status)),
        ],
      ),
      gap,
      Row(
        children: [
          Expanded(child: heading(title, 18)),
          const Icon(Icons.chevron_right, color: green),
        ],
      ),
      Text(info([j['organization']?['name'], j['branch']?['name']])),
      const SizedBox(height: 6),
      Text(
        info([
          j['request_number'],
          a?['location'],
          if (!v.assigned(repo.owner)) 'Reassigned',
          if (j['priority'] == 'URGENT') 'Urgent',
        ]),
        style: const TextStyle(
          color: green,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    ], tap: () => open(VisitPage(repo, v.id)));
  }

  List<Widget> planner(BuildContext c) {
    final days = List.generate(7, (i) => week.add(Duration(days: i)));
    final visible = tasks
        .where(
          (v) =>
              !v.cancelled &&
              (ids?.contains(v.id) ?? true) &&
              (filter == 'undated'
                  ? v.day == null
                  : days.any((a) => date(a) == v.day) &&
                        (filter == '' || v.status == filter)) &&
              (ids != null ||
                  info([v.j['request_number'], v.j['description']])
                      .toLowerCase()
                      .contains(query.toLowerCase())),
        )
        .toList();
    final chosen = visible.where((v) => day == null || day == v.day).toList()
      ..sort(
        (a, b) => rank(a) != rank(b)
            ? rank(a).compareTo(rank(b))
            : info([a.day, a.j['appointment']?['start_time']])
                  .compareTo(info([b.day, b.j['appointment']?['start_time']])),
      );
    final scale = MediaQuery.textScalerOf(c).scale(14) / 14;
    return [
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          heading('My tasks', 26),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final i in [-1, 0, 1])
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: () {
                    if (i == 0) {
                      reset();
                      return;
                    }
                    day = null;
                    week = week.add(Duration(days: i * 7));
                    if (filter == 'undated') filter = '';
                    refresh(all: false);
                  },
                  child: i == 0
                      ? const Text('Today')
                      : Icon(
                          i < 0 ? Icons.chevron_left : Icons.chevron_right,
                          semanticLabel: i < 0 ? 'Previous week' : 'Next week',
                        ),
                ),
            ],
          ),
        ],
      ),
      Text(
        '${DateFormat('d MMM').format(week)} – ${DateFormat('d MMM yyyy').format(days.last)}',
      ),
      gap,
      LayoutBuilder(
        builder: (c, b) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final d in days)
                Builder(
                  builder: (c) {
                    final count = visible.where((v) => v.day == date(d)).length;
                    final selected = day == date(d);
                    return Semantics(
                      button: true,
                      selected: selected,
                      label: '${DateFormat.yMMMMd().format(d)}, $count visits',
                      excludeSemantics: true,
                      child: Material(
                        color: selected ? mint : Colors.white,
                        child: InkWell(
                          onTap: () {
                            setState(() => day = selected ? null : date(d));
                            if (filter == 'undated') {
                              filter = '';
                              refresh(all: false);
                            }
                          },
                          child: Container(
                            width: (b.maxWidth / 7).clamp(
                              48 * scale,
                              150 * scale,
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            decoration: BoxDecoration(
                              border: Border.all(
                                color: selected ? green : line,
                                width: selected ? 2 : .5,
                              ),
                            ),
                            child: Column(
                              children: [
                                Text(
                                  DateFormat('EEE').format(d),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: d == today ? green : navy,
                                    fontWeight: d == today
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                  ),
                                ),
                                heading('${d.day}'),
                                Container(
                                  height: 4,
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 5,
                                  ),
                                  color: count > 0 ? green : mint,
                                ),
                                Text('$count'),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
      gap,
      TextField(
        controller: search,
        maxLength: 100,
        decoration: InputDecoration(
          counterText: '',
          hintText: 'Request no. or description',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: IconButton(
            tooltip: 'Search',
            onPressed: () {
              query = search.text.trim();
              refresh(all: false);
            },
            icon: const Icon(Icons.arrow_forward),
          ),
        ),
        textInputAction: TextInputAction.search,
        onSubmitted: (s) {
          query = s.trim();
          refresh(all: false);
        },
      ),
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(
            width: MediaQuery.sizeOf(c).width.clamp(250, 370) - 120,
            child: DropdownButton<String>(
              isExpanded: true,
              value: filter,
              underline: const SizedBox.shrink(),
              items: [
                for (final s in {
                  '',
                  'undated',
                  'IN_PROGRESS',
                  returned,
                  'SCHEDULED',
                  filter,
                  ...tasks.where((v) => !v.cancelled).map((v) => v.status),
                })
                  DropdownMenuItem(
                    value: s,
                    child: Text(
                      s == ''
                          ? 'All statuses'
                          : s == 'undated'
                          ? 'Unscheduled'
                          : pretty(s),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (s) {
                filter = s!;
                day = null;
                refresh(all: false);
              },
            ),
          ),
          TextButton(onPressed: reset, child: const Text('Reset')),
        ],
      ),
      if (chosen.isEmpty && !loading)
        panel([
          heading('No matching visits'),
          TextButton(onPressed: reset, child: const Text('Show this week')),
        ]),
      for (final v in chosen) card(v),
    ];
  }

  List<Widget> drafts() {
    final list = repo.drafts.values.map((j) => Draft(j)).toList();
    return [
      heading('Drafts', 26),
      gap,
      if (list.isEmpty) panel([const Text('No drafts on this device.')]),
      for (final d in list)
        panel([
          Align(alignment: Alignment.centerLeft, child: tag(d.label)),
          gap,
          heading(
            repo.visits['${d.task}']?['request_number'] ?? 'Visit ${d.task}',
          ),
          Text(repo.deviceName(d)),
          Text(
            'Equipment ${d.equipment} · ${d.id == null ? "New report" : "Report ${d.id}"}',
          ),
          Text('Saved ${stamp(d.j['saved'])}'),
          Text('Last confirmed ${stamp(d.j['synced'] ?? d.j['stamp'])}'),
          if (d.j['error'] != null) Text(d.j['error']),
          gap,
          TextButton(
            onPressed: () => open(Editor(repo, d)),
            child: Text(d.frozen ? 'Review & retry' : 'Open draft'),
          ),
        ]),
    ];
  }

  List<Widget> profile() => [
    heading('Profile', 26),
    gap,
    panel([
      heading(widget.name),
      const Text('Field engineer'),
      gap,
      Text(demo ? 'Demo · independent from web demo' : repo.api.url),
      gap,
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Work offline'),
        value: repo.offline,
        onChanged: (v) async {
          repo.state['offline'] = v;
          await repo.store();
          if (mounted) refresh();
        },
      ),
      const Text(
        'Open visits before going offline. Start visits and transfer documents online. Retry pending work from Drafts after reconnecting.',
      ),
      gap,
      OutlinedButton(
        onPressed: () async {
          if (await confirm(
            context,
            'Sign out?',
            'Drafts stay encrypted for this account. Pending actions pause.',
            'Sign out',
          )) {
            widget.logout(false);
          }
        },
        child: const Text('Sign out'),
      ),
      if (demo)
        TextButton(
          onPressed: () async {
            if (await confirm(
              context,
              'Reset demo?',
              'Erase both fictional accounts’ local work.',
              'Reset demo',
            )) {
              widget.logout(true);
            }
          },
          child: const Text('Reset demo'),
        ),
    ]),
  ];
  @override
  Widget build(BuildContext c) {
    final past = tasks.where(
      (v) =>
          v.cancelled ||
          !v.assigned(repo.owner) ||
          v.status == 'CERTIFICATE_ISSUED' ||
          v.day != null && v.day!.compareTo(date(today)) < 0,
    );
    return Scaffold(
      appBar: bar('MedCalibrate', [
        IconButton(
          tooltip: 'Refresh',
          onPressed: loading ? null : () => refresh(),
          icon: const Icon(Icons.refresh),
        ),
      ]),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 740),
            child: ListView(
              key: PageStorageKey(index),
              padding: pad,
              children: [
                if (loading) const LinearProgressIndicator(),
                if (repo.offline || error != null) ...[
                  Text(
                    error ?? 'Offline · device data only',
                    style: const TextStyle(
                      color: green,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  gap,
                ],
                ...switch (index) {
                  0 => planner(c),
                  1 => drafts(),
                  2 => [
                    heading('History', 26),
                    gap,
                    if (past.isEmpty) const Text('No previous visits.'),
                    for (final v in past) card(v),
                  ],
                  _ => profile(),
                },
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (i) => setState(() => index = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.calendar_today_outlined),
            label: 'My tasks',
          ),
          NavigationDestination(icon: Icon(Icons.edit_note), label: 'Drafts'),
          NavigationDestination(icon: Icon(Icons.history), label: 'History'),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}
