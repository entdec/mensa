import { formatValue, BUILT_IN_TYPES } from "mensa/sheet/values";
import { sheetEditor } from "mensa/sheet";

// How a sheet's cells are edited, by their column's type, for its controller:
// text, numbers and dates in an input over the cell (dates typed, as they're
// pasted, rather than in the browser's date picker), long text in a larger
// field (Enter a new line, Cmd/Ctrl+Enter saves), a choice in a select of its
// options, yes/no toggled, and an app's editor (mensa/sheet) by its edit. An
// app's editor that isn't registered doesn't edit.
//
// open is the field over the cell while one is; pending the app's edits
// waited for (by row id and column key), whose cells take no keys, paste or
// clearing until they're done. Rows are the sheet's display indexes (the rows
// shown, sheet.rowAt): a value in the empty row below the last adds a row
// after the last row shown.
// Typing a character in a selected cell of these, or of an app's editor
// registered with typing: true, starts editing with it
const TYPED_TYPES = ["text", "long_text", "number", "date"];
const LONG_TEXT_WIDTH = 320;

// "input", "textarea", "select", "toggle", "app", or null when the column's
// cells aren't edited.
export function editKind(column) {
    if (!column || column.readonly) return null;
    switch (column.type) {
        case "text":
        case "number":
        case "date":
            return "input";
        case "long_text":
            return "textarea";
        case "choice":
            return "select";
        case "boolean":
            return "toggle";
    }
    return sheetEditor(column.type) ? "app" : null;
}

// The model's parse option: text pasted into an app editor's column is read by
// its paste (undefined refuses), into an unregistered one refused; built-in
// types are left to the model.
// A paste that throws refuses too.
export function parseForEditors(column, text) {
    if (BUILT_IN_TYPES.includes(column.type)) return undefined;
    const editor = sheetEditor(column.type);
    if (!editor?.paste) return null;
    try {
        const value = editor.paste(text);
        return value === undefined ? null : { value };
    } catch (error) {
        console.error(error);
        return null;
    }
}

// A value as text, as copied and as shown when it isn't drawn otherwise: an
// app's editor's by its text(value) when it has one, an object as JSON.
export function valueText(column, value, locale) {
    if (value === undefined || value === null || value === "") return "";
    if (!BUILT_IN_TYPES.includes(column.type)) {
        const editor = sheetEditor(column.type);
        if (editor?.text) {
            try {
                return String(editor.text(value) ?? "");
            } catch (error) {
                console.error(error);
            }
        }
        if (typeof value === "object") return JSON.stringify(value);
    }
    return formatValue(column.type, value, locale, column);
}

function pendingKey(rowId, key) {
    return `${rowId}|${key}`;
}

export class SheetEditors {
    constructor(sheet) {
        this.sheet = sheet;
        this.open = null;
        this.pending = new Map();
    }

    get model() {
        return this.sheet.model;
    }

    editable(col) {
        return !!editKind(this.model.columns[col]);
    }

    startsWithTyping(col) {
        const column = this.model.columns[col];
        if (editKind(column) === "app") return !!sheetEditor(column.type).typing;
        return this.editable(col) && TYPED_TYPES.includes(column.type);
    }

    // Whether the cell waits for an app's edit (rows may have moved since).
    pendingAt(row, col) {
        if (!this.pending.size) return false;
        const column = this.model.columns[col];
        const data = this.sheet.rowAt(row);
        return !!column && this.pending.has(pendingKey(data ? data.id : null, column.key));
    }

    // The model's locked option: a column that isn't edited (an app's editor
    // not registered), and a cell waiting for an app's edit.
    locked(column, row) {
        if (!editKind(column)) return true;
        return !!row && this.pending.size > 0 && this.pending.has(pendingKey(row.id, column.key));
    }

    // Edits a cell. Typed replaces the value, else it's kept with the caret
    // at its end.
    edit(row, col, typed = null) {
        if (this.open || this.pendingAt(row, col)) return;
        // No row is added past the last while rows load (all of them deleted, say)
        if (this.sheet.incomplete && !this.sheet.rowAt(row)) return;
        const kind = editKind(this.model.columns[col]);
        if (kind === "toggle") return this.toggle(row, col);
        if (kind === "app") return this.editByApp(row, col, typed);
        if (kind) this.openField(kind, row, col, typed);
    }

    // Yes becomes no, anything else yes: one step.
    toggle(row, col) {
        const column = this.model.columns[col];
        const data = this.sheet.rowAt(row);
        const value = data ? data[column.key] : undefined;
        this.model.setCells([{ rowId: data ? data.id : null, key: column.key, value: value !== true }], this.addAt());
    }

    // The app's edit gets the value, the cell and the character typed to start
    // it (null when opened otherwise), which replaces the value; what it
    // resolves with is stored, null (or a failure) cancels. Several may be
    // waited for at once.
    editByApp(row, col, typed = null) {
        const column = this.model.columns[col];
        const data = this.sheet.rowAt(row);
        const editor = sheetEditor(column.type);
        this.sheet.renderer.scrollIntoView(row, col);

        const rowId = data ? data.id : null;
        const key = pendingKey(rowId, column.key);
        const pending = { rowId, key: column.key };
        this.pending.set(key, pending);
        this.sheet.render();

        // Only while it's still waited for (not disconnected): its own entry goes
        const done = () => {
            if (this.pending.get(key) !== pending) return false;
            this.pending.delete(key);
            this.sheet.render();
            return true;
        };
        let result;
        try {
            result = Promise.resolve(editor.edit(data ? data[column.key] : undefined, this.sheet.renderer.cellAt(row, col), typed));
        } catch (error) {
            result = Promise.reject(error);
        }
        result
            .then((value) => {
                if (done() && value !== null && value !== undefined) this.model.setCells([{ rowId, key: column.key, value }], this.addAt());
            })
            .catch((error) => {
                done();
                console.error(error);
            })
            .finally(() => {
                const active = document.activeElement;
                if (!active || active === document.body || this.sheet.element.contains(active)) this.sheet.focusGrid();
            });
    }

