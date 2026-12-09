import ApplicationController from "mensa/controllers/application_controller";
import { SheetModel } from "mensa/sheet/model";
import { formatValue } from "mensa/sheet/values";
import { SheetRenderer } from "mensa/components/sheet/renderer";

// A sheet: its model made from the config, drawn by the renderer, a selected
// cell moved and edited as in tables, and the form's hidden input written
// after every change (settled) and when the form is submitted.
//
// The selection is {anchor, focus}, each {row, col} (indexes into the model's
// rows, the empty row below the last being rows.length, and its columns);
// range() is the rectangle between them.
const WRITE_DELAY = 150;

export default class SheetComponentController extends ApplicationController {
    static targets = ["config", "input"];

    connect() {
        super.connect();
        this.config = JSON.parse(this.configTarget.textContent || "{}");
        this.i18n = this.config.i18n || {};
        this.model = new SheetModel({
            columns: this.config.columns || [],
            rows: this.config.rows || [],
            extraColumns: this.config.extraColumns,
            extraTypes: this.config.extraTypes,
            locale: this.config.locale,
            columnLabel: (n) => (this.i18n.column_label || "Column %{n}").replace("%{n}", n),
        });
        this.selection = { anchor: { row: 0, col: 0 }, focus: { row: 0, col: 0 } };
        this.editing = null;

        // A page restored from Turbo's cache has the grid drawn already
        this.element.querySelectorAll(":scope > .mensa-sheet__scroller").forEach((element) => element.remove());
        this.renderer = new SheetRenderer(this.element, this.model, {
            i18n: this.i18n,
            label: this.config.label,
            selection: () => this.selection,
            range: () => this.range(),
        });
        this.grid = this.renderer.table;

        this.listeners = [
            [this.grid, "keydown", (event) => this.keydown(event)],
            [this.grid, "mousedown", (event) => this.mousedown(event)],
            [this.grid, "dblclick", (event) => this.doubleClick(event)],
        ];
        this.form = this.element.closest("form");
        if (this.form) this.listeners.push([this.form, "submit", () => this.flush(), true]);
        this.listeners.forEach(([target, name, listener, capture]) => target.addEventListener(name, listener, capture));

        this.unsubscribe = this.model.onChange(() => this.changed());
        this.render();
        // Rows given without ids are submitted with the ids the model gave them
        this.writeInput();
    }

    disconnect() {
        this.commit();
        this.closeEditor();
        if (this.writeTimer) this.writeInput();
        this.listeners?.forEach(([target, name, listener, capture]) => target.removeEventListener(name, listener, capture));
        this.unsubscribe?.();
        this.renderer?.disconnect();
    }

    // --- Drawing and the input ---

    render() {
        this.renderer.render();
    }

    changed() {
        this.render();
        this.scheduleWrite();
    }

    scheduleWrite() {
        clearTimeout(this.writeTimer);
        this.writeTimer = setTimeout(() => {
            this.writeInput();
            this.inputTarget.dispatchEvent(new Event("change", { bubbles: true }));
        }, WRITE_DELAY);
    }

    writeInput() {
        clearTimeout(this.writeTimer);
        this.writeTimer = null;
        this.inputTarget.value = JSON.stringify(this.model.toJSON());
    }

    // On the form's submit (capture phase): what's being typed is saved, and
    // the input written now.
    flush() {
        this.commit();
        this.writeInput();
    }

    // --- Selection ---

    get rowCount() {
        return this.renderer.rowCount;
    }

    get columnCount() {
        return this.model.columns.length;
    }

    range() {
        const { anchor, focus } = this.selection;
        return {
            top: Math.min(anchor.row, focus.row),
            left: Math.min(anchor.col, focus.col),
            bottom: Math.max(anchor.row, focus.row),
            right: Math.max(anchor.col, focus.col),
        };
    }

    // Selects a cell (clamped to the sheet); with extend, the anchor stays and
    // the range grows to it.
    select(row, col, { extend = false } = {}) {
        const focus = {
            row: Math.min(Math.max(row, 0), this.rowCount - 1),
            col: Math.min(Math.max(col, 0), Math.max(this.columnCount - 1, 0)),
        };
        this.selection = { anchor: extend ? this.selection.anchor : focus, focus };
        this.renderer.scrollIntoView(focus.row, focus.col);
    }

    move(rows, cols) {
        const { focus } = this.selection;
        this.select(focus.row + rows, focus.col + cols);
    }

    // The cell Tab (back with Shift) goes to: on to the next row's first
    // column after the last, back to the previous row's last before the
    // first. Null at the sheet's first or last cell.
    tabTarget(back) {
        const { row, col } = this.selection.focus;
        const last = this.columnCount - 1;
        if (back) {
            if (col > 0) return { row, col: col - 1 };
            return row > 0 ? { row: row - 1, col: last } : null;
        }
        if (col < last) return { row, col: col + 1 };
        return row < this.rowCount - 1 ? { row: row + 1, col: 0 } : null;
    }

    focusGrid() {
        this.grid.focus({ preventScroll: true });
    }

