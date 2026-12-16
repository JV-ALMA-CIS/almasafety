/**
 * Business-logic tests for `inspection_callable.ts` — templates, starting,
 * answering, submitting (deficiencies become hazards) and sign-off. Run
 * against the Firestore emulator via `npm run test:callables`.
 */

const {initializeApp, getApps, deleteApp} = require("firebase-admin/app");
const {getFirestore} = require("firebase-admin/firestore");

const PROJECT_ID = "jva-safety-rules-test";
const ORG_A = "org-alpha";

let app;
let db;
let fns;

beforeAll(() => {
  process.env.GCLOUD_PROJECT = PROJECT_ID;
  if (!process.env.FIRESTORE_EMULATOR_HOST) {
    process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
  }
  app = getApps()[0] ?? initializeApp({projectId: PROJECT_ID,
    storageBucket: `${PROJECT_ID}.appspot.com`});
  db = getFirestore(app);
  fns = require("../lib/inspection_callable");
});

afterAll(async () => {
  if (app) await deleteApp(app);
});

async function clearFirestore() {
  const collections = await db.listCollections();
  await Promise.all(collections.map((c) => db.recursiveDelete(c)));
}

async function seedPerson(uid, role, siteIds = [], name = "Test User") {
  await db.doc(`users/${uid}`).set({
    uid,
    name,
    email: `${uid}@example.com`,
    accountStatus: "active",
  });
  await db.doc(`users/${uid}/memberships/${ORG_A}`).set({
    organizationId: ORG_A,
    role,
    siteIds,
    status: "active",
  });
}

function call(uid, data) {
  return {auth: {uid, token: {}}, data: {organizationId: ORG_A, ...data},
    rawRequest: {}};
}

async function installDefaults(keys) {
  await fns.installDefaultInspectionTemplates.run(
    call("officer-a", keys ? {keys} : {})
  );
  const snapshot = await db
    .collection(`organizations/${ORG_A}/inspection_templates`).get();
  const byKey = {};
  for (const doc of snapshot.docs) byKey[doc.data().defaultKey] = doc.id;
  return byKey;
}

async function getInspection(id) {
  return (await db.doc(`organizations/${ORG_A}/inspections/${id}`).get())
    .data();
}

async function answerAll(uid, id, result = "ok") {
  const inspection = await getInspection(id);
  for (const item of inspection.items) {
    await fns.recordInspectionItem.run(call(uid, {
      inspectionId: id, itemId: item.id, result,
    }));
  }
}

beforeEach(async () => {
  await clearFirestore();
  await db.doc(`organizations/${ORG_A}/sites/site-1`).set({
    organizationId: ORG_A, projectId: "project-1", name: "Rosslyn Ridge",
  });
  await db.doc(`organizations/${ORG_A}/sites/site-2`).set({
    organizationId: ORG_A, projectId: "project-1", name: "Other site",
  });
  await seedPerson("manager-a", "siteManager", [], "Eston Gikonyo");
  await seedPerson("manager-b", "siteManager", [], "Giuseppe Ferrante");
  await seedPerson("foreman-a", "foreman", ["site-1"], "Fred Foreman");
  await seedPerson("worker-a", "worker", ["site-1"]);
  await seedPerson("officer-a", "safetyOfficer", [], "Olivia Officer");
});

