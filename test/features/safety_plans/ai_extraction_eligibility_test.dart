// Bulk-eligibility and flag classification for AI extraction review.
// Synthetic proposals only; mirrors the server rules in
// `adoptProposal` / `adoptAllSafetyPlanAiProposals`.
import 'package:flutter_test/flutter_test.dart';
import 'package:jva_safety/features/safety_plans/domain/ai_extraction_models.dart';

const _classification = AiProposalFlag(
  type: 'aiClassification',
  note: 'The model classified this; confirm it.',
  origin: 'validator',
);
const _conflict = AiProposalFlag(
  type: 'conflict',
  note: 'SYNTHETIC titles differ.',
  origin: 'model',
);
const _notVerbatim = AiProposalFlag(
  type: 'notVerbatim',
  note: 'Check it against the page.',
  origin: 'validator',
);
const _parentUnresolved = AiProposalFlag(
  type: 'parentUnresolved',
  note: 'No parent was identified.',
  origin: 'validator',
);

AiProposal _p(
  String id,
  String type, {
  String status = 'proposed',
  String? parent,
  List<AiProposalFlag> flags = const [],
  int order = 0,
  String kind = 'item',
}) => AiProposal(
  proposalId: id,
  runId: 'run-1',
  kind: kind,
  type: kind == 'item' ? type : null,
  status: status,
  citation: const AiCitation(
    documentRevisionId: 'r-1',
    documentTitle: 'SYNTHETIC Safety Plan',
    page: 1,
  ),
  flags: flags,
  parentProposalId: parent,
  order: order,
);

bool _adoptable(
  AiProposal p,
  List<AiProposal> all, {
  int sites = 0,
  Map<String, int> counts = const {},
}) => bulkAdoptable(
  p,
  all,
  activeSiteItemCount: sites,
  activeItemCountByType: counts,
);

