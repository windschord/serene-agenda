import 'package:material_ui/material_ui.dart';

import '../state/serene_agenda_controller.dart';
import '../theme/serene_agenda_theme.dart';
import 'progress_pie.dart';
import 'serene_brand_icon.dart';

// REQ-0001, REQ-0036: GTD階層構造と階層タグ継承・独自ブランドアイコン表示
/// Sidebar showing Smart Lists, Areas, and Projects with ProgressPie.
class SereneAgendaSidebar extends StatelessWidget {
  final SereneAgendaController controller;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenQuickFind;

  const SereneAgendaSidebar({
    super.key,
    required this.controller,
    required this.onOpenSettings,
    required this.onOpenQuickFind,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? SereneAgendaColors.darkSidebar : SereneAgendaColors.lightSidebar;
    final border = isDark ? SereneAgendaColors.darkBorder : SereneAgendaColors.lightBorder;
    final c = controller;

    final areas = c.areas;
    final activeProjects = c.activeProjects;
    final orphanProjects = activeProjects.where((p) => p.areaId == null).toList();

    return Container(
      width: 248,
      decoration: BoxDecoration(
        color: bg,
        border: Border(right: BorderSide(color: border)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Row(
              children: [
                const SereneBrandIcon(size: 24),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Serene Agenda',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: -0.3),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  icon: const Icon(Icons.search, size: 18),
                  tooltip: 'クイック検索 (Ctrl/Cmd + K)',
                  visualDensity: VisualDensity.compact,
                  onPressed: onOpenQuickFind,
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              children: [
                _SidebarTile(
                  icon: Icons.inbox_rounded,
                  iconColor: SereneAgendaColors.inboxBlue,
                  label: 'Inbox',
                  badge: c.inboxCount > 0 ? '${c.inboxCount}' : null,
                  selected: c.nav == const SereneAgendaNavTarget.inbox(),
                  onTap: () => c.navigate(const SereneAgendaNavTarget.inbox()),
                ),
                const SizedBox(height: 6),
                _SidebarTile(
                  icon: Icons.star_rounded,
                  iconColor: SereneAgendaColors.todayGold,
                  label: 'Today',
                  badge: c.todayCount > 0 ? '${c.todayCount}' : null,
                  badgeAlert: c.overdueCount > 0,
                  selected: c.nav == const SereneAgendaNavTarget.today(),
                  onTap: () => c.navigate(const SereneAgendaNavTarget.today()),
                ),
                _SidebarTile(
                  icon: Icons.calendar_month_rounded,
                  iconColor: SereneAgendaColors.upcomingRed,
                  label: 'Upcoming',
                  selected: c.nav == const SereneAgendaNavTarget.upcoming(),
                  onTap: () => c.navigate(const SereneAgendaNavTarget.upcoming()),
                ),
                _SidebarTile(
                  icon: Icons.layers_rounded,
                  iconColor: SereneAgendaColors.anytimeTeal,
                  label: 'Anytime',
                  selected: c.nav == const SereneAgendaNavTarget.anytime(),
                  onTap: () => c.navigate(const SereneAgendaNavTarget.anytime()),
                ),
                _SidebarTile(
                  icon: Icons.inventory_2_outlined,
                  iconColor: SereneAgendaColors.somedayTan,
                  label: 'Someday',
                  selected: c.nav == const SereneAgendaNavTarget.someday(),
                  onTap: () => c.navigate(const SereneAgendaNavTarget.someday()),
                ),
                const SizedBox(height: 8),
                _SidebarTile(
                  icon: Icons.menu_book_rounded,
                  iconColor: SereneAgendaColors.logbookGreen,
                  label: 'Logbook',
                  selected: c.nav == const SereneAgendaNavTarget.logbook(),
                  onTap: () => c.navigate(const SereneAgendaNavTarget.logbook()),
                ),
                _SidebarTile(
                  icon: Icons.repeat_rounded,
                  iconColor: SereneAgendaColors.repeatingIndigo,
                  label: '定期',
                  selected: c.nav == const SereneAgendaNavTarget.repeating(),
                  onTap: () => c.navigate(const SereneAgendaNavTarget.repeating()),
                ),
                _SidebarTile(
                  icon: Icons.delete_outline_rounded,
                  iconColor: SereneAgendaColors.trashGray,
                  label: 'ゴミ箱',
                  selected: c.nav == const SereneAgendaNavTarget.trash(),
                  onTap: () => c.navigate(const SereneAgendaNavTarget.trash()),
                ),
                if (orphanProjects.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  for (final p in orphanProjects)
                    _SidebarProjectTile(
                      title: p.title,
                      progress: p.progress.ratio,
                      selected: c.nav == SereneAgendaNavTarget.project(p.id),
                      onTap: () => c.navigate(SereneAgendaNavTarget.project(p.id)),
                    ),
                ],
                const SizedBox(height: 12),
                for (final area in areas) ...[
                  _SidebarAreaHeader(
                    title: area.title,
                    collapsed: c.isAreaCollapsed(area.id),
                    selected: c.nav == SereneAgendaNavTarget.area(area.id),
                    onTap: () => c.navigate(SereneAgendaNavTarget.area(area.id)),
                    onToggleCollapse: () => c.toggleAreaCollapsed(area.id),
                  ),
                  if (!c.isAreaCollapsed(area.id))
                    for (final p in activeProjects.where((pr) => pr.areaId == area.id))
                      Padding(
                        padding: const EdgeInsets.only(left: 12),
                        child: _SidebarProjectTile(
                          title: p.title,
                          progress: p.progress.ratio,
                          selected: c.nav == SereneAgendaNavTarget.project(p.id),
                          onTap: () => c.navigate(SereneAgendaNavTarget.project(p.id)),
                        ),
                      ),
                  const SizedBox(height: 4),
                ],
              ],
            ),
          ),
          Divider(height: 1, color: border),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Row(
              children: [
                PopupMenuButton<String>(
                  tooltip: '新規作成',
                  onSelected: (val) => _promptCreateList(context, val == 'area'),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.add, size: 17),
                        SizedBox(width: 4),
                        Text('新規リスト', style: TextStyle(fontSize: 12.5)),
                      ],
                    ),
                  ),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'project', child: Text('新しいプロジェクト')),
                    PopupMenuItem(value: 'area', child: Text('新しいエリア')),
                  ],
                ),
                const Spacer(),
                IconButton(
                  icon: Icon(
                    Icons.auto_awesome,
                    size: 18,
                    color: c.aiDrawerOpen ? SereneAgendaColors.aiAccent : null,
                  ),
                  tooltip: 'AIアシスタント (Ctrl/Cmd + Shift + A)',
                  visualDensity: VisualDensity.compact,
                  onPressed: c.toggleAiDrawer,
                ),
                IconButton(
                  icon: const Icon(Icons.settings_outlined, size: 18),
                  tooltip: '設定',
                  visualDensity: VisualDensity.compact,
                  onPressed: onOpenSettings,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _promptCreateList(BuildContext context, bool isArea) async {
    final textCtrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isArea ? '新しいエリア' : '新しいプロジェクト'),
        content: TextField(
          controller: textCtrl,
          autofocus: true,
          decoration: InputDecoration(hintText: isArea ? '例: 健康・学び' : '例: 引っ越し準備'),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('キャンセル')),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(textCtrl.text),
            child: const Text('作成'),
          ),
        ],
      ),
    );
    textCtrl.dispose();
    if (name == null || name.trim().isEmpty) return;
    if (isArea) {
      controller.createArea(name.trim());
    } else {
      controller.createProject(title: name.trim());
    }
  }
}