    // --- Mouse ---

    cellOf(event) {
        const cell = event.target.closest("td[data-col]");
        return cell && this.grid.contains(cell) ? { row: +cell.dataset.row, col: +cell.dataset.col } : null;
    }

    mousedown(event) {
        if (event.button !== 0) return;
        const cell = this.cellOf(event);
        if (!cell) return;
        this.commit();
        this.select(cell.row, cell.col);
        this.focusGrid();
        event.preventDefault();
    }

    doubleClick(event) {
        const cell = this.cellOf(event);
        if (!cell) return;
        event.preventDefault();
        this.select(cell.row, cell.col);
        this.edit(cell.row, cell.col);
    }

    // --- Keys ---

    // Handlers in turn, until one takes the key (returns true). Ranges,
    // clipboard and menus add theirs before these.
    get keyHandlers() {
        return [this.navigationKey, this.editingKey];
    }

    keydown(event) {
        if (this.editing || event.target !== this.grid) return;
        for (const handler of this.keyHandlers) {
            if (handler.call(this, event)) {
                event.preventDefault();
                return;
            }
        }
    }

    navigationKey(event) {
        if (event.ctrlKey || event.metaKey || event.altKey) return false;
        const { focus } = this.selection;

        if (event.key === "Tab") {
            // At the sheet's first and last cell Tab leaves it
            const next = this.tabTarget(event.shiftKey);
            if (!next) return false;
            this.select(next.row, next.col);
            return true;
        }
        if (event.shiftKey) return false;

        switch (event.key) {
            case "ArrowUp":
                this.move(-1, 0);
                return true;
            case "ArrowDown":
                this.move(1, 0);
                return true;
            case "ArrowLeft":
                this.move(0, -1);
                return true;
            case "ArrowRight":
                this.move(0, 1);
                return true;
            case "Home":
                this.select(focus.row, 0);
                return true;
            case "End":
                this.select(focus.row, this.columnCount - 1);
                return true;
        }
        return false;
    }

    editingKey(event) {
        if (event.ctrlKey || event.metaKey || event.altKey) return false;
        const { row, col } = this.selection.focus;

        if (event.key === "Enter" || event.key === "F2") {
            this.edit(row, col);
            return true;
        }
        // Typing starts editing, with what's typed
        if (event.key.length === 1 && this.editable(col)) {
            this.edit(row, col, event.key);
            return true;
        }
        return false;
    }

    // --- Editing ---

    editable(col) {
        const column = this.model.columns[col];
        return !!column && !column.readonly;
    }

    // Edits a cell in an input lying over it (outside the drawn rows, which are
    // drawn again on scroll). Typed replaces the value, else it's kept with the
    // caret at its end.
    edit(row, col, typed = null) {
        if (this.editing || !this.editable(col)) return;
        const column = this.model.columns[col];
        const data = this.model.rows[row];

        this.renderer.scrollIntoView(row, col);
        const box = this.renderer.cellBox(row, col);
        if (!box) return;

        const original = data ? formatValue(column.type, data[column.key], this.model.locale, column) : "";
        const input = document.createElement("input");
        input.type = "text";
        input.className = "mensa-sheet__editor";
        input.setAttribute("aria-label", column.label);
        input.value = typed ?? original;
        const style = getComputedStyle(this.renderer.cellAt(row, col));
        Object.assign(input.style, {
            fontFamily: style.fontFamily,
            fontSize: style.fontSize,
            textAlign: style.textAlign,
            top: `${box.top}px`,
            left: `${box.left}px`,
            width: `${box.width}px`,
            height: `${box.height}px`,
        });

        this.editing = { row, col, input, original };
        input.addEventListener("keydown", (event) => this.editorKeydown(event));
        input.addEventListener("blur", () => this.commit());
        this.renderer.scroller.appendChild(input);
        input.focus({ preventScroll: true });
        input.setSelectionRange(input.value.length, input.value.length);
    }

    editorKeydown(event) {
        event.stopPropagation();
        switch (event.key) {
            case "Enter":
                event.preventDefault();
                this.commit();
                this.focusGrid();
                return this.move(1, 0);
            case "Tab": {
                event.preventDefault();
                this.commit();
                this.focusGrid();
                const next = this.tabTarget(event.shiftKey);
                return next && this.select(next.row, next.col);
            }
            case "Escape":
                event.preventDefault();
                this.cancel();
                return this.focusGrid();
        }
    }

    // Saves what's typed into the model when it changed. A value in the empty
    // row below the last adds a row.
    commit() {
        const editing = this.closeEditor();
        if (!editing || editing.input.value === editing.original) return;

        const column = this.model.columns[editing.col];
        const data = this.model.rows[editing.row];
        if (!column) return;
        this.model.setCells([{ rowId: data ? data.id : null, key: column.key, text: editing.input.value }]);
    }

    cancel() {
        this.closeEditor();
    }

    closeEditor() {
        const editing = this.editing;
        if (!editing) return null;
        this.editing = null;
        editing.input.remove();
        return editing;
    }
}
