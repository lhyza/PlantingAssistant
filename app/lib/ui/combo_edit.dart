import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../core/util.dart';
import '../data/models.dart';
import '../data/repo.dart';
import 'common.dart';

/// 复配组合：把同一库里的几种物料存成一组，记一笔时一键带入。
class ComboEditPage extends StatefulWidget {
  const ComboEditPage({super.key, this.comboId, required this.kind});

  final String? comboId;
  final String kind;

  @override
  State<ComboEditPage> createState() => _ComboEditPageState();
}

class _ComboEditPageState extends State<ComboEditPage> {
  final Repo repo = Repo.instance;
  final TextEditingController _name = TextEditingController();
  final Set<String> _picked = {};
  List<Supply> supplies = [];
  SupplyCombo? origin;
  bool loading = true;
  bool _leaving = false;

  bool get isNew => widget.comboId == null;
  bool get isFer => widget.kind == 'fertilizer';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final list = await repo.materials(widget.kind);
    SupplyCombo? c;
    if (!isNew) {
      final all = await repo.combos(widget.kind);
      for (final x in all) {
        if (x.id == widget.comboId) c = x;
      }
    }
    if (!mounted) return;
    setState(() {
      supplies = list;
      origin = c;
      if (c != null) {
        _name.text = c.name;
        _picked
          ..clear()
          ..addAll(c.items.where((id) => list.any((s) => s.id == id)));
      }
      loading = false;
    });
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      toast(context, '给这组复配起个名字');
      return;
    }
    if (_picked.length < 2) {
      toast(context, '至少选 2 种物料');
      return;
    }
    final old = origin;
    final c = SupplyCombo(
      id: old?.id ?? newId('combo'),
      kind: widget.kind,
      name: name,
      items: _picked.toList(),
      sortOrder: old?.sortOrder ?? 0,
      rev: old?.rev ?? 1,
      createdAt: old?.createdAt ?? '',
    );
    await repo.saveCombo(c);
    if (!mounted) return;
    _leaving = true;
    Navigator.pop(context, c);
  }

  Future<void> _delete() async {
    final ok = await confirm(
      context,
      '删除这个复配组合？',
      body: '只删组合，物料本身还在库里。',
      ok: '删除',
      danger: true,
    );
    if (!ok) return;
    await repo.deleteCombo(widget.comboId!);
    if (!mounted) return;
    _leaving = true;
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _leaving || isNew || _name.text.trim().isEmpty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final ok = await confirm(
          context,
          '还没保存，退出吗？',
          body: '这组复配的修改会丢掉。',
          ok: '退出',
          danger: false,
        );
        if (ok && mounted) {
          _leaving = true;
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(isNew ? '新建复配组合' : '编辑复配组合'),
          actions: [
            if (!isNew)
              IconButton(
                tooltip: '删除',
                onPressed: _delete,
                icon: const Icon(Icons.delete_outline, size: 20),
              ),
            TextButton(onPressed: _save, child: const Text('保存')),
          ],
        ),
        body: loading
            ? const Center(child: CircularProgressIndicator(color: kRed))
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
                children: [
                  Container(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                    decoration: cardDeco(),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const FormLabel('组合名称'),
                        TextField(
                          controller: _name,
                          decoration: InputDecoration(
                            hintText: isFer ? '比如：开花肥三件套' : '比如：白粉病套餐',
                            border: InputBorder.none,
                            isDense: true,
                          ),
                          style: tBody,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '选择物料（至少 2 种，只能选${isFer ? '肥料' : '药品'}库里的）',
                    style: tSub,
                  ),
                  const SizedBox(height: 8),
                  if (supplies.isEmpty)
                    EmptyHint(text: isFer ? '肥料库还是空的' : '药品库还是空的')
                  else
                    for (final m in supplies)
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: cardDeco(),
                        child: CheckboxListTile(
                          value: _picked.contains(m.id),
                          activeColor: kGreen,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                          ),
                          title: Text(m.name, style: tBody),
                          subtitle: Text(
                            [
                              if (m.ratio.isNotEmpty) '兑水 ${m.ratio}',
                              m.methodsText,
                            ].join(' · '),
                            style: tTiny,
                          ),
                          onChanged: (v) => setState(() {
                            if (v == true) {
                              _picked.add(m.id);
                            } else {
                              _picked.remove(m.id);
                            }
                          }),
                        ),
                      ),
                  const SizedBox(height: 6),
                  Text('已选 ${_picked.length} 种', style: tTiny),
                ],
              ),
      ),
    );
  }
}
