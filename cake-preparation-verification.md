# Cake preparation & delivery folds — 2026-12-17

Approved date rule: reserved cakes use pickup_date, and walk-in cakes retain the store/external order delivery date. Reminders summarize today and tomorrow, without shifting dispatch dates.

- Reserved cake matrix: flavor rows, 4/6/8 inch columns, direct quantity edits, Send/Not sent, completed rows and Undo. Special/unknown sizes remain visible separately.
- Walk-in 4-inch cakes: existing flavor × destination closed-grid matrix; red totals and alternating shaded rows retained.
- Destination loading cards and delivery tracker default collapsed; opened state survives refresh.
- Vehicle loading is the final dispatch action. Reserved cakes use their own immutable ledger, never wholesale billing or a second finished-stock deduction.
- Booking changes invalidate pre-load checks. Source hashes and optimistic revisions prevent stale overwrites. After-load changes are flagged in history.
- Reserved receipts use the existing two-column checklist layout, shared checks, Undo, and dated completion history. Only Midland requires a reason for a quantity difference.
- Realtime monitors bookings and the cake shipment collection; authoritative complete reads and a 10-second fallback cover reconnects/new shipment IDs.
- Preparation alerts: 09:00 America/Toronto, five-minute existing push job, today/tomorrow cake quantities. Recipients: the confirmed Pr@pti123 identity and active factory managers. Existing enabled devices retain other notification topics; other devices must grant notification permission.

Validation:
- 38 targeted model/reservation/storage/receiving-source tests passed.
- 17 existing delivery tests passed.
- Korean & English dispatch UI at 320/390px: no horizontal overflow; direct edits, send/missing/undo and vehicle loading verified with disposable browser fixtures.
- Korean 390px and English 320px receiving UI: partial/missing/undo/completion, original pickup date and receiving actor verified.
- SQL rollback tests: date boundary, stale revisions, excess quantity, finalization retry, zero receipt closure, unapproved actor, noncake gifts, unchecked-load prevention, unassigned receipt denial, factory write denial, Midland reason and undo all passed.
- No real pickup booking was dispatched or received during testing; all test SQL fixtures rolled back.
- Phone push planning/counts and recipient/device eligibility verified without sending staff test pushes. At verification: Pr@pti123 had no enabled device; Hana had one. Actual device delivery still requires recipient permission.
- The existing five-minute push cron is active; no unrelated notification, ordering, settlement, stock or authentication workflow was replaced.

Live verification: December 18 displayed 8 reserved cakes; December 17 displayed only that date’s walk-in cakes. Equivalent EA/개 individual cake units share one flavor matrix without converting source-order units. Delivery expand/collapse was verified in the authenticated live screen.
