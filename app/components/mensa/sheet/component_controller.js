import ApplicationController from "mensa/controllers/application_controller";
import { SheetModel } from "mensa/sheet/model";
import { formatValue, parseTSV, toTSV } from "mensa/sheet/values";
import { SheetRenderer } from "mensa/components/sheet/renderer";
import { SheetStructure } from "mensa/components/sheet/structure";

// A sheet: its model made from the config, drawn by the renderer, a selected
// cell moved and edited as in tables, and the form's hidden input written
// after every change (settled) and when the form is submitted.
//
// The selection is {anchor, focus}, each {row, col} (indexes into the model's
// rows, the empty row below the last being rows.length, and its columns);
// range() is the rectangle between them. Copy, cut and paste work on it, as
// do Delete and the undo keys. A selected column (column: true) runs from
// the first row to the last, whatever rows its anchor and focus are on.
//
// Rows and columns as a whole (their menus, dragging rows, column widths)
// are the structure's (mensa/components/sheet/structure).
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
        this.element
            .querySelectorAll(
                ":scope > .mensa-sheet__scroller, :scope > .mensa-sheet__status, :scope > .mensa-sheet__clipboard, :scope > .mensa-sheet__menu",
            )
            .forEach((element) => element.remove());
        this.structure = new SheetStructure(this);
        this.renderer = new SheetRenderer(this.element, this.model, {
            i18n: this.i18n,
            label: this.config.label,
            sortable: this.structure.sortable,
            selection: () => this.selection,
            range: () => this.range(),
            widths: () => this.structure.widths,
        });
        this.grid = this.renderer.table;
        this.grid.setAttribute("aria-multiselectable", "true");
        this.status = document.createElement("div");
        this.status.className = "mensa-sheet__status";
        this.status.setAttribute("role", "status");
        this.element.appendChild(this.status);
        this.clipboard = this.clipboardTarget();

        this.listeners = [
            [this.grid, "keydown", (event) => this.keydown(event)],
            [this.grid, "mousedown", (event) => this.mousedown(event)],
            [this.grid, "mousemove", (event) => this.drag(event)],
            [this.grid, "dblclick", (event) => this.doubleClick(event)],
            ...this.structure.connect(),
            [document, "mouseup", () => (this.dragging = null)],
            [document, "copy", (event) => this.copy(event)],
            [document, "cut", (event) => this.cut(event)],
            [document, "paste", (event) => this.paste(event)],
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
        cancelAnimationFrame(this.sayFrame);
        this.status?.remove();
        this.clipboard?.remove();
        this.structure?.disconnect();
    }

    // --- Drawing and the input ---

    render() {
        this.renderer.render();
    }

    changed() {
        this.say("");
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
        const { anchor, focus, column } = this.selection;
        return {
            top: column ? 0 : Math.min(anchor.row, focus.row),
            left: Math.min(anchor.col, focus.col),
            bottom: Math.max(anchor.row, focus.row),
            right: Math.max(anchor.col, focus.col),
        };
    }

    // Selects a cell (clamped to the sheet); with extend, the anchor stays and
    // the range grows to it.
    select(row, col, { extend = false } = {}) {
        const focus = this.clamp({ row, col });
        this.selection = { anchor: extend ? this.selection.anchor : focus, focus };
        this.renderer.scrollIntoView(focus.row, focus.col);
    }

    // Selects from anchor to focus as given (a column, a row, what was pasted),
    // both clamped, with the focus in view.
    selectRange(anchor, focus, { column = false } = {}) {
        this.selection = { anchor: this.clamp(anchor), focus: this.clamp(focus), column };
        this.renderer.scrollIntoView(this.selection.focus.row, this.selection.focus.col);
    }

    clamp({ row, col }) {
        return {
            row: Math.min(Math.max(row, 0), this.rowCount - 1),
            col: Math.min(Math.max(col, 0), Math.max(this.columnCount - 1, 0)),
        };
    }

    // The last row a column's selection reaches: the last with data, the empty
    // row below it only when there's none.
    get lastRow() {
        return Math.max(this.model.rows.length - 1, 0);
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

    // A cell, a column's header or a row's number under the pointer, as
    // {row, col}, {col} or {row}.
    targetOf(event) {
        const cell = this.cellOf(event);
        if (cell) return { kind: "cell", ...cell };
        const header = event.target.closest("th[data-col], th[data-row]");
        if (!header || !this.grid.contains(header)) return null;
        if (header.dataset.col !== undefined) return { kind: "column", col: +header.dataset.col };
        return { kind: "row", row: +header.dataset.row };
    }

    // A click selects, with Shift it extends the range; dragging on extends it
    // (over cells, columns' headers or rows' numbers, as it started).
    mousedown(event) {
        if (event.button !== 0 || this.structure.isControl(event.target)) return;
        const target = this.targetOf(event);
        if (!target) return;
        this.commit();
        this.selectTarget(target, event.shiftKey);
        this.dragging = target.kind;
        this.focusGrid();
        event.preventDefault();
    }

    drag(event) {
        if (!this.dragging) return;
        if (!(event.buttons & 1)) return (this.dragging = null);
        const target = this.targetOf(event);
        if (!target) return;

        const { focus } = this.selection;
        const over = { ...target, kind: this.dragging };
        if (over.row === undefined) over.row = focus.row;
        if (over.col === undefined) over.col = focus.col;
        if (this.dragging === "column" && over.col === focus.col) return;
        if (this.dragging === "row" && over.row === focus.row) return;
        if (this.dragging === "cell" && over.row === focus.row && over.col === focus.col) return;
        this.selectTarget(over, true);
    }

    // A column runs from its first row to its last, the focus on the topmost
    // row in view (the view stays where it is); a row from its first column
    // to its last, the focus at the left.
    selectTarget(target, extend) {
        const { anchor } = this.selection;
        switch (target.kind) {
            case "cell":
                return this.select(target.row, target.col, { extend });
            case "column": {
                const top = Math.min(this.renderer.topRow(), this.lastRow);
                return this.selectRange(
                    { row: this.lastRow, col: extend ? anchor.col : target.col },
                    { row: top, col: target.col },
                    { column: true },
                );
            }
            case "row":
                return this.selectRange({ row: extend ? anchor.row : target.row, col: this.columnCount - 1 }, { row: target.row, col: 0 });
        }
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
        return [(event) => this.structure.menuKey(event), this.rangeKey, this.navigationKey, this.editingKey];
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

    // Shift with the arrows, Home or End extends the range; Delete and
    // Backspace (with Shift too) clear it; Ctrl/Cmd+Z undoes, with Shift (or Ctrl+Y) redoes.
    // Ctrl/Cmd+C, X and V are left to the browser, which sends the clipboard's
    // events (through a field of its own, see clipboardTarget).
    rangeKey(event) {
        const command = event.ctrlKey || event.metaKey;
        const key = event.key.length === 1 ? event.key.toLowerCase() : event.key;

        if (command && !event.altKey) {
            if (key === "z") return this.undoOrRedo(event.shiftKey ? "redo" : "undo");
            if (key === "y" && !event.shiftKey) return this.undoOrRedo("redo");
            if (["c", "x", "v"].includes(key) && !event.shiftKey) {
                this.prepareClipboard();
                return false;
            }
            return false;
        }
        if (event.altKey) return false;

        if (key === "Delete" || key === "Backspace") {
            this.model.clear(this.range());
            return true;
        }

        if (event.shiftKey) {
            const { focus } = this.selection;
            const to = {
                ArrowUp: [focus.row - 1, focus.col],
                ArrowDown: [focus.row + 1, focus.col],
                ArrowLeft: [focus.row, focus.col - 1],
                ArrowRight: [focus.row, focus.col + 1],
                Home: [focus.row, 0],
                End: [focus.row, this.columnCount - 1],
            }[key];
            if (!to) return false;
            this.select(to[0], to[1], { extend: true });
            return true;
        }
        return false;
    }

    // Undo and redo keep the selection where it was, in the sheet as it is
    // after.
    undoOrRedo(action) {
        if (action === "undo" ? !this.model.canUndo : !this.model.canRedo) return true;
        this.model[action]();
        const { anchor, focus, column } = this.selection;
        this.selectRange(anchor, focus, { column });
        return true;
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

    // --- Clipboard ---

    // Safari only sends copy and paste when something is selected or a field
    // has focus: Ctrl/Cmd+C, X and V move focus to this hidden field first,
    // and the clipboard's handlers give it back to the grid.
    clipboardTarget() {
        const field = document.createElement("textarea");
        field.className = "mensa-sheet__clipboard";
        field.tabIndex = -1;
        field.setAttribute("aria-label", this.config.label || this.i18n.clipboard || "Clipboard");
        field.addEventListener("blur", () => (field.value = ""));
        this.element.appendChild(field);
        return field;
    }

    prepareClipboard() {
        this.clipboard.value = " ";
        this.clipboard.focus({ preventScroll: true });
        this.clipboard.select();
        // When the browser sends no event after all, the grid has focus again
        setTimeout(() => {
            if (document.activeElement === this.clipboard) this.focusGrid();
        }, 100);
    }

    // The clipboard's events are the sheet's while its grid (or its hidden
    // field) has focus and no cell is being edited.
    ownsClipboard(event) {
        const active = document.activeElement;
        if (this.editing || (active !== this.grid && active !== this.clipboard)) return false;
        if (active === this.clipboard) this.focusGrid();
        return !!event.clipboardData;
    }

    // The range's values as shown, as tab-separated text and as an HTML table
    // (for word processors). The empty row below the last isn't copied: a
    // range of only that leaves the clipboard as it was.
    copy(event) {
        if (!this.ownsClipboard(event)) return false;
        const { top, left, bottom, right } = this.range();
        const columns = this.model.columns.slice(left, right + 1);
        const rows = this.model.rows.slice(top, bottom + 1);
        if (!rows.length || !columns.length) return false;
        const grid = rows.map((data) => columns.map((column) => formatValue(column.type, data[column.key], this.model.locale, column)));

        event.clipboardData.setData("text/plain", toTSV(grid));
        event.clipboardData.setData("text/html", this.htmlTable(grid));
        event.preventDefault();
        return true;
    }

    cut(event) {
        if (this.copy(event)) this.model.clear(this.range());
    }

    // Pasted text goes in from the range's top left cell (one value fills the
    // range), adding rows, and columns when extra columns are allowed. What's
    // pasted is selected; what didn't fit is said.
    paste(event) {
        if (!this.ownsClipboard(event)) return;
        event.preventDefault();
        const grid = parseTSV(event.clipboardData.getData("text/plain"));
        if (!grid.length) return;

        const range = this.range();
        const { skipped } = this.model.paste(range, grid);
        const fill = grid.length === 1 && grid[0].length === 1;
        if (!fill) {
            const width = grid.reduce((max, cells) => Math.max(max, cells.length), 0);
            const bottom = Math.max(Math.min(range.top + grid.length - 1, this.lastRow), range.top);
            this.selectRange({ row: bottom, col: range.left + width - 1 }, { row: range.top, col: range.left });
        } else {
            this.render();
        }
        if (skipped > 0) this.say(this.notFitted(skipped));
    }

    htmlTable(grid) {
        const escape = (text) =>
            text.replace(/[&<>"]/g, (char) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[char]);
        const rows = grid.map((cells) => `<tr>${cells.map((text) => `<td>${escape(text)}</td>`).join("")}</tr>`);
        return `<table>${rows.join("")}</table>`;
    }

    notFitted(count) {
        const one = this.i18n.not_fitted_one || "1 cell didn't fit";
        const other = this.i18n.not_fitted_other || "%{count} cells didn't fit";
        return (count === 1 ? one : other).replace("%{count}", count);
    }

    // A message in the sheet's status line, until the next change. Cleared
    // first and written a frame later, so the same message is announced again.
    say(message) {
        if (!this.status) return;
        cancelAnimationFrame(this.sayFrame);
        this.status.textContent = "";
        if (message) this.sayFrame = requestAnimationFrame(() => (this.status.textContent = message));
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
