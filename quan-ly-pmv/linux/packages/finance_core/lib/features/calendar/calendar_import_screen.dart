import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/widgets.dart';
import '../../app/providers.dart';
import '../../app/theme.dart';
import 'calendar_providers.dart';
import 'google_import.dart';

/// One-time copy from Google. Google data is only read, never changed.
class CalendarImportScreen extends ConsumerStatefulWidget {
  const CalendarImportScreen({super.key});
  @override
  ConsumerState<CalendarImportScreen> createState() =>
      _CalendarImportScreenState();
}

class _CalendarImportScreenState extends ConsumerState<CalendarImportScreen> {
  List<Map<String, dynamic>>? calendars;
  Set<int> selected = {};
  GoogleImportPlan? plan;
  bool busy = false, done = false;
  String? error;

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => error = userError(context, e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _load() => _run(() async {
    final native = ref.read(calendarNativeProvider);
    if (!await native.requestPermission()) {
      throw const FormatException(
        'Cần quyền đọc lịch để lấy sự kiện cũ. Hãy cấp quyền rồi thử lại.',
      );
    }
    final list = await native.calendars();
    final ids = await native.selectedIds();
    if (mounted) {
      setState(() {
        calendars = list;
        selected = ids.toSet();
      });
    }
  });

  Future<void> _preview() => _run(() async {
    final workspace = await ref.read(workspaceProvider.future);
    if (workspace == null) throw const FormatException('Please sign in again');
    // Existing or deleted cloud events must be known before anything is added.
    await workspace.sync.sync();
    if (workspace.sync.error != null) {
      throw const FormatException(
        'Cần đồng bộ thành công trước khi nhập. Kiểm tra mạng rồi thử lại.',
      );
    }
    final native = ref.read(calendarNativeProvider);
    final ids = selected.toList(), now = DateTime.now();
    final rows = await native.events(ids);
    final instances = [
      for (var year = -1; year < 2; year++)
        ...await native.instances(
          ids,
          DateTime(now.year + year, now.month, now.day),
          DateTime(now.year + year + 1, now.month, now.day),
        ),
    ];
    final next = await planGoogleImport(workspace.repository, rows, instances);
    if (mounted) setState(() => plan = next);
  });

  Future<void> _save() => _run(() async {
    final workspace = await ref.read(workspaceProvider.future);
    if (workspace == null) throw const FormatException('Please sign in again');
    await saveGoogleImport(workspace.repository, plan!);
    unawaited(workspace.sync.sync());
    if (mounted) setState(() => done = true);
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors, p = plan;
    return Scaffold(
      appBar: AppBar(title: const Text('Nhập từ Google')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          const Text(
            'Chép sự kiện cũ sang lịch PMV. Lịch trên Google vẫn giữ nguyên. Nhập lại sẽ không tạo trùng.',
          ),
          const SizedBox(height: 16),
          if (error != null) ...[
            Text(error!, style: TextStyle(color: colors.expense)),
            const SizedBox(height: 12),
          ],
          if (busy) const LinearProgressIndicator(),
          if (calendars == null)
            FilledButton(
              onPressed: busy ? null : _load,
              child: const Text('Chọn lịch Google'),
            )
          else if (p == null) ...[
            if (calendars!.isEmpty)
              const Text('Không tìm thấy lịch Google nào trên máy.'),
            for (final c in calendars!)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${c['name']}'),
                secondary: Icon(
                  Icons.circle,
                  size: 14,
                  color: Color((c['color'] as int) | 0xFF000000),
                ),
                value: selected.contains(c['id']),
                onChanged: busy
                    ? null
                    : (v) => setState(
                        () => v!
                            ? selected.add(c['id'] as int)
                            : selected.remove(c['id']),
                      ),
              ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: busy || selected.isEmpty ? null : _preview,
              child: const Text('Xem trước'),
            ),
          ] else ...[
            Text(
              done
                  ? 'Đã thêm ${p.events.length} sự kiện.'
                  : 'Sẽ thêm ${p.events.length} sự kiện.',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (p.alreadyImported > 0)
              Text('Bỏ qua ${p.alreadyImported} sự kiện đã nhập trước đây.'),
            if (p.expanded.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text(
                'PMV không có kiểu lặp của các sự kiện sau, nên chép thành từng sự kiện riêng, từ 1 năm trước đến 2 năm tới:',
              ),
              for (final t in p.expanded) Text('• $t'),
            ],
            if (p.failed.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                'Không đọc được, cần tự tạo lại:',
                style: TextStyle(color: colors.expense),
              ),
              for (final t in p.failed) Text('• $t'),
            ],
            const SizedBox(height: 16),
            if (!done)
              FilledButton(
                onPressed: busy || p.events.isEmpty ? null : _save,
                child: const Text('Nhập'),
              ),
          ],
        ],
      ),
    );
  }
}