describe("templates", () => {
  test("installs the daily inspection and weekly walk-down once", async () => {
    const byKey = await installDefaults();
    expect(Object.keys(byKey).sort())
      .toEqual(["daily-site-inspection", "weekly-hse-walkdown"]);

    // Again: nothing is duplicated.
    const result =
      await fns.installDefaultInspectionTemplates.run(call("officer-a", {}));
    expect(result.added).toBe(0);
  });

  test("only the Admin and the Safety Officer manage checklists",
    async () => {
      const template = {name: "Dust", kind: "other", sections: [
        {title: "Dust", items: [{text: "Dust suppressed"}]}]};
      for (const uid of ["manager-a", "foreman-a", "worker-a"]) {
        await expect(fns.installDefaultInspectionTemplates
          .run(call(uid, {}))).rejects.toThrow(/permission/);
        await expect(fns.listStandardInspectionTemplates
          .run(call(uid, {}))).rejects.toThrow(/permission/);
        await expect(fns.saveInspectionTemplate.run(call(uid, template)))
          .rejects.toThrow(/permission/);
      }
      await db.doc(`organizations/${ORG_A}`).set({name: "JV"});
      await db.doc("users/admin-a").set({uid: "admin-a",
        accountStatus: "active", platformRole: "admin"});
      const {id} = await fns.saveInspectionTemplate
        .run(call("admin-a", template));
      expect(id).toBeTruthy();
    });

  test("a Safety Officer can create a template; items keep their ids",
    async () => {
      const {id} = await fns.saveInspectionTemplate.run(call("officer-a", {
        name: "Environmental check",
        kind: "environmental",
        sections: [{
          title: "Dust & waste",
          items: [
            {text: "Dust suppressed (water spraying)", hazardCategory:
              "environment"},
            {id: "keep-me", text: "Skips not overflowing"},
          ],
        }],
      }));
      const template = (await db
        .doc(`organizations/${ORG_A}/inspection_templates/${id}`).get())
        .data();
      expect(template.kind).toBe("environmental");
      expect(template.sections[0].items[1].id).toBe("keep-me");
      expect(template.sections[0].items[1].hazardCategory).toBe("other");
    });

  test("rejects a template with an empty section", async () => {
    await expect(fns.saveInspectionTemplate.run(call("officer-a", {
      name: "Bad", kind: "other", sections: [{title: "Empty", items: []}],
    }))).rejects.toThrow(/at least one item/);
  });
});

describe("running an inspection", () => {
  test("a Foreman inspects their own site; the items are a snapshot",
    async () => {
      const byKey = await installDefaults();
      const {id} = await fns.startInspection.run(call("foreman-a", {
        siteId: "site-1", templateId: byKey["daily-site-inspection"],
      }));
      const inspection = await getInspection(id);
      expect(inspection.status).toBe("inProgress");
      expect(inspection.inspectorName).toBe("Fred Foreman");
      expect(inspection.siteName).toBe("Rosslyn Ridge");
      expect(inspection.items).toHaveLength(10);
      expect(inspection.items[0].result).toBeNull();
    });

  test("a Foreman cannot inspect a site that isn't theirs", async () => {
    const byKey = await installDefaults();
    await expect(fns.startInspection.run(call("foreman-a", {
      siteId: "site-2", templateId: byKey["daily-site-inspection"],
    }))).rejects.toThrow();
  });

  test("a Worker cannot start an inspection", async () => {
    const byKey = await installDefaults();
    await expect(fns.startInspection.run(call("worker-a", {
      siteId: "site-1", templateId: byKey["daily-site-inspection"],
    }))).rejects.toThrow();
  });

  test("only the inspector can record answers", async () => {
    const byKey = await installDefaults();
    const {id} = await fns.startInspection.run(call("foreman-a", {
      siteId: "site-1", templateId: byKey["daily-site-inspection"],
    }));
    await expect(fns.recordInspectionItem.run(call("manager-a", {
      inspectionId: id, itemId: "d1", result: "ok",
    }))).rejects.toThrow();
  });

  test("submit needs every item answered and a note on each Not OK",
    async () => {
      const byKey = await installDefaults();
      const {id} = await fns.startInspection.run(call("foreman-a", {
        siteId: "site-1", templateId: byKey["daily-site-inspection"],
      }));
      await expect(fns.submitInspection.run(call("foreman-a", {
        inspectionId: id,
      }))).rejects.toThrow(/still need an answer/);

      await answerAll("foreman-a", id);
      await fns.recordInspectionItem.run(call("foreman-a", {
        inspectionId: id, itemId: "d2", result: "notOk",
      }));
      await expect(fns.submitInspection.run(call("foreman-a", {
        inspectionId: id,
      }))).rejects.toThrow(/need a note/);
    });

  test("each Not OK becomes a deficiency (hazard) linked to the " +
    "inspection", async () => {
    const byKey = await installDefaults();
    const {id} = await fns.startInspection.run(call("foreman-a", {
      siteId: "site-1", templateId: byKey["daily-site-inspection"],
    }));
    await answerAll("foreman-a", id);
    await fns.recordInspectionItem.run(call("foreman-a", {
      inspectionId: id, itemId: "d2", result: "notOk",
      note: "Two roofers not tied off on block 3",
      photoUrl: "https://example.com/p.jpg",
    }));
    await fns.recordInspectionItem.run(call("foreman-a", {
      inspectionId: id, itemId: "d10", result: "na",
    }));

    const result = await fns.submitInspection.run(call("foreman-a", {
      inspectionId: id,
    }));
    expect(result.deficiencies).toBe(1);

    const inspection = await getInspection(id);
    expect(inspection.status).toBe("submitted");
    expect(inspection.okCount).toBe(8);
    expect(inspection.notOkCount).toBe(1);
    expect(inspection.naCount).toBe(1);
    const failed = inspection.items.find((item) => item.id === "d2");
    expect(failed.hazardId).toBeTruthy();

    const hazard = (await db
      .doc(`organizations/${ORG_A}/hazards/${failed.hazardId}`).get()).data();
    expect(hazard.status).toBe("reported");
    expect(hazard.category).toBe("workingAtHeight");
    expect(hazard.reportedByUid).toBe("foreman-a");
    expect(hazard.siteId).toBe("site-1");
    expect(hazard.inspectionId).toBe(id);
    expect(hazard.description).toContain("Two roofers not tied off");
    expect(hazard.photoUrl).toBe("https://example.com/p.jpg");
  });
});

