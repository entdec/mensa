// The sheet's API for apps (`mensa/sheet`): editors for cell types of their
// own. A column of a registered editor's type is drawn by its render, edited
// by its edit and pasted into through its paste:
//
//   registerSheetEditor("image", {
//     render(value) { /* an element or a string for the cell */ },
//     edit(value, cell, typed) { /* a promise of the new value, null to cancel */ },
//     paste(text) { /* a pasted string to a value, undefined to refuse */ },
//     text(value) { /* the value as copied */ },
//     typing: true // typing in a selected cell starts edit, with the character typed
//   })
//
// Sheets on the page draw again when one is registered (the event
// mensa:sheet-editor on document), so it may come after they're shown.
const EDITORS = new Map()

export function registerSheetEditor (name, editor) {
  if (!name) throw new Error("A sheet editor needs a name")

  EDITORS.set(String(name), editor)
  if (typeof document !== "undefined") {
    document.dispatchEvent(new CustomEvent("mensa:sheet-editor", { detail: { name: String(name) } }))
  }
}

export function sheetEditor (name) {
  return EDITORS.get(String(name))
}
