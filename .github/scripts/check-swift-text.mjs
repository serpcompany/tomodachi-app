// Fails when a Swift string literal contains Japanese (kana, kanji, full-width forms). Tomo's words belong in
// the target pack (Resources/languages/<id>.json) and interface text in ui.<id>.json, so switching the language
// pair switches every word (docs/languages.md). A literal that isn't shown text (a debug label, a "？" being
// matched) can stay: end its line with `// text-ok: <why>`.
//
// Also fails when Swift writes a time of day (a `timeStyle`, `.hour()`, `style: .time`, `time: .shortened`, an
// `.hourAndMinute` picker or a format with hours in it, on its line or the next) with no `tomoClockLocale` within a few lines: every time a
// learner sees is in the learner's language on the device's own 12- or 24-hour clock (#197). One that isn't a
// learner's time (a debug log, a drawing of the system's own clock) can stay: end its line with `// clock-ok: <why>`.
//
// Also fails unless the iPhone Lock Screen's inline widget (TomoWidgetFace.swift's `.inline` case) draws
// `glance.inline` and nothing else: TomoGlance.fitsBesideTheDate measures that Text against the room beside the date,
// so anything else drawn there would go unmeasured and could be cut off again (#247). And unless the iPhone's widget
// (TomoWidgets.swift) gives the inline family that face, in exactly one `case .accessoryInline: .inline`, and puts
// no modifier on the face but its `containerBackground`, which would change what's drawn beside the date unmeasured.
//
// Also fails unless every glance the iPhone's widget provider shows (TomoWidgets.swift: its placeholder, snapshot,
// timeline and gallery text) is `TomoGlance.forWidgets`, whose fallbacks TomoGlance.selfTest checks: a glance of its
// own (`.placeholder`, a bare load) showed a blank widget before the app had run (#249).
//
// Also fails unless the Lock Screen card and the Dynamic Island (TomoVisitLiveActivity.swift) read the app's glance
// only through `TomoGlance.onTheCard`, in one place, and draw its `line`, never `back` or a time of their own:
// onTheCard is what TomoGlance.selfTest checks says no "tomorrow" and turns ready when Tomo's back (#320).
import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

process.chdir(fileURLToPath(new URL("../../", import.meta.url)));

