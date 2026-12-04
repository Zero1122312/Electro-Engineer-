import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "../../core/l10n/app_strings.dart";
import "../../core/ui/responsive.dart";
import "../ai/ai_screen.dart";
import "../dashboard/dashboard_screen.dart";
import "../profile/profile_screen.dart";
import "../projects/projects_screen.dart";
import "../tools/tools_screen.dart";

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});
  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final screens = <Widget>[
      DashboardScreen(onOpenAi: () => setState(() => _index = 3)),
      const ProjectsScreen(),
      const ToolsScreen(),
      const AiScreen(),
      const ProfileScreen(),
    ];
    final body = IndexedStack(index: _index, children: screens);
    final wide = Responsive.isWide(context);
    if (wide) {
      // Desktop: persistent side rail. Row follows Directionality,
      // so the rail sits at the start edge (left in LTR, right in
      // RTL) automatically.
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: _index,
              onDestinationSelected: (i) => setState(() => _index = i),
              extended: Responsive.isExtended(context),
              labelType: Responsive.isExtended(context)
                  ? NavigationRailLabelType.none
                  : NavigationRailLabelType.all,
              destinations: [
                NavigationRailDestination(
                    icon: const Icon(Icons.home_outlined),
                    selectedIcon: const Icon(Icons.home),
                    label: Text(s.t("nav_home"))),
                NavigationRailDestination(
                    icon: const Icon(Icons.folder_outlined),
                    selectedIcon: const Icon(Icons.folder),
                    label: Text(s.t("nav_projects"))),
                NavigationRailDestination(
                    icon: const Icon(Icons.handyman_outlined),
                    selectedIcon: const Icon(Icons.handyman),
                    label: Text(s.t("nav_tools"))),
                NavigationRailDestination(
                    icon: const Icon(Icons.smart_toy_outlined),
                    selectedIcon: const Icon(Icons.smart_toy),
                    label: Text(s.t("nav_ai"))),
                NavigationRailDestination(
                    icon: const Icon(Icons.person_outline),
                    selectedIcon: const Icon(Icons.person),
                    label: Text(s.t("nav_profile"))),
              ],
            ),
            const VerticalDivider(width: 1, thickness: 1),
            Expanded(child: body),
          ],
        ),
      );
    }
    return Scaffold(
      body: body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          NavigationDestination(
              icon: const Icon(Icons.home_outlined),
              selectedIcon: const Icon(Icons.home),
              label: s.t("nav_home")),
          NavigationDestination(
              icon: const Icon(Icons.folder_outlined),
              selectedIcon: const Icon(Icons.folder),
              label: s.t("nav_projects")),
          NavigationDestination(
              icon: const Icon(Icons.handyman_outlined),
              selectedIcon: const Icon(Icons.handyman),
              label: s.t("nav_tools")),
          NavigationDestination(
              icon: const Icon(Icons.smart_toy_outlined),
              selectedIcon: const Icon(Icons.smart_toy),
              label: s.t("nav_ai")),
          NavigationDestination(
              icon: const Icon(Icons.person_outline),
              selectedIcon: const Icon(Icons.person),
              label: s.t("nav_profile")),
        ],
      ),
    );
  }
}