describe("sign-off", () => {
  async function submitted(byUid = "manager-a") {
    const byKey = await installDefaults();
    const {id} = await fns.startInspection.run(call(byUid, {
      siteId: "site-1", templateId: byKey["weekly-hse-walkdown"],
    }));
    await answerAll(byUid, id);
    await fns.submitInspection.run(call(byUid, {inspectionId: id}));
    return id;
  }

  test("another Site Manager signs off the walk-down", async () => {
    const id = await submitted("manager-a");
    await fns.signOffInspection.run(call("manager-b", {
      inspectionId: id, note: "Good week",
    }));
    const inspection = await getInspection(id);
    expect(inspection.status).toBe("signedOff");
    expect(inspection.signedOffByName).toBe("Giuseppe Ferrante");
    expect(inspection.signOffNote).toBe("Good week");
  });

  test("the Safety Officer signs off the only Site Manager's, and the " +
    "Site Manager the Safety Officer's", async () => {
    const byManager = await submitted("manager-a");
    await fns.signOffInspection.run(call("officer-a",
      {inspectionId: byManager}));
    expect((await getInspection(byManager)).signedOffByName)
      .toBe("Olivia Officer");
    const byOfficer = await submitted("officer-a");
    await expect(fns.signOffInspection.run(call("officer-a",
      {inspectionId: byOfficer}))).rejects.toThrow();
    await fns.signOffInspection.run(call("manager-a",
      {inspectionId: byOfficer}));
    expect((await getInspection(byOfficer)).status).toBe("signedOff");
  });

  test("the inspector cannot sign off their own inspection", async () => {
    const id = await submitted("manager-a");
    await expect(fns.signOffInspection.run(call("manager-a", {
      inspectionId: id,
    }))).rejects.toThrow(/your own inspection/);
  });

  test("a Foreman cannot sign off", async () => {
    const id = await submitted("manager-a");
    await expect(fns.signOffInspection.run(call("foreman-a", {
      inspectionId: id,
    }))).rejects.toThrow();
  });

  test("cannot sign off before it is submitted", async () => {
    const byKey = await installDefaults();
    const {id} = await fns.startInspection.run(call("foreman-a", {
      siteId: "site-1", templateId: byKey["daily-site-inspection"],
    }));
    await expect(fns.signOffInspection.run(call("manager-a", {
      inspectionId: id,
    }))).rejects.toThrow(/not been submitted/);
  });
});

