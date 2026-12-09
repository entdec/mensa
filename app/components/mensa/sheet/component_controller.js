import ApplicationController from "mensa/controllers/application_controller";
import { SheetModel } from "mensa/sheet/model";
import { formatValue, parseTSV, toTSV } from "mensa/sheet/values";
import { SheetRenderer } from "mensa/components/sheet/renderer";
import { SheetMenu } from "mensa/components/sheet/menu";

// A sheet: its model made from the config, drawn by the renderer, a selected
// cell moved and edited as in tables, and the form's hidden input written
// after every change (settled) and when the form is submitted.
//
// The selection is {anchor, focus}, each {row, col} (indexes into the model's
// rows, the empty row below the last being rows.length, and its columns);
// range() is the rectangle between them. Copy, cut and paste work on it, as
// do Delete and the undo keys.
//
// Rows and columns have a menu (their button, or Shift+F10 and the context
// menu key on the selection): rows inserted, moved and deleted, columns
// sorted by, moved, and extra ones added, renamed, retyped and deleted. Rows
// are dragged by their handle, columns resized at their header's edge, their
// widths kept in localStorage under the config's storageKey.
const WRITE_DELAY = 150;
const MIN_WIDTH_REM = 3;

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
        this.sortable = this.config.sortable !== false;
        this.widths = this.storedWidths();
        this.renderer = new SheetRenderer(this.element, this.model, {
            i18n: this.i18n,
            label: this.config.label,
            sortable: this.sortable,
            selection: () => this.selection,
            range: () => this.range(),
            widths: () => this.widths,
        });
        this.grid = this.renderer.table;
        this.grid.setAttribute("aria-multiselectable", "true");
        this.status = document.createElement("div");
        this.status.className = "mensa-sheet__status";
        this.status.setAttribute("role", "status");
        this.element.appendChild(this.status);
        this.clipboard = this.clipboardTarget();
        this.menu = new SheetMenu(this.element, { onClose: (refocus) => refocus && this.focusGrid() });

        this.listeners = [
            [this.grid, "keydown", (event) => this.keydown(event)],
            [this.grid, "mousedown", (event) => this.mousedown(event)],
            [this.grid, "mousemove", (event) => this.drag(event)],
            [this.grid, "dblclick", (event) => this.doubleClick(event)],
            [this.grid, "click", (event) => this.menuButtonClick(event)],
            [this.grid, "pointerdown", (event) => this.pointerdown(event)],
            [this.element, "contextmenu", (event) => this.contextMenu(event)],
            [this.renderer.scroller, "scroll", () => this.scrolled(), { passive: true }],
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
        this.menu?.disconnect();
        this.endPointerDrag?.();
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
        const focus = this.clamp({ row, col });
        this.selection = { anchor: extend ? this.selection.anchor : focus, focus };
        this.renderer.scrollIntoView(focus.row, focus.col);
    }

    // Selects from anchor to focus as given (a column, a row, what was pasted),
    // both clamped, with the focus in view.
    selectRange(anchor, focus) {
        this.selection = { anchor: this.clamp(anchor), focus: this.clamp(focus) };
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
        if (event.button !== 0 || this.isControl(event.target)) return;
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

    // A column runs from its first row to its last, the focus at the top; a
    // row from its first column to its last, the focus at the left.
    selectTarget(target, extend) {
        const { anchor } = this.selection;
        switch (target.kind) {
            case "cell":
                return this.select(target.row, target.col, { extend });
            case "column":
                return this.selectRange({ row: this.lastRow, col: extend ? anchor.col : target.col }, { row: 0, col: target.col });
            case "row":
                return this.selectRange({ row: extend ? anchor.row : target.row, col: this.columnCount - 1 }, { row: target.row, col: 0 });
        }
    }

    // The buttons and handles in headers and row numbers, which don't select.
    isControl(element) {
        return !!element.closest?.(".mensa-sheet__menu-button, .mensa-sheet__drag-handle, .mensa-sheet__resize");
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
        return [this.menuKey, this.rangeKey, this.navigationKey, this.editingKey];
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
        this.selectRange(this.selection.anchor, this.selection.focus);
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

    // --- Menus ---

    // Shift+F10 or the context menu key: the row menu when whole rows are
    // selected, else the selected cell's column's.
    menuKey(event) {
        const contextKey = event.key === "ContextMenu" || (event.key === "F10" && event.shiftKey);
        if (!contextKey || event.ctrlKey || event.metaKey || event.altKey) return false;
        this.openMenuForSelection();
        return true;
    }

    openMenuForSelection() {
        const { top, left, right } = this.range();
        const wholeRows = left === 0 && right === this.columnCount - 1;
        if (wholeRows && top < this.model.rows.length) this.openRowMenu(top);
        else if (this.columnCount) this.openColumnMenu(this.selection.focus.col);
    }

    // The menu button in a column's header or a row's number.
    menuButtonClick(event) {
        const button = event.target.closest(".mensa-sheet__menu-button");
        if (!button || !this.grid.contains(button)) return;
        event.preventDefault();
        if (this.menu.isOpen && this.menu.opener === button) return this.menu.close(true);
        this.commit();
        const th = button.closest("th");
        if (th.dataset.col !== undefined) this.openColumnMenu(+th.dataset.col, button);
        else this.openRowMenu(+th.dataset.row, button);
    }

    // A right click on a header or a row number opens its menu; one from the
    // keyboard (on the grid itself) the selection's. Cells keep the browser's.
    contextMenu(event) {
        if (this.menu.isOpen && this.menu.element.contains(event.target)) return event.preventDefault();
        if (event.target === this.grid) {
            event.preventDefault();
            if (!this.menu.isOpen) this.openMenuForSelection();
            return;
        }
        const target = this.targetOf(event);
        if (!target || target.kind === "cell") return;
        if (target.kind === "row" && target.row >= this.model.rows.length) return;
        event.preventDefault();
        this.commit();
        if (target.kind === "column") this.openColumnMenu(target.col);
        else this.openRowMenu(target.row);
    }

    // The menu lies over the grid: it closes when the grid scrolls (not from
    // the scrolling that opening it did).
    scrolled() {
        if (this.menu.isOpen && performance.now() - this.menu.openedAt > 200) this.menu.close(false);
    }

    // The rows a row's menu acts on: the selected rows when whole rows are
    // selected and it's one of them, else it alone (then selected).
    menuRows(row) {
        const { top, bottom, left, right } = this.range();
        const wholeRows = left === 0 && right === this.columnCount - 1;
        if (!(wholeRows && row >= top && row <= bottom)) {
            this.selectTarget({ kind: "row", row }, false);
            return { top: row, bottom: row };
        }
        return { top, bottom: Math.min(bottom, this.model.rows.length - 1) };
    }

    openRowMenu(row, opener = null) {
        if (row >= this.model.rows.length) return;
        const { top, bottom } = this.menuRows(row);
        const count = bottom - top + 1;
        const ids = () => this.model.rows.slice(top, bottom + 1).map((data) => data.id);
        const t = this.i18n;
        const items = [
            { label: t.insert_above || "Insert row above", action: () => this.insertRows(top, count) },
            { label: t.insert_below || "Insert row below", action: () => this.insertRows(bottom + 1, count) },
        ];
        if (this.sortable) {
            items.push({ separator: true });
            if (top > 0) items.push({ label: t.move_up || "Move row up", action: () => this.moveRows(ids(), top - 1) });
            if (bottom < this.model.rows.length - 1) {
                items.push({ label: t.move_down || "Move row down", action: () => this.moveRows(ids(), top + 1) });
            }
        }
        items.push({ separator: true }, { label: t.delete_rows || "Delete rows", action: () => this.deleteRows(ids(), top) });
        this.openMenu(items, opener || this.renderer.tbody.querySelector(`th[data-row="${row}"]`), t.row_menu, opener);
    }

    openColumnMenu(col, opener = null) {
        const column = this.model.columns[col];
        if (!column) return;
        // The selected columns stay selected, else this one is
        const { top, bottom, left, right } = this.range();
        if (!(col >= left && col <= right && top === 0 && bottom >= this.lastRow)) this.selectTarget({ kind: "column", col }, false);
        const t = this.i18n;
        const key = column.key;
        const items = [];
        if (this.sortable) {
            items.push(
                { label: t.sort_ascending || "Sort ascending", action: () => this.sortBy(key, "asc") },
                { label: t.sort_descending || "Sort descending", action: () => this.sortBy(key, "desc") },
                { separator: true },
            );
        }
        if (this.model.extraColumns) {
            items.push(
                { label: t.add_left || "Insert column left", action: () => this.addColumn(col) },
                { label: t.add_right || "Insert column right", action: () => this.addColumn(col + 1) },
            );
        }
        if (col > 0) items.push({ label: t.move_left || "Move left", action: () => this.moveColumn(key, col - 1) });
        if (col < this.columnCount - 1) items.push({ label: t.move_right || "Move right", action: () => this.moveColumn(key, col + 1) });
        if (column.extra) {
            items.push(
                { separator: true },
                { label: t.rename || "Rename column", action: () => this.renameColumn(key) },
                {
                    group: t.type || "Column type",
                    items: this.model.extraTypes.map((type) => ({
                        label: t[`type_${type}`] || type,
                        checked: column.type === type,
                        action: () => this.model.retypeColumn(key, type),
                    })),
                },
                { separator: true },
                { label: t.delete_column || "Delete column", action: () => this.deleteColumn(key) },
            );
        }
        const anchor = opener || this.renderer.thead.querySelector(`th[data-col="${col}"]`);
        this.openMenu(items, anchor, t.column_menu, opener);
    }

    // Separators only between items.
    openMenu(items, anchor, label, opener) {
        if (!anchor) return;
        const shown = items.filter((item, index) => !(item.separator && (index === 0 || items[index - 1].separator)));
        if (shown[shown.length - 1]?.separator) shown.pop();
        this.menu.open(shown, anchor, { label, opener });
    }

    // --- Rows and columns ---

    // Inserted rows are selected.
    insertRows(index, count) {
        this.model.insertRows(index, count);
        this.selectRows(index, index + count - 1);
    }

    // Moved rows stay selected; toIndex is where they start afterwards.
    moveRows(ids, toIndex) {
        this.model.moveRows(ids, toIndex);
        const top = this.model.rowIndex(ids[0]);
        this.selectRows(top, top + ids.length - 1);
    }

    // The selection moves to the row that took the first deleted one's place.
    deleteRows(ids, top) {
        const col = this.selection.focus.col;
        this.model.deleteRows(ids);
        this.select(top, col);
    }

    selectRows(top, bottom) {
        this.selectRange({ row: bottom, col: this.columnCount - 1 }, { row: top, col: 0 });
    }

    sortBy(key, direction) {
        this.model.sortBy(key, direction);
        this.render();
    }

    addColumn(index) {
        const key = this.model.addColumn(index);
        this.selectTarget({ kind: "column", col: this.model.columnIndex(key) }, false);
    }

    // The selection goes with the column.
    moveColumn(key, toIndex) {
        this.model.moveColumn(key, toIndex);
        this.selectTarget({ kind: "column", col: this.model.columnIndex(key) }, false);
    }

    renameColumn(key) {
        const column = this.model.columns[this.model.columnIndex(key)];
        const anchor = this.renderer.thead.querySelector(`th[data-col="${this.model.columnIndex(key)}"]`);
        if (!column || !anchor) return;
        this.menu.prompt({
            label: this.i18n.rename || "Rename column",
            value: column.label,
            save: (label) => {
                if (label.trim()) this.model.renameColumn(key, label);
            },
        });
        this.menu.place(anchor);
    }

    // A column with data is deleted only when confirmed.
    deleteColumn(key) {
        const hasData = this.model.rows.some((data) => data[key] !== undefined && data[key] !== null && data[key] !== "");
        if (hasData && !window.confirm(this.i18n.confirm_delete_column || "This column has data. Delete it anyway?")) return;
        this.model.deleteColumn(key);
        this.select(this.selection.focus.row, this.selection.focus.col);
    }

    // --- Dragging rows and resizing columns ---

    pointerdown(event) {
        if (event.button !== 0) return;
        const handle = event.target.closest(".mensa-sheet__drag-handle, .mensa-sheet__resize");
        if (!handle || !this.grid.contains(handle)) return;
        event.preventDefault();
        this.commit();
        this.menu.close(false);
        this.focusGrid();
        if (handle.classList.contains("mensa-sheet__resize")) this.startResize(event, +handle.closest("th").dataset.col);
        else this.startRowDrag(+handle.closest("th").dataset.row);
    }

    // Follows the pointer until it's let go (or the drag cancelled).
    pointerDrag(move, end) {
        const onMove = (event) => move(event);
        const onUp = (event) => {
            this.endPointerDrag();
            end(event);
        };
        const onCancel = () => {
            this.endPointerDrag();
            end(null);
        };
        document.addEventListener("pointermove", onMove);
        document.addEventListener("pointerup", onUp);
        document.addEventListener("pointercancel", onCancel);
        this.endPointerDrag = () => {
            document.removeEventListener("pointermove", onMove);
            document.removeEventListener("pointerup", onUp);
            document.removeEventListener("pointercancel", onCancel);
            this.endPointerDrag = null;
        };
    }

    // A selected block of whole rows moves together; another row alone.
    startRowDrag(row) {
        const { top, bottom } = this.menuRows(row);
        const ids = this.model.rows.slice(top, bottom + 1).map((data) => data.id);
        this.pointerDrag(
            (event) => this.renderer.showDropLine(this.renderer.dropIndex(event.clientY)),
            (event) => {
                this.renderer.showDropLine(null);
                if (!event) return;
                // Dropped before the row at index: moved rows above it don't count
                const index = this.renderer.dropIndex(event.clientY);
                const above = ids.filter((id) => this.model.rowIndex(id) < index).length;
                this.moveRows(ids, index - above);
            },
        );
    }

    startResize(event, col) {
        const column = this.model.columns[col];
        const th = this.renderer.thead.querySelector(`th[data-col="${col}"]`);
        if (!column || !th) return;
        const start = event.clientX;
        const startWidth = th.getBoundingClientRect().width;
        const min = MIN_WIDTH_REM * parseFloat(getComputedStyle(document.documentElement).fontSize || "16");
        const width = (clientX) => Math.round(Math.max(startWidth + clientX - start, min));
        this.pointerDrag(
            (move) => this.renderer.setWidth(col, width(move.clientX)),
            (end) => {
                if (end) this.widths = { ...this.widths, [column.key]: width(end.clientX) };
                this.storeWidths();
                this.render();
            },
        );
    }

    storedWidths() {
        try {
            const stored = JSON.parse(localStorage.getItem(this.config.storageKey) || "{}");
            return stored && typeof stored.widths === "object" && stored.widths ? stored.widths : {};
        } catch {
            return {};
        }
    }

    storeWidths() {
        if (!this.config.storageKey) return;
        try {
            const stored = JSON.parse(localStorage.getItem(this.config.storageKey) || "{}") || {};
            localStorage.setItem(this.config.storageKey, JSON.stringify({ ...stored, widths: this.widths }));
        } catch {
            // Without storage widths last until the page is left
        }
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
