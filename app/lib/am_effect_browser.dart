// AM's effect browser (effect_browser_activity.xml): the categories, then the effects in one;
// search looks through every name. It pops the picked effect.
import 'package:flutter/material.dart';

import 'am_editor_bars.dart';
import 'am_ui.dart';

/// AM's categories in its order (`gLa.JS`), by the `category` its effects name; the rest go
/// under Other.
const _categories = [
  ('color', 'Color & Light'),
  ('drawing', 'Drawing & Edge'),
  ('blur', 'Blur'),
  ('distort', 'Distortion/Warp'),
  ('procedural', 'Procedural'),
  ('3d', '3D'),
  ('transform', 'Move/Transform'),
  ('repeat', 'Repeat'),
  ('matte', 'Matte/Mask/Key'),
  ('opacity', 'Opacity/Visibility'),
  ('text', 'Text'),
];

/// [effects] is `Viewer.effects`; only those with `browse` are offered.
Future<Map<String, dynamic>?> showEffectBrowser(
  BuildContext context,
  List<Map<String, dynamic>> effects,
) => Navigator.of(
  context,
).push(MaterialPageRoute(builder: (_) => _EffectBrowser(effects)));

class _EffectBrowser extends StatefulWidget {
  const _EffectBrowser(this.effects);
  final List<Map<String, dynamic>> effects;

  @override
  State<_EffectBrowser> createState() => _EffectBrowserState();
}

class _EffectBrowserState extends State<_EffectBrowser> {
  /// The open category's label, or null for the list of categories.
  String? _category;

  /// The search text while searching.
  String? _query;

  late final _offered = [
    for (final e in widget.effects)
      if (e['browse'] == true) e,
  ];

  List<Map<String, dynamic>> _in(String label) {
    final known = {for (final (id, _) in _categories) id};
    final id = [
      for (final (id, l) in _categories)
        if (l == label) id,
    ].firstOrNull;
    return [
      for (final e in _offered)
        if (id == null ? !known.contains(e['category']) : e['category'] == id)
          e,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final query = _query?.trim().toLowerCase();
    final category = _category;
    const text = TextStyle(fontSize: 15, color: AmColors.w1);
    Widget effect(Map<String, dynamic> e) => ListTile(
      title: Text(e['name'] as String, style: text),
      onTap: () => Navigator.of(context).pop(e),
    );
    return Scaffold(
      backgroundColor: AmColors.a10,
      body: SafeArea(
        child: Column(
          children: [
            SizedBox(
              height: 56,
              child: Row(
                children: [
                  AmIconButton(
                    icon: category == null && _query == null
                        ? 'ic_close_black_24dp'
                        : 'ac_ic_back',
                    tooltip: category == null && _query == null
                        ? 'Close'
                        : 'Back',
                    width: 56,
                    color: AmColors.w1,
                    onPressed: () => category == null && _query == null
                        ? Navigator.of(context).pop()
                        : setState(() {
                            _query = null;
                            _category = null;
                          }),
                  ),
                  Expanded(
                    child: _query != null
                        ? TextField(
                            autofocus: true,
                            style: text,
                            decoration: const InputDecoration(
                              hintText: 'Search effects',
                              border: InputBorder.none,
                            ),
                            onChanged: (v) => setState(() => _query = v),
                          )
                        : Text(
                            category ?? 'Effect Browser',
                            style: const TextStyle(
                              fontSize: 18,
                              color: AmColors.w1,
                            ),
                          ),
                  ),
                  if (_query == null)
                    AmIconButton(
                      icon: 'ic_search_white_24dp',
                      tooltip: 'Search',
                      width: 56,
                      color: AmColors.w1,
                      onPressed: () => setState(() => _query = ''),
                    ),
                ],
              ),
            ),
            const Divider(height: 1, color: AmColors.s9),
            Expanded(
              child: ListView(
                children: [
                  if (query != null)
                    for (final e in _offered)
                      if ((e['name'] as String).toLowerCase().contains(query))
                        effect(e),
                  if (query == null && category != null)
                    for (final e in _in(category)) effect(e),
                  if (query == null && category == null)
                    for (final label in [
                      for (final (_, l) in _categories) l,
                      'Other',
                    ])
                      if (_in(label) case final list when list.isNotEmpty)
                        ListTile(
                          title: Text(label, style: text),
                          trailing: Text(
                            '${list.length}',
                            style: const TextStyle(color: AmColors.s1),
                          ),
                          onTap: () => setState(() => _category = label),
                        ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
