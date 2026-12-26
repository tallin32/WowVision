# Generic Window Navigation

Architecture proposal and Codex handoff · Retail first · 26 December 2026

## First assignment for Codex

Implement **Milestone 1 only** on a new branch in the fork. Read this plan, the repository [conventions](../CLAUDE.md), [graph UI guide](src/developer/graph-ui.md) and [window support rules](src/developer/addon-support.md). Review the current checkout for changes since the [design baseline](https://github.com/wow-vision/WowVision/tree/0c40124176d500e7d12d0944b874332ab3df73fd). Run the existing headless suite before and after the change. Report the commit tested, commands, counts, pre-existing failures and remaining live checks. Do not open an upstream pull request as part of this assignment.

Deliver a read-only frame inspector with an injectable reader, a versioned sanitized snapshot, a Retail diagnostic entry point and headless tests. The first milestone must be testable without a game installation. Leave all normal input, focus, speech and window ownership unchanged. Stop before interactive navigation.

## What the player should experience

Open a merchant and WowVision's existing merchant window works exactly as before. Open an unsupported window such as the Retail spellbook and, when automatic fallback is enabled, hear its title and the first meaningful control. Tab moves between inferred groups. Arrows move among their controls. Search can locate a control by its accessible name. When a supported confirmation dialog opens, it takes precedence. Closing the dialog returns to the same logical item if it still exists.

A dedicated handler remains the default for every window it supports. The fallback should also be useful for examining a partially supported window on request. A player must be able to exit it without sighted assistance or a mouse. An unfamiliar window can be readable while some of its actions remain unavailable.

This feature navigates interface controls. It has no dependency on world navigation, map packages, KeyboardPort, ConsolePort or BlindSlash. All runtime code stays in WowVision's Lua environment. Build the implementation independently using the existing graph framework. No third-party addon source or personal captures belong in this repository.

## Integration points

| Existing component | Responsibility in this design |
|---|---|
| [WindowManager](../core/ui/WindowManager.lua) and [Window](../core/ui/Window.lua) | Reconcile dedicated registrations and active windows before offering a fallback. Track ownership per root and visible lifetime. |
| [UIHost](../core/UIHost.lua) and [graph Host](../core/graph/Host.lua) | Keep the existing window stack, combat behavior, bindings, protected action handling and speech pipeline. |
| [Builder](../core/graph/Builder.lua) and [KeyGraph](../core/graph/KeyGraph.lua) | Emit named stops and rows, or explicit directional edges. Rebuild from a stable snapshot and reconcile focus through the real engine. |
| [ControlId](../core/graph/ControlId.lua), [nodes](../core/graph/nodes.lua) and [Announcer](../core/graph/Announcer.lua) | Produce stable control identities, conventional roles, available actions and localized announcements. |
| [ScrollBox](../core/graph/scrollBox.lua), [type-ahead](../core/graph/typeAhead.lua) and [text entry](../core/graph/textEntry.lua) | Reuse list materialization, search and editing behavior where their contracts fit. Never fake support for an unknown data provider. |
| [Retail manifest](../retail/modules.xml) and [test runner](../tools/headless-tests.lua) | Select client-specific integration through XML. Load pure Lua logic explicitly in the headless runner. |

Keep portable model and ordering logic in shared code, with Retail discovery and lifecycle wiring under `retail/`. Use the project's module, localization and test conventions. Avoid runtime version switches and global changes to how existing screens navigate. Names below describe proposed interfaces.

## Data flow and boundaries

1. A **root resolver** identifies a candidate window and the reason it is eligible. Start with an explicit known root. Later, use panel show and hide notifications and bounded checks of likely top-level containers. Preserve a manual route to windows missed by automatic discovery.
2. A **reader** isolates client API access. Expose small operations for identity, visibility, role, bounds, child enumeration, safe text and state. Return an unavailable reason for missing or restricted properties. Test doubles implement only this boundary.
3. An **inspector** takes a bounded snapshot of one root. Use an iterative walk, a visited set and budgets for depth, nodes and work per update. Record truncation. Never enumerate every frame on each graph render. Discard stale results if the root closes or changes ownership.
4. A **semantic model** groups controls, assigns names and computes a deterministic reading order. Pure functions take plain data. They must run identically inside the addon and under LuaJIT.
5. A **graph adapter** renders the model using existing node factories. Actions refer to short-lived resolver keys in a private live registry. No frame references or callbacks cross the snapshot boundary.
6. An **activation adapter** re-resolves and checks the live target at the time of user input. Use approved WowVision control actions only. An injected test sink records intended actions offline without clicking anything.

### Snapshot version 1

Keep ephemeral live metadata separate from the export. Export only bounded plain tables of strings, booleans and finite numbers. Use dense ordered arrays and explicit status values where a missing field would be ambiguous. The example is synthetic.

```lua
{
    schema = 1,
    client = "retail",
    generation = 7,
    root = "spellbook",
    complete = true,
    nodes = {
        { id = "spellbook", role = "window", order = 1 },
        { id = "spellbook/filter", parent = "spellbook", order = 1,
          role = "button", name = "Filter", nameSource = "control",
          rect = { left = 12, top = 40, width = 80, height = 24 },
          enabled = true, action = "inspect" },
    },
    omissions = {},
}
```

Normalize geometry to a common scale with the origin at the root's upper left and Y increasing downwards. Preserve unknown bounds as unknown. Keep the logical parent, stable sibling order, role, name provenance, visibility, enabled and checked states where readable, permitted capabilities and omission reasons. Reject cycles, duplicate identities, missing parents and invalid numeric ranges on import. Mark incomplete coverage explicitly.

Derive IDs from the root, stable ancestry, control role and verified semantic keys. Prefer logical row keys to widget addresses. A pooled widget reused for another spell is a different control. Use deterministic local ordinals only as a last resort and mark these identities transient. Never use localized display text alone as a persistent identifier.

### Privacy and restricted frames

Inspect only the chosen root. Exclude forbidden subtrees before reading their properties. Use existing project guards for secret values before comparing, formatting or storing them. Skip unknown or unsafe reads. Do not invoke arbitrary hover scripts, execute UI callbacks or focus edit fields to obtain labels.

Export is explicit and off by default. Allowlist safe structural fields and reviewed static labels. Omit all typed text, player identifiers, chat, mail, account details, arbitrary tooltip content and potentially identifying frame names. Replace unsafe labels and keys with deterministic per-capture tokens. Redact before persistence, including error paths. If a label is safely speakable but unsafe to persist, the live label stays in memory. Keep captures bounded under a separate `WowVisionDump.genericWindow` key, preserving other logs. Explain that a reload or normal logout persists the capture. Clearing removes the in-memory capture and the next normal save updates disk.

## Who owns the window?

Ownership is per root. A merchant panel should never suppress discovery of an unrelated unsupported panel. A child of a claimed panel inherits that claim unless it is a distinct modal root. Use an explicit root association where registration names and Blizzard frame names differ. Silence or an empty graph during loading is insufficient evidence of an unsupported window.

| Situation | Required behavior |
|---|---|
| A dedicated handler owns the root | Leave it alone. Do not announce a second window or install a second binding set. |
| The user disabled that handler or delegated it to another addon | Respect the choice. Require an explicit request for generic inspection. |
| A new eligible root has no handler | In automatic mode, wait for the dedicated window checks and a stable visible snapshot, then open one generic screen if useful controls exist. |
| A dedicated handler appears late | Retire the generic screen without hiding the underlying frame. Transfer focus only if identity is reliable. |
| A modal opens | Suspend the underlying screen. Restore its remembered focus after dismissal if still valid. |
| Combat begins, an edit box takes focus or the root becomes restricted | Yield to existing host policy. Invalidate pending actions. Re-evaluate visibility and ownership before resuming. |
| The user dismisses the fallback | Restore the previous focus and suppress automatic reopening until the root closes or the user explicitly reopens it. |
| The root disappears or a scan fails | Release its state and resolver entries. Leave existing window stacks usable. |

Start with manual mode. Offer automatic mode only after validating the ownership rules. Exclude HUD elements, nameplates, toasts, tooltips, objective trackers, cursor overlays and persistent action bars from automatic takeover. Favor a missed window over interrupting movement. Support a global off switch, per-root exclusions and a temporary read-only inspection overlay for a dedicated window. No new default key should conflict with existing game or WowVision bindings.

## Reading order and keyboard behavior

**Logical mode is the default.** Derive named stops from meaningful sections such as a tab strip, item list, details panel and button row. Collapse layout-only wrappers while retaining parent relationships for object review. Within each group, prefer declared list order. Otherwise, cluster by vertical overlap and sort rows top to bottom, then controls left to right for left-to-right layouts. Use stable sibling order and ID for ties. Preserve controls with missing geometry in a deterministic linear list. Every eligible control must be reachable through the standard commands.

**Spatial mode is optional.** Within a stop, compare candidates in the requested direction. Prefer overlap on the perpendicular axis, then nearest edge distance, lateral offset and stable ID. Keep a linear next and previous traversal for irregular layouts and overlapping controls. Avoid quadratic work on every keystroke by indexing rows or caching neighbors per generation.

**Object review** follows parent, first child and adjacent sibling relationships. It can inspect noninteractive headings and recover a control omitted by heuristics. Review has its own cursor. Moving it never clicks, edits or moves game focus. An explicit command returns to the focused control.

Use existing rebindable actions for Tab and Shift+Tab, arrows, Home and End, type-ahead, Space for tooltips, Enter and Backspace for supported clicks, Shift+F10 for actions, Ctrl+Tab for windows and Escape to leave. Preserve native text entry. Before enabling activation, guarantee that a keypress can dispatch at most one action. Never infer a click solely from a rectangle or label.

### Naming and state

Prefer a reviewed override, the control's own text, an explicitly associated label, a safe semantic name or tooltip title, then an unambiguous nearby label in the same group. Fall back to a useful sanitized frame name or a localized role and ordinal. Record the chosen source. Disambiguate duplicate names with group context. Never use a guessed name to authorize an action. Announce disabled and selected states separately. Avoid repeating unchanged labels on refresh.

### Dynamic content and cost

Invalidate affected subtrees on show, hide, layout and data changes. Coalesce bursts. Render the last complete generation until the next is ready, but block actions on obsolete targets. Restore focus by logical ID, then a surviving neighbor in the same stop, then a predictable first control. Verify identity again after scrolling. For a virtualized list, use an understood data provider or announce that only currently materialized rows are available.

Measure nodes visited, scans per change, render cost and focus recovery. Require zero full-tree scans during idle updates and zero additional frame reads during pure graph rendering. Test large synthetic windows and count operations in CI. Establish timing budgets from actual client traces. On budget exhaustion, report partial coverage once and keep navigation responsive.

## Diagnostics, replay and regression tests

Proposed commands use the existing WowVision command registry. Check for collisions before registering. Keep routine capture silent and speak a short status on explicit requests.

| Proposed command | Effect |
|---|---|
| `/wv generic inspect` | Inspect one unambiguous eligible open root. If ambiguous, report candidate identifiers for explicit selection. |
| `/wv generic inspect <id>` | Inspect a validated candidate from the current list. Never evaluate user-supplied Lua or arbitrary object paths. |
| `/wv generic status` | Report selected root, generation, node and omission counts and capture status. |
| `/wv generic export` and `/wv generic clear` | Store the latest sanitized snapshot or clear this feature's saved diagnostics. |
| `/wv generic browse` | Open manual navigation on the chosen root from milestone 2 onward. |

For interactive replay, record an opt-in bounded sequence of sanitized snapshots, root changes, action names, logical focus IDs, expected announcements by localization key, proposed activations and reasons for rejection. Include schema, client build, addon revision, settings, ordering policy version, sequence numbers and dropped ranges. Never log literal keystrokes or text entry. If type-ahead depends on private text, recreate it with a synthetic query and label.

Replay recorded external inputs through the real graph engine with a deterministic clock and a recording action sink. Derive control order, focus and output anew. Compare against observations and report the first divergence with its generation, input, expected and actual state. Reject unknown schemas, incomplete input spans and unsafe values as blocked cases. Never execute an imported SavedVariables file. Use a bounded data-only reader or manually reconstruct a synthetic fixture.

To promote a failure, reduce the input sequence, replace identifying content and assert the desired outcome independently of the old trace. For example, a row changes from spell A to spell B between focus and Enter. A faithful reproduction can match the old wrong click. The regression must require zero clicks until focus is re-established. Demonstrate failure before the correction and success afterward. Commit only reviewed synthetic fixtures.

## Milestones and acceptance criteria

### 1. Read-only inspection and export

Implement the reader contract, snapshot validator, sanitizer, synthetic fixtures, explicit Retail inspection and diagnostic commands through export and clear. Support one known candidate such as the visible Retail spellbook and an injectable root for tests. Verify real frame identifiers against available source or document them as pending confirmation. Provide a keyboard-only smoke test with expected announcements, including the no-window case.

- Run synthetic fixtures for nested groups, duplicate captions, unnamed buttons, hidden children, unavailable geometry, disabled controls and a recycled row. Assert exact expected structure and stable IDs across equivalent snapshots.
- Use spy readers that fail on any forbidden descendant read, edit-value read, action, focus change or binding mutation. Assert zero such calls. Seed synthetic private strings and prove they are absent from the sanitized export and diagnostic errors.
- Exercise cyclic input, malformed records, oversized trees and a root disappearing during capture. Verify bounded termination and explicit omissions. Preserve unrelated saved diagnostics on export and clear.
- Add tests to the existing headless harness. Provide a brief decision log, a sanitized sample and test results. A missing live client leaves the live smoke check pending. It need not delay offline work.

### 2. Manual navigation

Build one graph screen from the snapshot. Add logical navigation, grouping, label resolution, search, object review and dismissal. Keep activation disabled until its separate checks pass. Exercise the real Builder and KeyGraph with a two-column spellbook, a nested character panel and a sparse talent grid. Assert exact traversal order, no unreachable controls, reliable reverse traversal and stable focus after inserts, deletes and refreshes.

### 3. Ownership and automatic fallback

Integrate with window detection behind an opt-in setting. Test a dedicated merchant alongside an unsupported window, late dedicated registration, explicit module disablement, popups, repeated show events, dismissal and combat transitions. Assert one owner per root, no double speech, no stolen movement keys and no residual bindings after close. Test the manual override independently.

### 4. Activation, scrolling and spatial navigation

Enable only verified control actions through the host. Test stale targets, recycled rows, blocked actions, editing, protected controls, overlapping rectangles, unsupported providers and navigation to an off-screen logical row. Prove a wrong action cannot fire after a refresh. Document which roles remain read-only. Confirm real click behavior and combat transitions in Retail before enabling corresponding actions by default.

### 5. Replay, tuning and upstream review

Add trace replay and fixture promotion, optional user labels scoped to reliable identities, performance reports and user documentation. Validate against at least one dedicated window and two unsupported windows on the current Retail build. Record observed gaps and prepare small independently reviewable changes. Keep other clients' loading and default bindings unchanged.

## Verification and handoff

Run from the repository root with LuaJIT installed. Use the project's [headless runner](../tools/headless-tests.lua) and [graph tests](../core/graph/tests.lua). Add new suites to the runner explicitly and confirm that their names and counts appear. A green run that omits the new suite does not establish coverage.

```sh
luajit tools/headless-tests.lua
luajit tools/headless-tests.lua -v
```

Lua 5.4 is a useful secondary run. Plain Lua 5.1 has different `xpcall` argument handling and cannot replace LuaJIT for this suite. Do not require game assets, maps, an account or a connected client for synthetic tests. Report an unavailable runtime as blocked. Compare any baseline errors against the same interpreter and checkout.

For live acceptance, record the client build, locale, UI scale, open panels, other input addons and whether combat was active. Reproduce with a dedicated window first, then an unsupported panel. Check speech, focus return, escape paths and normal game movement. Use only synthetic or sanitized evidence in public reports. Keep separate results for headless behavior, live discovery and actual activation.