    // A field lying over the cell (outside the drawn rows, which are drawn
    // again on scroll).
    openField(kind, row, col, typed) {
        const renderer = this.sheet.renderer;
        const column = this.model.columns[col];
        const data = this.sheet.rowAt(row);
        const value = data ? data[column.key] : undefined;

        renderer.scrollIntoView(row, col);
        const box = renderer.cellBox(row, col);
        if (!box) return;

        const open = { kind, row, col };
        if (kind === "select") {
            Object.assign(open, this.select(column, value));
        } else {
            open.field = document.createElement(kind === "textarea" ? "textarea" : "input");
            if (kind === "input") open.field.type = "text";
            else open.field.rows = 3;
            open.original = data ? formatValue(column.type, value, this.model.locale, column) : "";
            open.field.value = typed ?? open.original;
        }

        const field = open.field;
        field.className = `mensa-sheet__editor mensa-sheet__editor--${kind}`;
        field.setAttribute("aria-label", column.label);
        const style = getComputedStyle(renderer.cellAt(row, col));
        Object.assign(field.style, {
            fontFamily: style.fontFamily,
            fontSize: style.fontSize,
            textAlign: kind === "input" ? style.textAlign : "",
            top: `${box.top}px`,
            left: `${box.left}px`,
            width: `${kind === "textarea" ? Math.max(box.width, LONG_TEXT_WIDTH) : box.width}px`,
            height: kind === "textarea" ? "" : `${box.height}px`,
        });

        this.open = open;
        field.addEventListener("keydown", (event) => this.keydown(event));
        field.addEventListener("blur", () => this.commit());
        if (kind === "select") {
            // Arrows change a closed select's value: only a choice made otherwise saves
            field.addEventListener("keyup", () => (open.keyed = false));
            field.addEventListener("change", () => {
                if (open.keyed) return;
                this.commit();
                this.sheet.focusGrid();
            });
        }
        if (kind === "textarea") {
            field.addEventListener("input", () => this.fit(field, box.height));
        }
        renderer.scroller.appendChild(field);
        if (kind === "textarea") this.fit(field, box.height);
        field.focus({ preventScroll: true });
        if (kind !== "select") field.setSelectionRange(field.value.length, field.value.length);
    }

    // Long text's field grows with what's in it (CSS caps it).
    fit(field, min) {
        field.style.height = "auto";
        field.style.height = `${Math.max(field.scrollHeight + field.offsetHeight - field.clientHeight, min)}px`;
    }

    // The options' labels, an empty one when the column isn't required, and a
    // value that isn't one of them kept as it is. The options' values stay in
    // open.values, by their text.
    select(column, value) {
        const field = document.createElement("select");
        const values = {};
        const add = (label, optionValue) => {
            const key = optionValue === undefined ? "" : String(optionValue);
            if (key in values) return;
            const option = document.createElement("option");
            option.value = key;
            option.textContent = label;
            values[key] = optionValue;
            field.appendChild(option);
        };
        if (!column.required) add("", undefined);
        (column.options || []).forEach((option) => add(String(option.label), option.value));
        if (value !== undefined && value !== null && value !== "") add(String(value), value);
        const original = value === undefined || value === null ? "" : String(value);
        field.value = original;
        return { field, values, original };
    }

    keydown(event) {
        event.stopPropagation();
        const open = this.open;
        if (!open) return;
        const sheet = this.sheet;
        switch (event.key) {
            case "Enter":
                // In long text Enter is a new line, Cmd/Ctrl+Enter saves
                if (open.kind === "textarea" && !(event.metaKey || event.ctrlKey)) return;
                event.preventDefault();
                this.commit();
                sheet.focusGrid();
                return sheet.move(1, 0);
            case "Tab": {
                event.preventDefault();
                this.commit();
                sheet.focusGrid();
                const next = sheet.tabTarget(event.shiftKey);
                return next && sheet.select(next.row, next.col);
            }
            case "Escape":
                event.preventDefault();
                this.cancel();
                return sheet.focusGrid();
        }
        if (open.kind === "select") open.keyed = true;
    }

    // Saves what's typed or chosen into the model when it changed. A value in
    // the empty row below the last adds a row.
    commit() {
        const open = this.close();
        if (!open) return;
        try {
            if (open.field.value === open.original) return;
            const column = this.model.columns[open.col];
            const data = this.sheet.rowAt(open.row);
            if (!column) return;
            const change = { rowId: data ? data.id : null, key: column.key };
            if (open.kind === "select") change.value = open.values[open.field.value];
            else change.text = open.field.value;
            this.model.setCells([change], this.addAt());
        } finally {
            this.sheet.fieldClosed?.();
        }
    }

    // Where a row added by an edit in the empty row goes.
    addAt() {
        return { addAt: this.sheet.view.addIndex() };
    }

    cancel() {
        if (this.close()) this.sheet.fieldClosed?.();
    }

    close() {
        const open = this.open;
        if (!open) return null;
        this.open = null;
        open.field.remove();
        return open;
    }

    disconnect() {
        this.commit();
        this.pending.clear();
    }
}
