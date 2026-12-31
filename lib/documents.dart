import 'package:material_ui/material_ui.dart';
import 'package:file_picker/file_picker.dart';

import 'model.dart';
import 'api.dart';
import 'repository.dart';
import 'common.dart';

class Documents extends StatefulWidget {
  final Repository repo;
  final int id;
  const Documents(this.repo, this.id, {super.key});
  @override
  State<Documents> createState() => _DocumentsState();
}

class _DocumentsState extends State<Documents> {
  Repository get repo => widget.repo;
  String get path => 'equipment/${widget.id}';
  final title = TextEditingController();
  String type = 'manual', message = '';
  PlatformFile? file;
  bool busy = false;
  List<Json> docs = [], past = [];
  @override
  void initState() {
    super.initState();
    run(load);
  }

  @override
  void dispose() {
    title.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() fn) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = '';
    });
    try {
      await fn();
    } catch (e) {
      message = e is Fault ? '$e' : 'Transfer interrupted. Refresh and retry.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> load() async {
    if (demo) {
      past = rows(repo.sim!.state['reports'].values.toList())
          .where((a) => a['equipment_id'] == widget.id)
          .toList();
      message = 'Demo · file transfers require live access.';
      return;
    }
    repo.online();
    docs = rows((await repo.api.call('$path/documents'))['data']);
    past = rows((await repo.api.get('$path/calibration-history'))['reports']);
  }

  Future<void> upload() async {
    final f = file!, name = title.text.trim();
    final size = await f.length() ?? 0;
    if (name.isEmpty || name.runes.length > 255 || !validFile(f.name, size)) {
      throw Fault(
        0,
        'Use a title up to 255 characters and a supported file up to 5 MB.',
      );
    }
    repo.online();
    final latest = rows((await repo.api.call('$path/documents'))['data']);
    docs = latest;
    if (latest.any(
      (a) =>
          a['original_name'] == f.name &&
          a['file_size'] == size &&
          a['title'] == name,
    )) {
      message =
          'A matching document is listed. Check it before uploading again.';
      return;
    }
    final bytes = await f.readAsBytes();
    repo.online();
    try {
      await repo.api.call(
        '$path/documents',
        filename: f.name,
        bytes: bytes,
        body: {'title': name, 'document_type': type},
      );
      file = null;
      if (mounted) title.clear();
      message = 'Upload confirmed.';
    } finally {
      await load();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: bar('Equipment files', [
      IconButton(
        tooltip: 'Reload',
        onPressed: busy ? null : () => run(load),
        icon: const Icon(Icons.refresh),
      ),
    ]),
    body: SafeArea(
      child: ListView(
        padding: pad,
        children: [
          if (busy) const LinearProgressIndicator(),
          if (message.isNotEmpty) Text(message),
          gap,
          if (!demo)
            panel([
              heading('Upload document'),
              gap,
              TextField(
                controller: title,
                enabled: !busy,
                decoration: const InputDecoration(labelText: 'Title'),
              ),
              DropdownButton<String>(
                value: type,
                items: [
                  for (final t in [
                    'manual',
                    'certificate',
                    'calibration_report',
                    'other',
                  ])
                    DropdownMenuItem(value: t, child: Text(pretty(t))),
                ],
                onChanged: busy ? null : (v) => setState(() => type = v!),
              ),
              const Text('PDF, JPG, PNG, DOC or DOCX · 5 MB max'),
              TextButton(
                onPressed: busy
                    ? null
                    : () => run(() async {
                        final selected = await FilePicker.pickFile(
                          type: FileType.custom,
                          allowedExtensions: extensions,
                        );
                        if (selected != null) file = selected;
                      }),
                child: Text(file?.name ?? 'Select file'),
              ),
              if (file != null) ...[
                TextButton(
                  onPressed: busy ? null : () => setState(() => file = null),
                  child: const Text('Remove selection'),
                ),
                FilledButton(
                  onPressed: busy ? null : () => run(upload),
                  child: const Text('Upload'),
                ),
              ],
            ]),
          for (final a in docs)
            ListTile(
              title: Text(a['title']),
              subtitle: Text(a['original_name']),
              trailing: const Icon(Icons.download),
              onTap: busy
                  ? null
                  : () => run(() async {
                      repo.online();
                      final response = await repo.api.call(
                        "equipment-documents/${a['id']}/download",
                        binary: true,
                      );
                      repo.check();
                      final result = await FilePicker.saveFile(
                        fileName: a['original_name'],
                        bytes: response['data'],
                      );
                      message = result == null
                          ? 'Download cancelled'
                          : 'File saved.';
                    }),
            ),
          heading('Calibration history'),
          gap,
          if (past.isEmpty && !busy) const Text('No reports available.'),
          for (final report in past)
            panel([
              heading(
                "Report ${report['id']} · ${pretty(report['status'])}",
                16,
              ),
              history(report),
            ]),
        ],
      ),
    ),
  );
}