const JAPANESE = /[぀-ヿ㐀-鿿＀-￯]/;
const LITERAL = /"(?:[^"\\]|\\.)*"/g;
const TIME_OF_DAY =
  /\btimeStyle\b|\.hour\(|style:\s*\.time\b|time:\s*\.(?:shortened|standard|complete)\b|\.hourAndMinute\b|(?:dateFormat\s*=|FromTemplate\()\s*"[^"]*[HhjkK]/;
const FORMAT_SPLIT = /(?:dateFormat\s*=|FromTemplate\()\s*$/; // the format is on the next line
const HOURS_FORMAT = /^\s*"[^"]*[HhjkK]/;
const CLOCK_NEAR = 12; // lines either side: a formatter's locale, or a view's .environment(\.locale, …)
const files = execFileSync("git", ["ls-files", "--", "*.swift"], { encoding: "utf8" })
  .split("\n")
  .filter(Boolean);

const failures = [];
const clockFailures = [];
for (const path of files) {
  const lines = readFileSync(path, "utf8").split("\n");
  lines.forEach((line, index) => {
    const code = line.replace(/\/\/.*$/, "");
    if (!line.includes("// text-ok:")) {
      for (const literal of code.match(LITERAL) ?? []) {
        if (JAPANESE.test(literal)) failures.push(`${path}:${index + 1}: ${literal}`);
      }
    }
    const next = (lines[index + 1] ?? "").replace(/\/\/.*$/, "");
    const writesTime = TIME_OF_DAY.test(code) || (FORMAT_SPLIT.test(code) && HOURS_FORMAT.test(next));
    if (writesTime && !line.includes("// clock-ok:")) {
      const near = lines.slice(Math.max(0, index - CLOCK_NEAR), index + CLOCK_NEAR + 1);
      if (!near.some((l) => l.replace(/\/\/.*$/, "").includes("tomoClockLocale("))) {
        clockFailures.push(`${path}:${index + 1}: ${line.trim()}`);
      }
    }
  });
}

if (failures.length > 0) {
  failures.forEach((failure) => console.error(failure));
  console.error(
    "\nJapanese text in Swift. Put Tomo's words in the target pack (Resources/languages/<id>.json) and interface" +
      "\ntext in ui.<id>.json. If the literal isn't shown text, end the line with `// text-ok: <why>`.",
  );
}
if (clockFailures.length > 0) {
  clockFailures.forEach((failure) => console.error(failure));
  console.error(
    "\nA time of day written without tomoClockLocale (TomoGame.swift): use tomoTime, or give the formatter or the" +
      "\nview tomoClockLocale(<learner id>). If it isn't a time a learner sees, end the line with `// clock-ok: <why>`.",
  );
}
const INLINE_WIDGET = "TomoCore/Sources/TomoCore/TomoWidgetFace.swift";
const WIDGETS = "ios-demo/Tomodachi/Widgets/TomoWidgets.swift";
const INLINE_DRAWS = "glance.inline";
const inlineFailures = [];
{
  const lines = readFileSync(INLINE_WIDGET, "utf8").split("\n");
  const starts = lines.flatMap((line, index) => (/^\s*case \.inline:\s*(\/\/.*)?$/.test(line) ? [index] : []));
  if (starts.length !== 1) inlineFailures.push(`${INLINE_WIDGET}: ${starts.length} \`case .inline:\` on a line of its own, not one`);
  for (const start of starts) {
    const body = [];
    for (const line of lines.slice(start + 1)) {
      if (/^\s*(case\b|default:|\})/.test(line)) break;
      const code = line.replace(/\/\/.*$/, "").trim();
      if (code) body.push(code);
    }
    if (body.join(" ") !== INLINE_DRAWS) {
      inlineFailures.push(`${INLINE_WIDGET}:${start + 1}: the inline widget draws \`${body.join(" ")}\``);
    }
  }
}
const INLINE_CASE = /^\s*case \.accessoryInline: \.inline\s*$/;
const FACE_BODY = [
  "let face = TomoWidgetFace(glance: glance, family: Self.face(family))",
  "face.containerBackground(for: .widget) { face.background }",
];
{
  const code = readFileSync(WIDGETS, "utf8").split("\n").map((line) => line.replace(/\/\/.*$/, ""));
  const cases = code.flatMap((line, index) => (/\bcase\b[^:]*\.accessoryInline\b/.test(line) ? [index] : []));
  const faces = code.flatMap((line, index) => (/\.inline\b/.test(line) ? [index] : []));
  if (cases.length !== 1 || !INLINE_CASE.test(code[cases[0]]) || faces.length !== 1 || faces[0] !== cases[0]) {
    inlineFailures.push(
      `${WIDGETS}: the inline family's face is set by ${cases.map((i) => `\`${code[i].trim()}\` (line ${i + 1})`).join(", ") || "nothing"}` +
        ` and \`.inline\` is on ${faces.length} lines, not one \`case .accessoryInline: .inline\``,
    );
  }
  const view = code.findIndex((line) => /^struct TomoWidgetView\b/.test(line));
  const start = view < 0 ? -1 : code.findIndex((line, index) => index > view && /^\s*var body: some View \{\s*$/.test(line));
  const body = [];
  for (const line of start < 0 ? [] : code.slice(start + 1)) {
    if (/^\s{4}\}\s*$/.test(line)) break;
    if (line.trim()) body.push(line.trim());
  }
  if (body.join("\n") !== FACE_BODY.join("\n")) {
    inlineFailures.push(`${WIDGETS}:${start + 1}: TomoWidgetView's body is \`${body.join(" ")}\`, not the face with only its containerBackground`);
  }
}
if (inlineFailures.length > 0) {
  inlineFailures.forEach((failure) => console.error(failure));
  console.error(
    `\nThe Lock Screen's inline widget must draw \`${INLINE_DRAWS}\` and nothing else: TomoGlance.fitsBesideTheDate` +
      "\nmeasures that Text beside the date (#247), and the iPhone's widget gives the inline family that face" +
      "\n(`case .accessoryInline: .inline`) with no modifier but its containerBackground. Change what it says in" +
      "\nTomoGlance.inline, where it's measured.",
  );
}

