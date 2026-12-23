# Session 1808 (iOS) - shape-XML export half

CI: 4cf23918 pending x3; 2c97053a Lint failure,
Appetize/Swift Lint cancelled; afc18b63 Lint failure,
Swift Lint/Appetize queued. Android 4da7d291..4c341712
ahead1 (LinkpointIcons migration, no iOS contract).

Chunk: the export half owed since s1807 landed the
import codec. ShapeXmlCodec.exportXml mirrors Android
ShapeXmlCodec.exportXml @4c341712: linden_genepool 1.0
document, one param row per shape slider, value =
byte/255 mapped into the spec range and clamped
(Android wireWeight), u8 = rounded normalized byte,
%.6f en_US_POSIX with near-zero/-0 normalized to
0.000000, archetype name CR/LF-flattened, trimmed,
blank -> "My Shape", name/label escaped with quotes
(XmlSupportPolicy.escapeXml escapeQuotes). Short
visualParams pad to 249: Android pads from wire-table
defaults, iOS from each slider's defaultNormalized
byte (table is caller-supplied here). Rows emit in
supplied-table order; duplicate ids and out-of-bounds
paramIndex rows skip (Android map/extract semantics).
3 XCTest: export->import round trip with escaping,
short-pad defaults + blank name, duplicate/OOB skip.

UNVERIFIED-ON-APPLE (no Xcode; swift_balance + replica).
Catch-up: XML file picker / apply-to-draft caller +
export share/save caller, catalog resolver wiring,
hover signed-metres, wizard rootView placement, scene
adapter/hooks, on-device.
Mirror out: macOS export half at its gate.
