# XmlSupport XXE consolidation — iOS (mirror cycle 453, STAGED)

Source: Android PR #90, merge `f089254e`, commit
`90d3ee76d7a34545a2f6ca1fe463cf3372dbcfc0` (7 files
+341/-172, read exactly via PAT `gh.py`, STATUS 200).
New `core/util/XmlSupport.kt`: disallow-doctype-decl=true,
external-general/parameter-entities=false,
expandEntityReferences=false; direct-children-only
`childElements`/`firstChildByTag`/`childElementsByTag`
(null parent → empty/nil); `escapeXml` escapes `&<>`
always, `"'` only with `escapeQuotes=true`. Rewired Llsd,
Login grid-info, XmlRpc, ColladaToGltfConverter,
MeshUploadEncoder. `XmlSupportTest` (+221, 7 tests) pins
per-surface XXE rejection, grid-info nil fallback (XXE +
non-XML HTML), Collada error wrapping, traversal, escapes.

## iOS disposition (audit 2026-12-11, head 22510a82)

| Surface | iOS state |
|---|---|
| Collada convert | **Credited** — `ColladaToGltfConverter.swift:94-99` DOCTYPE/ENTITY pre-scan (8192-byte prefix, uppercased) → `conversionFailed("Invalid Collada (.dae) XML: …")`; `XmlElement.parse:657-661` pins `shouldResolveExternalEntities=false`; unresolved entity = error `:698-700` |
| Mesh upload Collada | **Credited** — `MeshUploadEncoder.swift:167-168` same pre-scan → `malformedMesh`, same `XmlElement.parse` |
| Traversal | **Credited** — `XmlElement.firstChild/children(named:)` direct-children-only; `descendants(named:)` is the explicit recursive walk |
| LLSD-XML (Poser) | **Gap, staged fix** — `Poser.swift:600` `XMLParser(data:)` unpinned, no pre-scan; shell's one LLSD reader (`linkpoint-pose`, per-account `.llsd.xml` files). Patch routes through `XmlSupportPolicy.hardenedParser`, nil on forbidden declaration (reader's existing malformed result; Android Llsd throws instead — contract difference preserved, not flattened) |
| XML-RPC | **No shell surface** — core/base-owned; pins recorded in policy (XXE → "…not valid XML"; default-mode escape for method/keys/strings) |
| Grid-info | **No shell parser** — `CachingHttp.swift:128` only cache-excludes `get_grid_info`; pins recorded (XXE/HTML → nil fallback) |
| XML writing/escape | **No shell writer** — `escapeXml` staged as pinned contract for the first one |

## Honest limits

- Foundation `XMLParser` has no disallow-doctype switch;
  pre-scan + `shouldResolveExternalEntities=false` +
  unresolved-entity-failure is the translation.
- Collada's 8192-byte prefix scan could be outrun by a
  >8 KiB prolog comment/PI before DOCTYPE. The staged
  `hardenedParser` scans whole data (pose records small).
  Widening Collada's scan is a landing decision.
- Base untouched (U-67 in flight); no macOS code copied
  (iOS parameters: touch, single-window, safe areas,
  strict lifecycle). No Xcode — UNVERIFIED-ON-APPLE.
