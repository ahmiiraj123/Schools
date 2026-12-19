# No-reload freshness for Schools panels

This module is a read-only scheduling and freshness guard. It is not a realtime transport and **nothing changes in a panel until that panel is connected**. It makes no network calls on its own, does not submit forms, does not acquire or store session credentials, and uses no sockets.

## Connect one view

Use existing tenant-scoped read RPCs and a small renderer. Do **not** call the whole workspace render/router, replace the entire form, or register the coordinator as a write path. Bind each read to the captured school and view filters. If access changes or the account signs out, clear private UI with the existing workspace cleanup and stop the coordinator.

```js
const live = createWorkspaceFreshness({
 getScope: () => signedInPanelStillActive()
  ? {schoolId: currentSchoolId(), accountId: currentAccountId(), viewKey: activeViewKey()}
  : null,
 mayRefresh: () => signedInPanelStillActive() && panelCanRepaintNow(),
 read: async ({scope, signal}) => {
  // The adapter must bind these captured scope fields to its authorized,
  // read-only RPC and make sure the account is still the current account.
  const data = await readScopedSummary(scope, {signal});
  return {stamp: summaryRevision(data), data};
 },
 apply: ({scope, data}) => {
  if (!signedInPanelStillActive() || !panelCanRepaintNow()) return false;
  paintSummaryOnly(scope, data);
 }
});
live.start();
live.seed(summaryRevision(alreadyRenderedSummary)); // optional
// On branch/filter/role/view changes:
live.syncScope();
// After user-initiated Save finishes or a form/modal closes, with no edits:
live.requestRefresh('change');
// On signing out or leaving this mounted panel:
live.stop();
```

* `getScope` is synchronous and returns null when there is no active view, otherwise `{schoolId,accountId,viewKey}`. Pass opaque identifiers/keys, never an access token, credentials, or user-entered text. Add branch, filters, role/view and a relevant authorization generation to `viewKey` so changed scope discards prior work. The coordinator strips other properties.
* `mayRefresh(scope)` must explicitly return `true` to read and to apply. Gate on loaded data, no dirty fields, no focused/active editor that would be disrupted, no open modal/form, no upload/export/save, and whichever narrow conditions the view needs. Return false by default. The root lifecycle still owns scope cleanup. Recheck before repaint if the adapter has additional rules.
* `read({scope, signal, reason})` returns `{stamp,data}`. Only use authorization-scoped **reads**; calendar or summary RPCs often use HTTP POST but their operation must be read-only. A stamp is an opaque stable 1–512 character string: a server revision is best; otherwise use a stable serialization of the small rendered counts. Do not stamp with the current clock or a random number. Forward the signal to the existing authorized transport when supported. If the app combines it with its existing timeout, use `AbortSignal.any` when available; the coordinator also rejects late responses without transport abort.
* `apply({scope,data,reason,stamp})` is synchronous; return false if not applied. Do not queue a deferred DOM update. Equal stamps do not repaint; if available, seed the stamp of the already rendered baseline to avoid repainting on first poll. Do not put tokens, personally identifying row content, or sensitive records in a revision.
* `start()`, `stop()`, `syncScope()`, `seed(stamp)`, `requestRefresh(reason)` are safe to call from the view lifecycle. An explicit change can request an early refresh, coalesced and throttled. Record state is not retained after stop or scope transition. Only the latest valid foreground result can apply.
* After its first eligible check, the default poll interval is 30 seconds and backs off up to 120 seconds when unchanged or failing, and is suspended in hidden/offline tabs. Focus, return to visibility, and reconnection prompt a coalesced foreground read. A read has a 12-second coordinator deadline. Cleanup cancels timers, aborts work, removes listeners, and rejects stale completions. The default minimum gap between reads in the same scope is 2.5 seconds.

Do not say a panel updates without reload until its authorized read and narrowly safe repaint are connected and verified. Pending-count badges are a useful first adapter; draft editors need a separate, explicit clean-state contract before enabling refresh.
