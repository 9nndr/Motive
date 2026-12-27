// Settings on a desk: its own window over the app, with the sections down the side and the page
// beside them. The phone keeps its drawer; this is what a wide window gets instead.
import 'package:flutter/material.dart';

import 'am_home.dart' show AboutPage;
import 'am_ui.dart';
import 'core/project_store.dart';
import 'motive_settings.dart';

const _ink = Color(0xff1e2239);
const _line = Color(0xffe6e8f0);
const _rail = Color(0xfff6f7fb);
const _accent = Color(0xff0f9d63);
const _muted = Color(0xff6b7086);

/// One section of the settings window.
class _Section {
  const _Section(this.label, this.icon, this.note, this.page);

  final String label;
  final IconData icon;

  /// A line under the section's title saying what it is for.
  final String note;

  /// The page itself, given the store once it is open.
  final Widget Function(DiskProjectStore store, VoidCallback onRestored) page;
}

final _sections = <_Section>[
  _Section(
    'التخزين',
    Icons.sd_storage_outlined,
    'المساحة التي تشغلها مشاريعك على هذا الجهاز.',
    (store, _) => StoragePage(store: store),
  ),
  _Section(
    'النسخ الاحتياطي والاستعادة',
    Icons.inventory_2_outlined,
    'احتفظ بنسخة من كل مشاريعك في ملف واحد، أو استعدها.',
    (store, onRestored) => BackupPage(store: store, onRestored: onRestored),
  ),
  _Section(
    'الخطوط',
    Icons.text_fields_outlined,
    'الخطوط التي تستطيع طبقات النص استخدامها.',
    (_, _) => const FontsPage(),
  ),
  _Section(
    'إحصاءات الاستخدام',
    Icons.insights_outlined,
    'كم مشروعاً فتحت، وكم وقتاً قضيت في التحرير.',
    (store, _) => UsageStatsPage(store: store),
  ),
  _Section(
    'سجل الأخطاء',
    Icons.bug_report_outlined,
    'ما سجّله Motive حين تعثّر شيء، لترسله إن احتجت.',
    (_, _) => const ErrorLogPage(),
  ),
  _Section(
    'التحقق من التحديثات',
    Icons.system_update_outlined,
    'الإصدار الحالي، وأحدث إصدار منشور، وتنزيله.',
    (_, _) => const UpdatePage(),
  ),
  _Section(
    'الترخيص',
    Icons.verified_user_outlined,
    'شروط استخدام هذا التطبيق وملكيته.',
    (_, _) => const LicencePage(),
  ),
  _Section(
    'حول',
    Icons.info_outline,
    'الإصدار والجهاز والنظام.',
    (_, _) => const AboutPage(embedded: true),
  ),
];

/// Opens the settings window over [context]. [store] is the same store the app already has.
Future<void> showDeskSettings(
  BuildContext context, {
  required Future<ProjectStore> store,
  required VoidCallback onRestored,
}) => showDialog<void>(
  context: context,
  barrierColor: const Color(0x66101426),
  builder: (_) => _DeskSettings(store: store, onRestored: onRestored),
);

class _DeskSettings extends StatefulWidget {
  const _DeskSettings({required this.store, required this.onRestored});

  final Future<ProjectStore> store;
  final VoidCallback onRestored;

  @override
  State<_DeskSettings> createState() => _DeskSettingsState();
}

class _DeskSettingsState extends State<_DeskSettings> {
  var _section = 0;

  /// Where the window has been dragged to from the middle of the screen.
  var _offset = Offset.zero;

  @override
  void initState() {
    super.initState();
    // The pages inside know not to draw their own page frame.
    deskEmbedded.value = true;
  }

  @override
  void dispose() {
    deskEmbedded.value = false;
    super.dispose();
  }

  Widget _railItem(int i) {
    final s = _sections[i];
    final on = i == _section;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: Material(
        color: on ? Colors.white : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        elevation: on ? 1 : 0,
        shadowColor: const Color(0x14101426),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => setState(() => _section = i),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: Row(
              children: [
                Icon(s.icon, size: 19, color: on ? _accent : _muted),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    s.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: on ? FontWeight.w700 : FontWeight.w400,
                      color: on ? _ink : const Color(0xff3a3f57),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = _sections[_section];
    return Center(
      child: Transform.translate(
        offset: _offset,
        child: Material(
          color: Colors.transparent,
          child: Container(
            width: 960,
            height: 660,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x33101426),
                  blurRadius: 40,
                  offset: Offset(0, 16),
                ),
              ],
            ),
            child: Column(
              children: [
                // Its own title bar: drag it by the bar, close it from the corner.
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanUpdate: (d) => setState(() => _offset += d.delta),
                  child: Container(
                    height: 54,
                    color: _ink,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      children: [
                        const SizedBox(width: 10),
                        const Icon(
                          Icons.settings_outlined,
                          size: 18,
                          color: Colors.white70,
                        ),
                        const SizedBox(width: 10),
                        const Text(
                          'الإعدادات',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'إغلاق',
                          onPressed: () => Navigator.of(context).maybePop(),
                          icon: const Icon(Icons.close, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: Row(
                    children: [
                      // Right-hand side in Arabic: the sections, on their own ground.
                      Container(
                        width: 268,
                        decoration: const BoxDecoration(
                          color: _rail,
                          border: Border(left: BorderSide(color: _line)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const SizedBox(height: 12),
                            for (var i = 0; i < _sections.length; i++)
                              _railItem(i),
                            const Spacer(),
                            Padding(
                              padding: const EdgeInsets.all(16),
                              child: Text(
                                'Motive ${appVersion}',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: _muted,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(28, 22, 28, 16),
                              child: Row(
                                children: [
                                  Container(
                                    width: 42,
                                    height: 42,
                                    decoration: BoxDecoration(
                                      color: const Color(0xffe9f8f1),
                                      borderRadius: BorderRadius.circular(11),
                                    ),
                                    child: Icon(s.icon, size: 21, color: _accent),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          s.label,
                                          style: const TextStyle(
                                            fontSize: 19,
                                            fontWeight: FontWeight.w700,
                                            color: _ink,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          s.note,
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            color: _muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Divider(height: 1, color: _line),
                            Expanded(
                              child: FutureBuilder<ProjectStore>(
                                future: widget.store,
                                builder: (context, snap) {
                                  final store = snap.data;
                                  if (store is! DiskProjectStore) {
                                    return const Center(
                                      child: CircularProgressIndicator(),
                                    );
                                  }
                                  return s.page(store, widget.onRestored);
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