class _SidebarTile extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final String? badge;
  final bool badgeAlert;
  final bool selected;
  final VoidCallback onTap;

  const _SidebarTile({
    required this.icon,
    required this.iconColor,
    required this.label,
    this.badge,
    this.badgeAlert = false,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final selBg = isDark ? const Color(0xFF2D333E) : const Color(0xFFE3E7EE);

    return Material(
      color: selected ? selBg : Colors.transparent,
      borderRadius: BorderRadius.circular(7),
      child: InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            children: [
              Icon(icon, size: 17, color: iconColor),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
              if (badge != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: badgeAlert
                        ? SereneAgendaColors.deadlineRed.withValues(alpha: 0.14)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    badge!,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: badgeAlert
                          ? SereneAgendaColors.deadlineRed
                          : Theme.of(context).textTheme.bodySmall?.color,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SidebarAreaHeader extends StatelessWidget {
  final String title;
  final bool collapsed;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onToggleCollapse;

  const _SidebarAreaHeader({
    required this.title,
    required this.collapsed,
    required this.selected,
    required this.onTap,
    required this.onToggleCollapse,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final selBg = isDark ? const Color(0xFF2D333E) : const Color(0xFFE3E7EE);

    return Material(
      color: selected ? selBg : Colors.transparent,
      borderRadius: BorderRadius.circular(7),
      child: InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
          child: Row(
            children: [
              InkWell(
                onTap: onToggleCollapse,
                child: Icon(
                  collapsed ? Icons.chevron_right : Icons.expand_more,
                  size: 16,
                  color: Theme.of(context).textTheme.bodySmall?.color,
                ),
              ),
              const SizedBox(width: 4),
              const Icon(Icons.inventory_2_rounded, size: 15, color: Color(0xFF64A587)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SidebarProjectTile extends StatelessWidget {
  final String title;
  final double progress;
  final bool selected;
  final VoidCallback onTap;

  const _SidebarProjectTile({
    required this.title,
    required this.progress,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final selBg = isDark ? const Color(0xFF2D333E) : const Color(0xFFE3E7EE);

    return Material(
      color: selected ? selBg : Colors.transparent,
      borderRadius: BorderRadius.circular(7),
      child: InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5.5),
          child: Row(
            children: [
              ProgressPie(progress: progress, size: 14),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  title,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
