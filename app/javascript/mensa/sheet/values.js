// The sheet's values: text as typed or pasted in, the values of the JSON, and
// tab-separated text as Excel copies it. No DOM, so it can be tested in Node.

export const BUILT_IN_TYPES = ["text", "long_text", "number", "date", "choice", "boolean"]

const SEPARATORS = {
  nl: { decimal: ",", group: "." },
  en: { decimal: ".", group: "," }
}

const BOOLEANS = {
  nl: { true: "ja", false: "nee" },
  en: { true: "yes", false: "no" }
}

const TRUE_WORDS = ["1", "true", "yes", "y", "ja", "j", "waar", "x"]
const FALSE_WORDS = ["0", "false", "no", "n", "nee", "onwaar"]

// Other locales fall back to the en patterns.
function language (locale) {
  const code = String(locale || "en").toLowerCase().split(/[-_]/)[0]
  return SEPARATORS[code] ? code : "en"
}

// Formatters are costly to make: one per language and options, kept.
const FORMATTERS = new Map()

function formatter (kind, lang, options) {
  const key = `${kind}:${lang}:${JSON.stringify(options)}`
  if (!FORMATTERS.has(key)) FORMATTERS.set(key, new Intl[kind](lang, options))
  return FORMATTERS.get(key)
}

function escapeRegExp (text) {
  return text.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")
}

const NUMBER_PATTERNS = {}

// A space (also a non-breaking one) works as a thousands separator, between groups of 3 only.
function numberPattern (lang) {
  if (!NUMBER_PATTERNS[lang]) {
    const d = escapeRegExp(SEPARATORS[lang].decimal)
    const g = escapeRegExp(SEPARATORS[lang].group)
    NUMBER_PATTERNS[lang] = new RegExp(`^[+-]?(?:\\d{1,3}(?:(?:${g}|[ \\u00a0\\u202f])\\d{3})+|\\d+)?(?:${d}\\d+)?$`)
  }
  return NUMBER_PATTERNS[lang]
}

function parseNumber (text, locale) {
  const lang = language(locale)
  const { decimal, group } = SEPARATORS[lang]
  const pattern = numberPattern(lang)
  if (!/\d/.test(text) || !pattern.test(text)) return null

  const number = Number(text.split(group).join("").replace(/[ \u00a0\u202f]/g, "").replace(decimal, "."))
  // Beyond what a number holds exactly the digits would change: kept as typed instead
  return Number.isFinite(number) && Math.abs(number) <= Number.MAX_SAFE_INTEGER ? number : null
}

function isoDate (year, month, day) {
  const date = new Date(Date.UTC(year, month - 1, day))
  if (date.getUTCFullYear() !== year || date.getUTCMonth() !== month - 1 || date.getUTCDate() !== day) return null

  return `${String(year).padStart(4, "0")}-${String(month).padStart(2, "0")}-${String(day).padStart(2, "0")}`
}

function parseDate (text, locale) {
  let match = text.match(/^(\d{4})-(\d{1,2})-(\d{1,2})$/)
  if (match) return isoDate(+match[1], +match[2], +match[3])

  match = text.match(/^(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})$/)
  if (!match) return null

  return language(locale) === "nl"
    ? isoDate(+match[3], +match[2], +match[1])
    : isoDate(+match[3], +match[1], +match[2])
}

function parseBoolean (text) {
  const word = text.toLowerCase()
  if (TRUE_WORDS.includes(word)) return true
  if (FALSE_WORDS.includes(word)) return false
  return null
}

function parseChoice (text, column) {
  const word = text.toLowerCase()
  const options = (column && column.options) || []
  const option = options.find((o) => String(o.label).toLowerCase() === word) ||
    options.find((o) => String(o.value).toLowerCase() === word)
  return option ? option.value : null
}

// Returns {value, valid}. Text that doesn't fit its type is kept as typed, not valid.
export function parseValue (type, text, locale, column = null) {
  const raw = text == null ? "" : String(text)
  const trimmed = raw.trim()
  if (trimmed === "") return { value: null, valid: true }

  let value = null
  switch (type) {
    case "number": value = parseNumber(trimmed, locale); break
    case "date": value = parseDate(trimmed, locale); break
    case "boolean": value = parseBoolean(trimmed); break
    case "choice": value = parseChoice(trimmed, column); break
    default: return { value: raw, valid: true }
  }

  return value === null ? { value: raw, valid: false } : { value, valid: true }
}

// The text a cell shows for a value; a value that was kept as typed is shown as it is.
export function formatValue (type, value, locale, column = null) {
  if (value == null || value === "") return ""

  const lang = language(locale)
  switch (type) {
    case "number":
      return typeof value === "number"
        ? formatter("NumberFormat", lang, { maximumFractionDigits: 20 }).format(value)
        : String(value)
    case "date": {
      const match = typeof value === "string" && value.match(/^(\d{4})-(\d{2})-(\d{2})$/)
      if (!match) return String(value)
      const date = new Date(Date.UTC(+match[1], +match[2] - 1, +match[3]))
      return formatter("DateTimeFormat", lang, { day: "2-digit", month: "2-digit", year: "numeric", timeZone: "UTC" }).format(date)
    }
    case "boolean":
      return typeof value === "boolean" ? BOOLEANS[lang][value] : String(value)
    case "choice": {
      const option = ((column && column.options) || []).find((o) => o.value === value)
      return option ? option.label : String(value)
    }
    default:
      return String(value)
  }
}

// Tab-separated text as Excel writes it: cells with a tab, newline or quote are quoted, quotes doubled.
// A quote that is never closed is read as the text it is: nothing is dropped.
function parse (text, literal) {
  const rows = []
  let row = []
  let cell = ""
  let quoted = false
  let atCellStart = true
  let pending = false
  let quoteStart = -1

  for (let i = 0; i < text.length; i++) {
    const char = text[i]
    pending = true

    if (quoted) {
      if (char === '"' && text[i + 1] === '"') { cell += '"'; i++ } else if (char === '"') quoted = false
      else cell += char
    } else if (char === '"' && atCellStart && !literal.has(i)) {
      quoted = true
      quoteStart = i
      atCellStart = false
    } else if (char === "\t") {
      row.push(cell); cell = ""; atCellStart = true
    } else if (char === "\n" || char === "\r") {
      if (char === "\r" && text[i + 1] === "\n") i++
      row.push(cell); rows.push(row)
      row = []; cell = ""; atCellStart = true; pending = false
    } else {
      cell += char
      atCellStart = false
    }
  }

  if (quoted) return parse(text, new Set([...literal, quoteStart]))

  if (pending) { row.push(cell); rows.push(row) }
  return rows
}

export function parseTSV (text) {
  return parse(text, new Set())
}

export function toTSV (grid) {
  return grid
    .map((row) => row.map((cell) => {
      const text = cell == null ? "" : String(cell)
      return /[\t\r\n"]/.test(text) ? `"${text.replace(/"/g, '""')}"` : text
    }).join("\t"))
    .join("\n")
}
