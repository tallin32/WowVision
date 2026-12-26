# Generic window inspection: Milestone 1

This implements only read-only inspection and explicit diagnostic export. No graph screen, navigation, automatic discovery, window ownership integration, activation, input bindings, focus changes or hover callbacks are installed. The Retail TOC alone loads the diagnostic command; `retail/modules.xml` is also shared by WoW: Forever and deliberately does not load this integration. Other client manifests retain their behavior.

## Decisions and boundaries

- `core/genericWindow/snapshot.lua` owns schema 1 validation and data-only copying. `inspector.lua` owns the injectable reader contract and iterative traversal. `retail/genericWindow.lua` supplies the guarded frame reader and the existing command registry integration. The headless runner loads both shared files, the actual Retail module against a minimal stand-in, and all three new suites explicitly.
- The only candidate identifier is `spellbook`, resolved directly to `PlayerSpellsFrame`. The global and its coverage of the current Retail spellbook are pending live-client confirmation. No third-party addon source, game assets or personal captures were used. Arbitrary object paths and Lua expressions are never resolved.
- The reader exposes permission, visibility, verified semantic identity, role, physical bounds, static label key, enabled/checked state and bounded children. It has no text-value, hover, script execution, action, focus or binding operation. Permission is checked before any other frame property; missing, refused or secret permission fails closed. Hidden and forbidden subtrees are pruned. API failures lose their original error text and become fixed omissions.
- Arbitrary text is deliberately never sampled in this milestone, even if it could be spoken safely. Static labels are a reviewed allowlist (`Spellbook`, `Close`); all other names become `label-N`. Edit values, tooltips, frame names, player data and captions are not read. This conservative naming policy does not attempt Milestone 2's accessible-name inference. Frame children are inspected; font-string/texture regions are not enumerated. Missing data remains explicit (`unknown` state or geometry); partial coverage is reported.
- IDs use root, ancestry, role and verified semantic keys, mapped to opaque tokens held only in the inspector. Equivalent snapshots in the same inspector retain stable keys. A recycled semantic row gets a new ID; duplicate captions do not affect identity. Duplicate identities within an ancestry/role are omitted. There is no assumption that a frame address identifies a pooled row. Unkeyed controls and descendants of transient ancestors are marked transient and receive new IDs on recapture. Retail currently verifies only the root identity, so all discovered child identities are transient.
- Coordinates are physical UI units (`GetEffectiveScale` applied), relative to the root's upper-left corner, with Y increasing down. Unknown or invalid geometry is preserved as unknown; nothing is placed at an invented coordinate.
- Limits: 512 examined frames, depth 32, 128 children per frame, 128 recorded omissions (the last record reports omission overflow) and 32 examined entries per `step`. Depth-first traversal is iterative, with a bounded frontier and visited set. Retained semantic key metadata is capped at 4,096 entries; subsequent keys become transient. The explicit diagnostic command completes one hard-bounded capture synchronously; the begin/step API also supports incremental callers. No idle scans or per-render reads are registered.
- The validator rejects unknown fields, metatables, functions, unsafe labels/IDs, malformed arrays, missing parents, cycles, duplicate IDs/sibling orders, nonfinite geometry and invalid ranges. It accepts only parent-before-child records and emits the fixed error `invalid snapshot`. Sanitization validates and deep-copies this allowlist; it rejects unsafe imports rather than trying to repair them. Never execute an imported SavedVariables file.
- A closed, replaced, hidden or restricted root invalidates the selected generation before export/status. A root disappearing mid-capture discards all partial nodes. Snapshot tables contain no frames, callbacks or references to the live identity map.
- `WowVisionDump.genericWindow` is written only by explicit export. Other diagnostics survive export and clear. A prior persisted capture remains until replaced or cleared; status describes whether the current selected generation was exported. Reload or normal logout persists SavedVariables. Clear removes the in-memory capture and the next normal save updates disk. There is no automatic persistence or capture history.
- No `generic` command collision was found. Runtime messages use the existing locale fallback through the module locale table. The locale submodule is unchanged: translated strings require the separately merged locale PR prescribed by the development guidance; no upstream submission is included here.