void main() {
  group('flag classification', () {
    test('aiClassification alone is informational, never genuine', () {
      final p = _p('c1', 'control', flags: [_classification]);
      expect(p.hasGenuineFlags, isFalse);
      expect(p.flags.single.isInformational, isTrue);
    });

    test('genuine flags remain genuine alongside confirmations', () {
      final p = _p('c1', 'control', flags: [_classification, _notVerbatim]);
      expect(p.hasGenuineFlags, isTrue);
    });

    test('the state counts only genuinely flagged proposals', () {
      final state = AiExtractionState(
        gate: const AiExtractionGate(enabled: true),
        runs: const [],
        proposals: [
          _p('c1', 'control', flags: [_classification]),
          _p('c2', 'control', flags: [_classification, _conflict]),
          _p('w1', 'workPackage'),
        ],
      );
      expect(state.genuinelyFlagged, 1);
    });
  });

  group('canonical site', () {
    test('none proposed -> null; a deferred site is not bulk-canonical', () {
      expect(canonicalSiteProposalId([_p('w1', 'workPackage')]), isNull);
      expect(
        canonicalSiteProposalId([_p('s1', 'site', status: 'deferred')]),
        isNull,
      );
    });

    test('a single proposed site is canonical', () {
      expect(canonicalSiteProposalId([_p('s1', 'site')]), 's1');
    });

    test('several unflagged sites: the earliest proposed wins', () {
      final all = [_p('s2', 'site', order: 4), _p('s1', 'site', order: 0)];
      expect(canonicalSiteProposalId(all), 's1');
    });

    test('conflicting sites: no canonical site (never by order alone)', () {
      final all = [
        _p('s1', 'site', order: 0, flags: [_conflict]),
        _p('s2', 'site', order: 4),
      ];
      expect(canonicalSiteProposalId(all), isNull);
    });

    test('an adopted site proposal is canonical over proposed rivals', () {
      final all = [
        _p('s1', 'site', order: 0),
        _p('s2', 'site', order: 4, status: 'adopted'),
      ];
      expect(canonicalSiteProposalId(all), 's2');
    });
  });

  group('bulkAdoptable mirrors the server', () {
    test('a full chain under the canonical proposed site adopts', () {
      final all = [
        _p('s1', 'site', order: 0),
        _p('w1', 'workPackage', parent: 's1'),
        _p('a1', 'activity', parent: 'w1'),
        _p('h1', 'hazard', parent: 'a1'),
        _p('c1', 'control', parent: 'h1', flags: [_classification]),
      ];
      for (final p in all) {
        expect(_adoptable(p, all), isTrue, reason: p.proposalId);
      }
    });

    test('conflicting sites: neither site nor any subtree bulk-adopts', () {
      final all = [
        _p('s1', 'site', order: 0, flags: [_conflict]),
        _p('s2', 'site', order: 4),
        _p('w1', 'workPackage', parent: 's1'),
        _p('a1', 'activity', parent: 'w1'),
        _p('c1', 'control', parent: 'a1'),
      ];
      expect(all.every((p) => !_adoptable(p, all)), isTrue);
      // Nothing is discarded: every proposal is still there, undecided,
      // for the person's individual decision.
      expect(all.where((p) => p.isUndecided), hasLength(5));
    });

    test('after a person adopts one site, the other site’s work packages '
        'reparent to it (server under-site fallback) but an AHA hanging '
        'directly off the rival site does not', () {
      final all = [
        _p('s1', 'site', order: 0, flags: [_conflict], status: 'adopted'),
        _p('s2', 'site', order: 4),
        _p('w2', 'workPackage', parent: 's2'),
        _p('a2', 'activity', parent: 'w2'),
        _p('aha2', 'aha', parent: 's2'),
      ];
      Map<String, AiProposal> byId() => {for (final p in all) p.proposalId: p};
      expect(_adoptable(byId()['s2']!, all, sites: 1), isFalse);
      expect(_adoptable(byId()['w2']!, all, sites: 1), isTrue);
      expect(_adoptable(byId()['a2']!, all, sites: 1), isTrue);
      expect(_adoptable(byId()['aha2']!, all, sites: 1), isFalse);
    });

    test('parentless flagged proposals never bulk-adopt, even with '
        'exactly one candidate parent waiting', () {
      final orphan = _p('c1', 'control', flags: [_parentUnresolved]);
      // The server refuses the auto-assign for flagged proposals; a
      // person picks the parent instead.
      expect(_adoptable(orphan, [orphan], counts: {'hazard': 1}), isFalse);
    });

    test('parentless unflagged proposals adopt only with exactly one '
        'active parent of the single parent type', () {
      final p = _p('c1', 'control');
      expect(_adoptable(p, [p], counts: {'hazard': 1}), isTrue);
      expect(_adoptable(p, [p], counts: {'hazard': 2}), isFalse);
      expect(_adoptable(p, [p]), isFalse);
    });

    test('an orphan hazard blocks its controls until a person adopts '
        'it; then the chain recovers', () {
      final hazard = _p('h1', 'hazard', flags: [_parentUnresolved]);
      final control = _p('c1', 'control', parent: 'h1');
      var all = [hazard, control];
      expect(_adoptable(hazard, all, counts: {'aha': 1}), isFalse);
      expect(_adoptable(control, all, counts: {'aha': 1}), isFalse);
      // The person adopts the hazard with a chosen AHA parent...
      all = [
        _p('h1', 'hazard', status: 'adopted', flags: [_parentUnresolved]),
        control,
      ];
      // ...and its controls become bulk-adoptable through the adopted
      // linked parent, exactly as the server resolves them.
      expect(_adoptable(control, all), isTrue);
    });

    test('findings and deferred proposals are never bulk-adopted', () {
      final finding = _p('f1', 'finding', kind: 'finding');
      final deferred = _p('w1', 'workPackage', status: 'deferred');
      expect(_adoptable(finding, [finding]), isFalse);
      expect(_adoptable(deferred, [deferred], sites: 1), isFalse);
    });
  });

  group('bulkBlockReason distinguishes site choice from parent review', () {
    BulkBlockReason reasonFor(
      AiProposal p,
      List<AiProposal> all, {
      int sites = 0,
      Map<String, int> counts = const {},
    }) => bulkBlockReason(
      p,
      all,
      activeSiteItemCount: sites,
      activeItemCountByType: counts,
    );

    void checkParity(List<AiProposal> all, {int sites = 0, Map<String, int> counts = const {}}) {
      for (final p in all.where((p) => p.status == 'proposed')) {
        expect(
          reasonFor(p, all, sites: sites, counts: counts) == BulkBlockReason.none,
          _adoptable(p, all, sites: sites, counts: counts),
          reason: p.proposalId,
        );
      }
    }

    test('conflicting sites block the whole subtree as a site choice, '
        'not as individual parent reviews', () {
      final all = [
        _p('s1', 'site', order: 0, flags: [_conflict]),
        _p('s2', 'site', order: 4),
        _p('w1', 'workPackage', parent: 's1'),
        _p('a1', 'activity', parent: 'w1'),
        _p('h1', 'aha', parent: 'a1'),
        _p('z1', 'hazard', parent: 'h1'),
        _p('c1', 'control', parent: 'z1'),
      ];
      for (final p in all) {
        expect(reasonFor(p, all), BulkBlockReason.siteChoice, reason: p.proposalId);
      }
      checkParity(all);
    });

    test('an orphan hazard and its controls need parent review; the '
        'rest of a linked chain under the canonical site does not', () {
      final all = [
        _p('s1', 'site', order: 0),
        _p('w1', 'workPackage', parent: 's1'),
        _p('hz', 'hazard', parent: 'gone', flags: [_parentUnresolved]),
        _p('cz', 'control', parent: 'hz'),
      ];
      expect(reasonFor(all[2], all), BulkBlockReason.parentReview);
      expect(reasonFor(all[3], all), BulkBlockReason.parentReview);
      expect(reasonFor(all[0], all), BulkBlockReason.none);
      expect(reasonFor(all[1], all), BulkBlockReason.none);
      checkParity(all, counts: {'aha': 1});
    });

    test('a parentless flagged control needs parent review even with '
        'one candidate parent; the same control unflagged with one '
        'active hazard parent is unblocked', () {
      final flagged = _p('c1', 'control', flags: [_parentUnresolved]);
      expect(
        reasonFor(flagged, [flagged], counts: {'hazard': 1}),
        BulkBlockReason.parentReview,
      );
      final plain = _p('c1', 'control');
      expect(reasonFor(plain, [plain]), BulkBlockReason.parentReview);
      expect(
        reasonFor(plain, [plain], counts: {'hazard': 1}),
        BulkBlockReason.none,
      );
      checkParity([flagged], counts: {'hazard': 1});
      checkParity([plain]);
    });

    test('dangling work packages wait for the site; dangling hazards '
        'need parent review', () {
      final wp = _p('w1', 'workPackage', parent: 'ghost');
      final hz = _p('h1', 'hazard', parent: 'ghost');
      expect(reasonFor(wp, [wp, hz]), BulkBlockReason.siteChoice);
      expect(reasonFor(wp, [wp, hz], sites: 1), BulkBlockReason.none);
      expect(reasonFor(hz, [wp, hz]), BulkBlockReason.parentReview);
      checkParity([wp, hz]);
      checkParity([wp, hz], sites: 1);
    });

    test('after a site is adopted, a rival site is a site choice and '
        'its AHA is site-blocked, while its work package falls back', () {
      final all = [
        _p('s1', 'site', order: 0, flags: [_conflict], status: 'adopted'),
        _p('s2', 'site', order: 4),
        _p('w2', 'workPackage', parent: 's2'),
        _p('aha2', 'aha', parent: 's2'),
      ];
      expect(reasonFor(all[1], all, sites: 1), BulkBlockReason.siteChoice);
      expect(reasonFor(all[2], all, sites: 1), BulkBlockReason.none);
      expect(reasonFor(all[3], all, sites: 1), BulkBlockReason.siteChoice);
      checkParity(all, sites: 1);
    });
  });
}