describe("checklists used at chosen sites", () => {
  test("a checklist limited to some sites cannot be started elsewhere",
    async () => {
      const byKey = await installDefaults(["roof-work-inspection"]);
      const roofId = byKey["roof-work-inspection"];
      const template = (await db.doc(
        `organizations/${ORG_A}/inspection_templates/${roofId}`
      ).get()).data();
      expect(template.siteIds).toEqual([]);

      await fns.saveInspectionTemplate.run(call("officer-a", {
        templateId: roofId,
        name: template.name,
        kind: template.kind,
        sections: template.sections,
        siteIds: ["site-1"],
      }));
      await expect(fns.startInspection.run(call("manager-a", {
        siteId: "site-2", templateId: roofId,
      }))).rejects.toThrow(/not used at this site/);
      await expect(fns.startInspection.run(call("manager-a", {
        siteId: "site-1", templateId: roofId,
      }))).resolves.toHaveProperty("id");
    });

  test("only real sites can be chosen", async () => {
    await expect(fns.saveInspectionTemplate.run(call("officer-a", {
      name: "Embassy check",
      kind: "daily",
      sections: [{title: "A", items: [{text: "x", hazardCategory: "other"}]}],
      siteIds: ["nowhere"],
    }))).rejects.toThrow(/unknown/);
  });

  test("the general daily checklist no longer mentions roofs", async () => {
    const byKey = await installDefaults();
    const daily = (await db.doc(
      `organizations/${ORG_A}/inspection_templates/` +
        byKey["daily-site-inspection"]
    ).get()).data();
    const text = JSON.stringify(daily.sections).toLowerCase();
    expect(text).not.toMatch(/roof/);
  });
});

describe("the checklist library", () => {
  test("lists every standard checklist and which are installed", async () => {
    await installDefaults();
    const {templates} = await fns.listStandardInspectionTemplates.run(
      call("officer-a", {})
    );
    const byKey = Object.fromEntries(templates.map((t) => [t.key, t]));
    expect(byKey["daily-site-inspection"]).toMatchObject({
      installed: true, core: true,
    });
    expect(byKey["scaffolds-ladders"]).toMatchObject({
      installed: false, core: false, name: "Scaffolds & ladders",
    });
    expect(templates.length).toBeGreaterThanOrEqual(10);
    expect(byKey["excavations"].itemCount).toBeGreaterThan(0);
  });

  test("a library checklist is added on its own, once", async () => {
    const first = await fns.installDefaultInspectionTemplates.run(
      call("officer-a", {keys: ["scaffolds-ladders"]})
    );
    expect(first.added).toBe(1);
    expect(first.ids).toHaveLength(1);
    const again = await fns.installDefaultInspectionTemplates.run(
      call("officer-a", {keys: ["scaffolds-ladders"]})
    );
    expect(again.added).toBe(0);
    const all = await db
      .collection(`organizations/${ORG_A}/inspection_templates`).get();
    expect(all.docs.map((d) => d.data().defaultKey))
      .toEqual(["scaffolds-ladders"]);
  });

  test("unknown keys are refused; Foremen cannot use the library",
    async () => {
      await expect(fns.installDefaultInspectionTemplates.run(
        call("officer-a", {keys: ["nope"]})
      )).rejects.toThrow(/Unknown/);
      await expect(fns.listStandardInspectionTemplates.run(
        call("foreman-a", {})
      )).rejects.toThrow();
    });

  test("no library checklist mentions a particular site", async () => {
    const {DEFAULT_TEMPLATES} = require("../lib/inspection_templates");
    for (const t of DEFAULT_TEMPLATES) {
      if (t.defaultKey === "roof-work-inspection") continue;
      expect(JSON.stringify(t.sections)).not.toMatch(/Rosslyn|AAR|Embassy/);
    }
  });
});