## Offline acceptance

The baseline checkout is `7ce3af3dc04fe9d26251af8d3ade1863ba694b2e`; its only diff from design baseline `0c40124176d500e7d12d0944b874332ab3df73fd` was the navigation proposal. Baseline: 1,681 passed, zero failed, using LuaJIT 2.1 built from `b82d612fe6d4d9901e63cb9fb9d7ddd201b03180`. No pre-existing failures were observed.

From `/workspace/WowVision`, with `/workspace/tooling/LuaJIT/src` on PATH:

```sh
luajit tools/headless-tests.lua
luajit tools/headless-tests.lua -v
luajit tools/headless-tests.lua GenericWindowInspection -v
luajit tools/headless-tests.lua GenericWindowRetail -v
luajit tools/headless-tests.lua GenericWindowBounds -v
```

The post-change full suite passes 1,701 tests, zero failed: `GenericWindowInspection` adds 14 tests and `GenericWindowRetail` adds four; `GenericWindowBounds` adds two. The PR records the final tested commit. No tests were skipped or marked expected-failure in these new suites. Lua 5.4 was not installed or run; it is optional and does not replace LuaJIT.

The synthetic tests assert exact nested structure, duplicate captions, unnamed controls, hidden descendants, unavailable geometry, disabled/checked states, stable IDs and recycled semantic rows. Spy readers and fake Retail frames assert no forbidden descendant properties, typed values, frame names, scripts, tooltips, clicks, focus operations or binding mutations are read/called. Seeded private strings and API errors are absent from snapshots and diagnostic messages. Malformed, cyclic, nonfinite, sparse and oversized inputs terminate with fixed errors or explicit omissions. Node/depth/child/work limits, root disappearance during/following capture, opt-in deep-copied export, clear and preservation of unrelated diagnostics are covered. The actual registered command is exercised against fake Retail APIs, including secret/refused guards and scale normalization.

A reviewed, entirely synthetic schema 1 sample is in [generic-window-sample.lua](generic-window-sample.lua). It is illustrative plain data, not a personal capture or an importer.

## Live Retail validation — pending

There is no WoW client in this cloud environment. The following checks were not run and are not established by the offline tests. Record client build, locale, UI scale, open panels, other input addons and combat status before running them. Use only sanitized evidence in reports.

Keyboard-only smoke procedure, expected English fallback speech:

1. With the spellbook closed, type `/wv generic inspect`: `Generic inspection: no visible candidate.` Type `/wv generic status`: `Generic inspection: no capture.`
2. Open a dedicated merchant window with normal game controls. Verify its existing announcements, focus and navigation still work. Run the inspector with the spellbook closed: the merchant is not taken over and the no-candidate message is spoken. Close the merchant normally.
3. Open the Retail spellbook using its configured game key. Type `/wv generic inspect spellbook`: `Generic inspection: spellbook, generation N, X nodes, Y omissions.` Verify `PlayerSpellsFrame` is the correct root on this build. Counts depend on visible/materialized frames; omissions are expected for hidden children and unavailable properties. Status should end in `not exported`.
4. Type `/wv generic export`: `Generic inspection: exported. Reload or normal logout saves the capture to disk.` Status should end in `exported`. Inspect only this sanitized saved key after a reload. Confirm all other diagnostics survived. Do not commit an unreviewed capture.
5. Recapture and close the spellbook with the game's normal key/Escape. Type `/wv generic export`: `Generic inspection: no capture.` Verify normal movement, focus, speech, Escape and dedicated windows are unchanged. There is no generic screen to dismiss.
6. Type `/wv generic clear`: `Generic inspection: cleared. The next normal save updates disk.` Reload normally; confirm only this diagnostic capture has been removed.
7. Repeat the read-only checks with a text field focused and in combat. Verify no typed values are captured, no bindings or focus change, and restricted roots fail closed without Lua errors. Export should contain only the reviewed label/static structure described above.

Actual activation, ownership fallback, interactive navigation and focus restoration for generic screens are out of scope until later milestones. Do not infer that those capabilities work from these results.