const WIDGET_GLANCE = "TomoGlance.forWidgets";
const WIDGET_SITES = [
  ["the gallery text", /^\s*\.description\(TomoGlance\.forWidgets\.about\)\s*$/],
  ["the placeholder", /^\s*func placeholder\(in context: Context\) -> TomoEntry \{ TomoEntry\(date: \.now, glance: TomoGlance\.forWidgets\) \}\s*$/],
  ["the snapshot", /^\s*completion\(TomoEntry\(date: \.now, glance: TomoGlance\.forWidgets\)\)\s*$/],
  ["the timeline", /^\s*let glance = TomoGlance\.forWidgets\s*$/],
];
const widgetFailures = [];
{
  const code = readFileSync(WIDGETS, "utf8").split("\n").map((line) => line.replace(/\/\/.*$/, ""));
  code.forEach((line, index) => {
    const at = `${WIDGETS}:${index + 1}:`;
    for (const [use] of line.matchAll(/TomoGlance\s*\.\s*\w+/g)) {
      if (use !== WIDGET_GLANCE) widgetFailures.push(`${at} \`${use}\``);
    }
    for (const [use] of line.matchAll(/(?<![\w)\]?!])\.(?:placeholder|neverOpened|newTomo|shown|savedData|load)\b/g)) {
      widgetFailures.push(`${at} \`${use}\``);
    }
    if (/\bTomoGlance\s*\(/.test(line)) widgetFailures.push(`${at} a TomoGlance made here`);
  });
  for (const [site, pattern] of WIDGET_SITES) {
    const found = code.filter((line) => pattern.test(line)).length;
    if (found !== 1) widgetFailures.push(`${WIDGETS}: ${site} reads ${WIDGET_GLANCE} ${found} times, not once`);
  }
}
if (widgetFailures.length > 0) {
  widgetFailures.forEach((failure) => console.error(failure));
  console.error(
    `\nThe widgets show only \`${WIDGET_GLANCE}\` (TomoGlance.shown, checked by TomoGlance.selfTest): their placeholder,` +
      "\nsnapshot, timeline and gallery text. A glance of their own showed a blank widget before the app had run (#249).",
  );
}

const CARD = "ios-demo/Tomodachi/Widgets/TomoVisitLiveActivity.swift";
const CARD_READ = /^\s*context\.state\.glance\.onTheCard\(at: \.now, stale: context\.isStale, round: context\.state\.round != nil\)\s*$/;
const cardFailures = [];
{
  const code = readFileSync(CARD, "utf8").split("\n").map((line) => line.replace(/\/\/.*$/, ""));
  const reads = code.flatMap((line, index) => (/\bstate\.glance\b/.test(line) ? [index] : []));
  if (reads.length !== 1 || !CARD_READ.test(code[reads[0]])) {
    cardFailures.push(
      `${CARD}: the card reads its glance on ${reads.map((i) => `line ${i + 1} (\`${code[i].trim()}\`)`).join(", ") || "no line"},` +
        " not once through `context.state.glance.onTheCard(at: .now, stale: context.isStale, round: context.state.round != nil)`",
    );
  }
  code.forEach((line, index) => {
    if (/\.back\b|\.backInline\b|\.at\(/.test(line)) cardFailures.push(`${CARD}:${index + 1}: \`${line.trim()}\``);
  });
  if (code.filter((line) => /^\s*Text\(glance\.line\)\s*$/.test(line)).length !== 1) {
    cardFailures.push(`${CARD}: the card's resting line isn't one \`Text(glance.line)\``);
  }
}
if (cardFailures.length > 0) {
  cardFailures.forEach((failure) => console.error(failure));
  console.error(
    "\nThe Lock Screen card reads the app's glance only through TomoGlance.onTheCard and draws its `line`, which" +
      "\nTomoGlance.selfTest checks never says \"tomorrow\" and turns ready when Tomo's back (#320).",
  );
}

if (failures.length > 0 || clockFailures.length > 0 || inlineFailures.length > 0 || widgetFailures.length > 0 ||
    cardFailures.length > 0) {
  process.exit(1);
}
console.log(
  `${files.length} Swift files, no language-specific text in string literals, every time of day on tomoClockLocale,` +
    ` the inline widget draws ${INLINE_DRAWS}, the widgets show ${WIDGET_GLANCE}, the card reads TomoGlance.onTheCard.`,
);
