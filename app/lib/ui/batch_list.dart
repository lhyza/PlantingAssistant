import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../core/util.dart';
import '../data/models.dart';
import '../data/repo.dart';
import 'app_state.dart';
import 'batch_detail.dart';
import 'batch_edit.dart';
import 'common.dart';
import 'image_tile.dart';

class BatchListPage extends StatefulWidget {
  const BatchListPage({super.key});
  @override
  State<BatchListPage> createState() => _BatchListPageState();
}

class _BatchListPageState extends State<BatchListPage> {
  final Repo repo = Repo.instance;
  List<Crop> crops = [];
  List<Batch> batches = [];
  Map<String, StageSnapshot> snaps = {};
  Map<String, int> openReminders = {};
  Map<String, PotStats> stats = {};
  String cropId = '';
  String statusFilter = 'alive';

  @override
  void initState() {
    super.initState();
    refreshTick.addListener(_onTick);
    _load();
  }

  @override
  void dispose() {
    refreshTick.removeListener(_onTick);
    super.dispose();
  }

  void _onTick() => _load();

  Future<void> _load() async {
    final cs = await repo.cropsForBrowse();
    final all = await repo.batches();
    final map = <String, StageSnapshot>{};
    final rems = <String, int>{};
    final st = <String, PotStats>{};
    final today = todayStr();
    for (final b in all) {
      map[b.id] = await repo.snapshot(b);
      final list = await repo.reminders(batchId: b.id);
      // 「待办」只算今天到期 / 已逾期，未来的计划不占待办
      rems[b.id] = list
          .where(
            (r) => r.nextDueAt.isNotEmpty && r.nextDueAt.compareTo(today) <= 0,
          )
          .length;
      st[b.id] = await repo.potStats(b.id);
    }
    if (!mounted) return;
    setState(() {
      crops = cs;
      batches = all;
      snaps = map;
      openReminders = rems;
      stats = st;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scoped = batches
        .where((b) => cropId.isEmpty || b.crop == cropId)
        .toList();
    final aliveN = scoped.where((b) => (stats[b.id]?.alive ?? 0) > 0).length;
    final stuntedN = scoped
        .where(
          (b) =>
              (stats[b.id]?.alive ?? 0) == 0 && (stats[b.id]?.stunted ?? 0) > 0,
        )
        .length;
    final deadN = scoped.where((b) => stats[b.id]?.allDead == true).length;
    final shown = scoped.where((b) {
      final st = stats[b.id];
      return switch (statusFilter) {
        'alive' => (st?.alive ?? 0) > 0,
        'stunted' => (st?.alive ?? 0) == 0 && (st?.stunted ?? 0) > 0,
        'dead' => st?.allDead == true,
        _ => true,
      };
    }).toList();
    final groups = <String, List<Batch>>{};
    for (final b in shown) {
      groups.putIfAbsent(b.crop, () => []).add(b);
    }
    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        color: kRed,
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 90),
          children: [
            Row(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '批次',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text('按花架、窗台或区域管理', style: tSub),
                  ],
                ),
                const Spacer(),
                if (batches.length > 1)
                  IconButton(
                    tooltip: '合并批次',
                    onPressed: _mergeDialog,
                    icon: const Icon(Icons.merge_outlined),
                  ),
                FilledButton.icon(
                  onPressed: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const BatchEditPage()),
                    );
                    _load();
                  },
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('新建'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (crops.length > 1)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _chip('全部', '全部', cropId.isEmpty, () {
                      setState(() => cropId = '');
                    }),
                    ...crops.map(
                      (c) => _chip(c.name, c.id, cropId == c.id, () {
                        setState(() => cropId = c.id);
                      }, crop: c),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 6),
            if (stuntedN > 0 || deadN > 0) ...[
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _statusChip('全部', 'all', scoped.length),
                      _statusChip('成活', 'alive', aliveN),
                      if (stuntedN > 0) _statusChip('僵苗', 'stunted', stuntedN),
                      if (deadN > 0) _statusChip('阵亡', 'dead', deadN),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 2),
            ],
            if (groups.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 30),
                child: EmptyHint(
                  text: batches.isEmpty
                      ? '还没有批次。点「新建」建一个，比如「阳台花架 12 盆」'
                      : '没有符合条件的批次',
                ),
              ),
            for (final entry in groups.entries) ...[
              Builder(
                builder: (_) {
                  final cropBatches = batches
                      .where((b) => b.crop == entry.key)
                      .toList();
                  final sum = PotStats();
                  for (final b in cropBatches) {
                    final st = stats[b.id];
                    if (st == null) continue;
                    sum.alive += st.alive;
                    sum.stunted += st.stunted;
                    sum.dead += st.dead;
                    sum.total += st.total;
                  }
                  return SectionTitle(
                    _cropName(entry.key),
                    leading: CropIcon(
                      iconRef: _cropImage(entry.key),
                      emoji: _cropEmoji(entry.key),
                      size: 16,
                    ),
                    count: entry.value.length,
                    trailing: Text.rich(
                      TextSpan(
                        style: tTiny,
                        children: [
                          if (sum.alive > 0)
                            TextSpan(
                              text: '${sum.alive}盆',
                              style: const TextStyle(
                                color: kGreen,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          if (sum.alive > 0 &&
                              (sum.stunted > 0 || sum.dead > 0))
                            const TextSpan(text: ' '),
                          if (sum.stunted > 0)
                            TextSpan(
                              text: '僵${sum.stunted}',
                              style: const TextStyle(
                                color: kAmber,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          if (sum.stunted > 0 && sum.dead > 0)
                            const TextSpan(text: ' '),
                          if (sum.dead > 0)
                            TextSpan(
                              text: '阵亡${sum.dead}',
                              style: const TextStyle(
                                color: kRedDeep,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              ...entry.value.map((b) => _batchCard(b)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _chip(
    String label,
    String id,
    bool on,
    VoidCallback tap, {
    Crop? crop,
  }) {
    final style = TextStyle(
      fontSize: 13,
      fontWeight: on ? FontWeight.w700 : FontWeight.w500,
      color: on ? kRedDeep : kInk2,
    );
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: tap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          decoration: BoxDecoration(
            color: on ? kRedBg : Colors.white,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: on ? kRed : kLine, width: on ? 1.4 : 1),
          ),
          child: crop == null
              ? Text(label, style: style)
              : cropLabel(crop, size: 15, style: style),
        ),
      ),
    );
  }

  Widget _statusChip(String label, String id, int n) {
    final on = statusFilter == id;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: () => setState(() => statusFilter = id),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          decoration: BoxDecoration(
            color: on ? kRedBg : Colors.white,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: on ? kRed : kLine),
          ),
          child: Text(
            '$label $n',
            style: TextStyle(
              fontSize: 12,
              fontWeight: on ? FontWeight.w700 : FontWeight.w500,
              color: on ? kRedDeep : kInk2,
            ),
          ),
        ),
      ),
    );
  }

  String _cropImage(String id) {
    for (final c in crops) {
      if (c.id == id) return c.iconImage;
    }
    return '';
  }

  String _cropEmoji(String id) {
    for (final c in crops) {
      if (c.id == id) return c.emoji;
    }
    return '🌿';
  }

  String _cropName(String id) {
    for (final c in crops) {
      if (c.id == id) return c.name;
    }
    return '未分类';
  }

  String _unit(String id) {
    for (final c in crops) {
      if (c.id == id) return c.unit;
    }
    return '盆';
  }

  Widget _batchCard(Batch b) {
    final s = snaps[b.id];
    final stage = s?.stage;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => BatchDetailPage(batchId: b.id)),
          );
          _load();
        },
        child: Container(
          decoration: cardDeco(),
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: colorOf(b.color),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Flexible(
                          child: Text(
                            b.name,
                            style: tTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (b.status.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Text(
                            b.status,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: kInk3,
                            ),
                          ),
                        ],
                        if (b.location.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              b.location,
                              style: const TextStyle(
                                fontSize: 11,
                                color: kInk3,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_horiz, size: 20, color: kInk3),
                    onSelected: (v) async {
                      if (v == 'edit') {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => BatchEditPage(batchId: b.id),
                          ),
                        );
                        _load();
                      } else if (v == 'delete') {
                        final ok = await confirm(
                          context,
                          '删除批次？',
                          body: '批次下的记录和提醒会一起删除，无法撤销。',
                        );
                        if (ok) {
                          await repo.softDeleteBatch(b.id);
                          _load();
                        }
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('编辑批次')),
                      PopupMenuItem(value: 'delete', child: Text('删除批次')),
                    ],
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(left: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        Pill(
                          '${repo.plantedDays(b)}天',
                          bg: const Color(0xFFF5F3F0),
                          fg: kInk2,
                        ),
                        Pill(
                          '${b.potCount} ${_unit(b.crop)}',
                          bg: const Color(0xFFF5F3F0),
                          fg: kInk2,
                        ),
                        if (stage != null)
                          Pill(
                            '${stage.name}${s?.dayInStage ?? 0}/${stage.days}',
                            bg: kGreenBg,
                            fg: kGreen,
                          ),
                        if ((openReminders[b.id] ?? 0) > 0 &&
                            stats[b.id]?.allDead != true)
                          Pill(
                            '${openReminders[b.id]} 条待办',
                            bg: kAmberBg,
                            fg: kAmber,
                          ),
                        if ((stats[b.id]?.dead ?? 0) > 0)
                          Pill(
                            stats[b.id]!.deathText,
                            bg: kRedBg,
                            fg: kRedDeep,
                          ),
                        if ((stats[b.id]?.stunted ?? 0) > 0)
                          Pill(
                            stats[b.id]!.stuntedText,
                            bg: kAmberBg,
                            fg: kAmber,
                          ),
                        if (stats[b.id]?.allDead == true)
                          const Pill('进度停止', bg: kRedBg, fg: kRedDeep)
                        else if (stats[b.id]?.allGone == true)
                          const Pill('进度暂停', bg: kAmberBg, fg: kAmber),
                      ],
                    ),
                    if (b.notes.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        b.notes,
                        style: tSub,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _mergeDialog() async {
    var target = batches.first.id;
    final picked = <String>{};
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx2, setSheet) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx2).viewInsets.bottom,
          ),
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '合并批次',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text('把几个批次并成一个：苗数相加，记录和提醒都会转过去。', style: tSub),
                const SizedBox(height: 12),
                const Text(
                  '合并到',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: kInk2,
                  ),
                ),
                const SizedBox(height: 6),
                ...batches.map(
                  (b) => RadioListTile<String>(
                    value: b.id,
                    groupValue: target,
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    activeColor: kRed,
                    title: Text(b.name, style: tBody),
                    onChanged: (v) => setSheet(() => target = v!),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  '要合并进来的批次',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: kInk2,
                  ),
                ),
                const SizedBox(height: 6),
                ...batches
                    .where((b) => b.id != target)
                    .map(
                      (b) => CheckboxListTile(
                        value: picked.contains(b.id),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        activeColor: kRed,
                        title: Text(b.name, style: tBody),
                        subtitle: Text(
                          '${b.potCount} ${_unit(b.crop)}',
                          style: tTiny,
                        ),
                        onChanged: (v) => setSheet(
                          () => v == true
                              ? picked.add(b.id)
                              : picked.remove(b.id),
                        ),
                      ),
                    ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: picked.isEmpty
                        ? null
                        : () async {
                            Navigator.pop(ctx2);
                            await repo.mergeBatches(picked.toList(), target);
                            bump();
                            _load();
                            if (mounted)
                              toast(context, '已合并 ${picked.length} 个批次');
                          },
                    child: const Text('确认合并'),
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