describe("plan-derived inspections (startPlanInspection)", () => {
  const model = () => require("../lib/schedule_model");
  const weekId = () => {
    const {mondayOf, todayInSiteZone, siteTimeZone} = model();
    return `site-1_${mondayOf(todayInSiteZone(new Date(), siteTimeZone({})))}`;
  };
  const REQS = {
    ahas: [{id: "aha-1", title: "AHA SYNTHETIC roofing"}],
    hazards: [{id: "hz-1", ahaId: "aha-1", description: "Fall from edge",
      riskRating: "high"}],
    controls: [
      {id: "c-1", hazardId: "hz-1", description: "Guardrail fitted"},
      {id: "c-2", hazardId: "hz-1", description: "Harness clipped on"},
    ],
    ppe: ["Harness"],
  };

  async function seedPlanWork({status = "issued", baseline = "v2",
    requirements = REQS} = {}) {
    await db.doc(`organizations/${ORG_A}/sites/site-1`).set({
      activeBaseline: {planId: "plan-1", versionId: "v2", versionNumber: 2},
    }, {merge: true});
    const week = weekId();
    await db.doc(`organizations/${ORG_A}/work_schedules/${week}`).set({
      organizationId: ORG_A, siteId: "site-1", status,
    });
    await db.doc(`organizations/${ORG_A}/work_schedules/${week}/entries/e1`)
      .set({status: "scheduled", activityItemId: "act-1",
        activityName: "Roof sheet removal", baselineVersionId: baseline,
        foremanUid: "foreman-a", crewUids: ["worker-a"], days: [],
        sequence: 1, requirements});
  }

  test("the checklist is the adopted controls of this week's work, with " +
    "their hazard, AHA and source", async () => {
    await seedPlanWork();
    const {id, itemCount} = await fns.startPlanInspection.run(
      call("foreman-a", {siteId: "site-1"}));
    expect(itemCount).toBe(2);
    const i = await getInspection(id);
    expect(i.kind).toBe("planControls");
    expect(i.templateId).toBeNull();
    expect(i.templateName).toBe("Safety Plan controls (baseline v2)");
    expect(i.source).toEqual({planId: "plan-1", baselineVersionId: "v2",
      scheduleId: weekId()});
    expect(i.items.map((x) => x.text))
      .toEqual(["Guardrail fitted", "Harness clipped on"]);
    expect(i.items[0]).toMatchObject({section: "Roof sheet removal",
      hazard: "Fall from edge", riskRating: "high",
      ahaTitle: "AHA SYNTHETIC roofing", result: null,
      source: {activityItemId: "act-1", controlItemId: "c-1",
        hazardItemId: "hz-1", ahaItemId: "aha-1"}});
  });

  test("it then runs through the existing answer, submit and sign-off",
    async () => {
      await seedPlanWork();
      const {id} = await fns.startPlanInspection.run(
        call("foreman-a", {siteId: "site-1"}));
      await answerAll("foreman-a", id);
      await fns.submitInspection.run(call("foreman-a", {inspectionId: id}));
      await fns.signOffInspection.run(call("manager-a", {inspectionId: id}));
      expect((await getInspection(id)).status).toBe("signedOff");
    });

  test("refused with no published plan, no issued work, work on an " +
    "older baseline, or no adopted controls", async () => {
    await expect(fns.startPlanInspection.run(
      call("manager-a", {siteId: "site-1"})))
      .rejects.toThrow(/no published Safety Plan/);
    await seedPlanWork({status: "draft"});
    await expect(fns.startPlanInspection.run(
      call("manager-a", {siteId: "site-1"})))
      .rejects.toThrow(/No work is scheduled/);
    await seedPlanWork({baseline: "v1"});
    await expect(fns.startPlanInspection.run(
      call("manager-a", {siteId: "site-1"})))
      .rejects.toThrow(/No work is scheduled/);
    await seedPlanWork({requirements: {ahas: [], hazards: [],
      controls: []}});
    await expect(fns.startPlanInspection.run(
      call("manager-a", {siteId: "site-1"})))
      .rejects.toThrow(/AHA gap/);
  });

  test("a Worker, or a Foreman of another site, cannot start one",
    async () => {
      await seedPlanWork();
      await expect(fns.startPlanInspection.run(
        call("worker-a", {siteId: "site-1"}))).rejects.toThrow();
      await seedPerson("foreman-b", "foreman", ["site-2"]);
      await expect(fns.startPlanInspection.run(
        call("foreman-b", {siteId: "site-1"}))).rejects.toThrow();
    });
});

