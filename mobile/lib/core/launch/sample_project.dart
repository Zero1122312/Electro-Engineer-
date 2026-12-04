/// One-tap sample project (Phase 12).
///
/// Builds the Phase 10 hand-verified office example (6x4 m office,
/// 2x 1.5 hp AC, 6 sockets, 2000 W heater, three-phase) by running
/// the real AI design pipeline, then seeds Project Manager data so
/// every module has something to show. Pure builder — persistence
/// is the caller's job (ProjectsNotifier.update / repository).
library;

import "../calc/ai_engineer.dart";
import "../calc/calc_result.dart";
import "../projects/project_models.dart";

/// The Phase 10 sample brief (vector AZ anchor).
const String sampleBriefText =
    "صمم مكتب 6×4 ارتفاع 3 متر فيه 2 تكييف 1.5 حصان و6 برايز وسخان 2000 واط ثلاثي الفاز";

/// Expected headline values of the sample (Phase 10, hand-verified).
const double sampleBoqGrandTotalEgp = 48680.89;
const double sampleDemandKw = 4.9022;

bool isSampleProject(Project p, String sampleName) => p.name == sampleName;

/// Build the sample project. [now] is injected for deterministic
/// tests. The design package runs through the real pipeline, so
/// every stored calculation traces to a calculator result.
Project buildSampleProject({
  required String id,
  required DateTime now,
  required String name,
  required String client,
  required String site,
}) {
  final package = designPackage(text: sampleBriefText);
  final calculations = <ProjectCalculation>[];
  var seq = 0;
  String calcId() => "sample-c${seq++}";

  final entries = (package.details["results"] as List? ?? const []);
  for (final e in entries) {
    final entry = Map<String, dynamic>.from(e as Map);
    calculations.add(ProjectCalculation(
      id: calcId(),
      title: "${entry["result_id"]}",
      createdAt: now,
      result: CalcResult.fromJson(entry),
    ));
  }
  calculations.add(ProjectCalculation(
    id: calcId(),
    title: "AI design package",
    createdAt: now,
    result: package,
  ));

  String day(int offset) {
    final d = now.add(Duration(days: offset));
    return "${d.year.toString().padLeft(4, "0")}-"
        "${d.month.toString().padLeft(2, "0")}-"
        "${d.day.toString().padLeft(2, "0")}";
  }

  return Project(
    id: id,
    name: name,
    client: client,
    site: site,
    jurisdiction: "EG",
    standardEditionId: "eg-code",
    createdAt: now,
    updatedAt: now,
    calculations: calculations,
    tasks: [
      PmTask(
        id: "sample-t1",
        titleEn: "Review AI design package",
        titleAr: "مراجعة حزمة تصميم المهندس الذكي",
        status: "done",
        dueDate: day(-1),
      ),
      PmTask(
        id: "sample-t2",
        titleEn: "Confirm BOQ rates with supplier quotations",
        titleAr: "تأكيد أسعار المقايسة بعروض الموردين",
        status: "in_progress",
        dueDate: day(7),
        weight: 2,
      ),
      PmTask(
        id: "sample-t3",
        titleEn: "Site testing & certificates",
        titleAr: "اختبارات الموقع والشهادات",
        status: "todo",
        dueDate: day(21),
      ),
    ],
    milestones: [
      PmMilestone(
        id: "sample-m1",
        nameEn: "Design freeze",
        nameAr: "اعتماد التصميم",
        date: day(3),
        percentComplete: 80,
      ),
      PmMilestone(
        id: "sample-m2",
        nameEn: "First fix complete",
        nameAr: "إنهاء التأسيس",
        date: day(30),
        percentComplete: 0,
      ),
    ],
    siteProgress: [
      PmSiteProgress(
        id: "sample-s1",
        date: day(0),
        lightingPct: 20,
        powerPct: 10,
        firePct: 0,
        earthingPct: 50,
        notes: "Sample entry — edit with real site progress.",
      ),
    ],
    // Rows the sample's results depend on (suggested set; Mohamed
    // signs them off in TABLE_VERIFICATION.md).
    pendingSignoffs: const [1, 11, 15, 18, 32, 53, 55],
  );
}