describe("free-form inspections", () => {
  const sections = [
    {title: "Scaffolding", points: ["Ties fitted", "Base plates level"]},
    {title: "Housekeeping", points: ["Walkways clear"]},
  ];

  async function createFreeform(uid, over = {}) {
    return fns.createFreeformInspection.run(call(uid, {
      siteId: "site-1",
      title: "Scaffold check",
      sections,
      ...over,
    }));
  }

  test("the Foreman types the title, sections and subsections — stored " +
    "as ordinary check items in the same run flow", async () => {
    const {id, itemCount} =
      await createFreeform("foreman-a", {inspectionId: "free-form-1"});
    expect(id).toBe("free-form-1");
    expect(itemCount).toBe(3);
    const i = await getInspection(id);
    expect(i.kind).toBe("freeform");
    expect(i.templateId).toBeNull();
    expect(i.templateName).toBe("Scaffold check");
    expect(i.inspectorUid).toBe("foreman-a");
    expect(i.attachments).toEqual([]);
    expect(i.items.map((x) => [x.id, x.section, x.text, x.result])).toEqual([
      ["s1i1", "Scaffolding", "Ties fitted", null],
      ["s1i2", "Scaffolding", "Base plates level", null],
      ["s2i1", "Housekeeping", "Walkways clear", null],
    ]);
    expect(i.items[0].hazardCategory).toBe("other");
    // And it answers/submits like any other inspection.
    await answerAll("foreman-a", id);
    await fns.submitInspection.run(call("foreman-a", {inspectionId: id}));
    expect((await getInspection(id)).status).toBe("submitted");
  });

  test("the Safety Officer can start one at any site; a Worker or a " +
    "Foreman of another site cannot", async () => {
    const {id} = await createFreeform("officer-a", {
      siteId: "site-2", inspectionId: "free-form-officer"});
    const i = await getInspection(id);
    expect(i.siteName).toBe("Other site");
    expect(i.inspectorUid).toBe("officer-a");
    await expect(createFreeform("worker-a")).rejects.toThrow(/permission/);
    await seedPerson("foreman-b", "foreman", ["site-2"]);
    await expect(createFreeform("foreman-b")).rejects.toThrow(/permission/);
  });

  test("sections and subsections are required", async () => {
    await expect(createFreeform("foreman-a", {sections: []}))
      .rejects.toThrow(/sections/);
    await expect(createFreeform("foreman-a",
      {sections: [{title: "Empty", points: []}]}))
      .rejects.toThrow(/at least one subsection/);
    await expect(createFreeform("foreman-a",
      {sections: [{title: "S", points: ["  "]}]}))
      .rejects.toThrow(/needs text/);
  });

  test("attachments uploaded under the inspection folder are verified " +
    "and recorded; an unuploaded one is refused", async () => {
    const {getStorage} = require("firebase-admin/storage");
    const bucket = getStorage(app).bucket();
    const path =
      `organizations/${ORG_A}/inspections/free-form-att1/photo.pdf`;
    await bucket.file(path)
      .save("%PDF-fake", {contentType: "application/pdf"});
    const {id} = await createFreeform("foreman-a", {
      inspectionId: "free-form-att1",
      attachments: [{fileName: "photo.pdf", path,
        contentType: "application/pdf"}],
    });
    const i = await getInspection(id);
    expect(i.attachments).toEqual([{fileName: "photo.pdf", path,
      contentType: "application/pdf", sizeBytes: 9}]);
    await expect(createFreeform("foreman-a", {
      inspectionId: "free-form-att2",
      attachments: [{fileName: "missing.pdf",
        path: `organizations/${ORG_A}/inspections/free-form-att2/missing.pdf`,
        contentType: "application/pdf"}],
    })).rejects.toThrow(/not uploaded/);
  });

  test("run-level attachments: only the inspector, only while in " +
    "progress", async () => {
    const {getStorage} = require("firebase-admin/storage");
    const bucket = getStorage(app).bucket();
    const {id} = await createFreeform("foreman-a",
      {inspectionId: "free-form-run1"});
    const path =
      `organizations/${ORG_A}/inspections/${id}/sheet.png`;
    await bucket.file(path).save("png-bytes", {contentType: "image/png"});
    const attachments =
      [{fileName: "sheet.png", path, contentType: "image/png"}];
    await expect(fns.addInspectionAttachments.run(
      call("manager-a", {inspectionId: id, attachments})))
      .rejects.toThrow(/permission/);
    const result = await fns.addInspectionAttachments.run(
      call("foreman-a", {inspectionId: id, attachments}));
    expect(result.attachmentCount).toBe(1);
    expect((await getInspection(id)).attachments).toHaveLength(1);
    await answerAll("foreman-a", id);
    await fns.submitInspection.run(call("foreman-a", {inspectionId: id}));
    await expect(fns.addInspectionAttachments.run(
      call("foreman-a", {inspectionId: id, attachments})))
      .rejects.toThrow(/permission/);
  });
});
