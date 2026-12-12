import { SheetMenu } from "mensa/components/sheet/menu";
import { SheetFilter } from "mensa/components/sheet/filter";

// A sheet's rows and columns as a whole, for its controller: their menus (a
// header's or row number's button, a right click on them, or Shift+F10 and
// the context menu key on the selection), rows dragged by their handle, and
// columns resized at their header's edge, their widths kept in localStorage
// under the config's storageKey.
//
// Rows are inserted, moved and deleted; columns sorted by, filtered by their
// values (mensa/components/sheet/filter), moved, and extra ones added, retyped
// and deleted, and renamed in their header (a double click, or F2 on the
// selected column). What's acted on is selected. Rows are the sheet's display
// indexes (the rows shown): what's done to the model is by the rows' ids or
// their model indexes.
const MIN_WIDTH_REM = 3;

export class SheetStructure {
    constructor(sheet) {
        this.sheet = sheet;
        this.sortable = sheet.config.sortable !== false;
        this.widths = this.storedWidths();
    }

    // Makes the menu; returns the listeners for the controller to add.
    connect() {
        const sheet = this.sheet;
        this.menu = new SheetMenu(sheet.element, { onClose: (refocus) => refocus && sheet.focusGrid() });
        this.filter = new SheetFilter(sheet);
        return [
            [sheet.grid, "click", (event) => this.menuButtonClick(event)],
            [sheet.grid, "pointerdown", (event) => this.pointerdown(event)],
            [sheet.grid, "dblclick", (event) => this.headerDoubleClick(event)],
            [sheet.element, "contextmenu", (event) => this.contextMenu(event)],
            [sheet.renderer.scroller, "scroll", () => this.scrolled(), { passive: true }],
        ];
    }

    disconnect() {
        this.menu?.disconnect();
        this.filter?.disconnect();
        this.endPointerDrag?.();
    }

    get i18n() {
        return this.sheet.i18n;
    }

    get model() {
        return this.sheet.model;
    }

    get renderer() {
        return this.sheet.renderer;
    }

    get view() {
        return this.sheet.view;
    }

    // The buttons and handles in headers and row numbers, which don't select.
    isControl(element) {
        return !!element.closest?.(
            ".mensa-sheet__menu-button, .mensa-sheet__drag-handle, .mensa-sheet__resize, .mensa-sheet__header-input",
        );
    }

    // Whole rows selected by row (their numbers, or their menu): in a sheet
    // of one column a selected cell is a whole row too, but not one of these.
    wholeRows({ left, right }) {
        return !!this.sheet.selection.row && left === 0 && right === this.sheet.columnCount - 1;
    }

    // --- Menus ---

    // Shift+F10 or the context menu key: the row menu when rows are selected
    // (by row), else the selected cell's column's.
    menuKey(event) {
        const contextKey = event.key === "ContextMenu" || (event.key === "F10" && event.shiftKey);
        if (!contextKey || event.ctrlKey || event.metaKey || event.altKey) return false;
        this.openMenuForSelection();
        return true;
    }

    openMenuForSelection() {
        const range = this.sheet.range();
        if (this.wholeRows(range) && range.top < this.view.length) this.openRowMenu(range.top);
        else if (this.sheet.columnCount) this.openColumnMenu(this.sheet.selection.focus.col);
    }

    // The menu button in a column's header or a row's number.
    menuButtonClick(event) {
        const button = event.target.closest(".mensa-sheet__menu-button");
        if (!button || !this.sheet.grid.contains(button)) return;
        event.preventDefault();
        if (this.menu.isOpen && this.menu.opener === button) return this.menu.close(true);
        this.sheet.commit();
        const th = button.closest("th");
        if (th.dataset.col !== undefined) this.openColumnMenu(+th.dataset.col, button);
        else this.openRowMenu(+th.dataset.row, button);
    }

    // A right click on a header or a row number opens its menu; one from the
    // keyboard (on the grid itself) the selection's. Cells keep the browser's.
    contextMenu(event) {
        if (this.menu.isOpen && this.menu.element.contains(event.target)) return event.preventDefault();
        if (event.target === this.sheet.grid) {
            event.preventDefault();
            if (!this.menu.isOpen) this.openMenuForSelection();
            return;
        }
        const target = this.sheet.targetOf(event);
        if (!target || target.kind === "cell") return;
        if (target.kind === "row" && target.row >= this.view.length) return;
        event.preventDefault();
        this.sheet.commit();
        if (target.kind === "column") this.openColumnMenu(target.col);
        else this.openRowMenu(target.row, null, event.target.closest("th"));
    }

    // The menu lies over the grid: it closes when the grid scrolls away from
    // where it was when the menu opened.
    scrolled() {
        if (!this.menu.isOpen || !this.scrolledAt) return;
        const { scrollTop, scrollLeft } = this.renderer.scroller;
        if (scrollTop !== this.scrolledAt.top || scrollLeft !== this.scrolledAt.left) this.menu.close(false);
    }

    // The rows a row's menu acts on: the selected rows when whole rows are
    // selected and it's one of them, else it alone (then selected).
    menuRows(row) {
        const range = this.sheet.range();
        if (!(this.wholeRows(range) && row >= range.top && row <= range.bottom)) {
            this.sheet.selectTarget({ kind: "row", row }, false);
            return { top: row, bottom: row };
        }
        return { top: range.top, bottom: Math.min(range.bottom, this.view.length - 1) };
    }

    // The ids of the rows shown from top to bottom.
    rowIds(top, bottom) {
        const ids = [];
        for (let row = top; row <= bottom; row++) ids.push(this.sheet.rowAt(row).id);
        return ids;
    }

    // Under its button, or the row number clicked, else under the selected
    // cell's row number (which is in view), else the sheet's top. Rows are
    // inserted right above the top row or below the bottom one, moved above
    // the row shown before them or below the one after it, also while rows
    // between are hidden.
    openRowMenu(row, opener = null, anchor = null) {
        if (row >= this.view.length) return;
        const { top, bottom } = this.menuRows(row);
        const count = bottom - top + 1;
        const ids = () => this.rowIds(top, bottom);
        const view = this.view;
        const t = this.i18n;
        const items = [
            { label: t.insert_above || "Insert row above", action: () => this.insertRows(view.modelIndex(top), count) },
            { label: t.insert_below || "Insert row below", action: () => this.insertRows(view.modelIndex(bottom) + 1, count) },
        ];
        if (this.sortable) {
            items.push({ separator: true });
            if (top > 0) items.push({ label: t.move_up || "Move row up", action: () => this.moveRows(ids(), view.modelIndex(top - 1)) });
            if (bottom < view.length - 1) {
                items.push({ label: t.move_down || "Move row down", action: () => this.moveRows(ids(), view.modelIndex(bottom + 1) + 1) });
            }
        }
        items.push({ separator: true }, { label: t.delete_rows || "Delete rows", action: () => this.deleteRows(ids(), top) });

        const focus = this.renderer.tbody.querySelector(`th[data-row="${this.sheet.selection.focus.row}"]`);
        this.openMenu(items, opener || anchor || focus || this.renderer.scroller, t.row_menu, opener);
    }

    openColumnMenu(col, opener = null) {
        const column = this.model.columns[col];
        if (!column) return;
        // The selected columns stay selected, else this one is
        const { top, bottom, left, right } = this.sheet.range();
        if (!(col >= left && col <= right && top === 0 && bottom >= this.sheet.lastRow)) {
            this.sheet.selectTarget({ kind: "column", col }, false);
        }
        const t = this.i18n;
        const key = column.key;
        const items = [];
        // While rows load (or after a load that failed partway), sorting and filters would miss those still to come
        const disabled = this.sheet.reading || this.sheet.incomplete;
        if (this.sortable) {
            items.push(
                { label: t.sort_ascending || "Sort ascending", action: () => this.sortBy(key, "asc"), disabled },
                { label: t.sort_descending || "Sort descending", action: () => this.sortBy(key, "desc"), disabled },
                { separator: true },
            );
        }
        items.push({ label: t.filter || "Filter…", action: () => this.filter.open(key, this.header(col) || this.renderer.scroller), disabled });
        if (this.view.columnFilter(key)) items.push({ label: t.clear_filters || "Clear filters", action: () => this.sheet.clearFilters() });
        items.push({ separator: true });
        // Frozen columns are a leading run: a column isn't inserted or moved into or out of it
        const frozen = this.renderer.frozenCount();
        if (this.model.extraColumns) {
            if (col >= frozen) items.push({ label: t.add_left || "Insert column left", action: () => this.addColumn(col) });
            if (col + 1 >= frozen) items.push({ label: t.add_right || "Insert column right", action: () => this.addColumn(col + 1) });
        }
        if (col > 0 && col - 1 < frozen === col < frozen) items.push({ label: t.move_left || "Move left", action: () => this.moveColumn(key, col - 1) });
        if (col < this.sheet.columnCount - 1 && col + 1 < frozen === col < frozen) items.push({ label: t.move_right || "Move right", action: () => this.moveColumn(key, col + 1) });
        if (column.extra) {
            items.push(
                { separator: true },
                {
                    group: t.type || "Column type",
                    items: this.model.extraTypes.map((type) => ({
                        label: t[`type_${type}`] || type,
                        checked: column.type === type,
                        action: () => this.model.retypeColumn(key, type),
                        // Rows appended after would keep the old type's values
                        disabled: this.sheet.reading,
                    })),
                },
            );
            // The last column stays: a sheet has at least one
            if (this.sheet.columnCount > 1) {
                items.push(
                    { separator: true },
                    { label: t.delete_column || "Delete column", action: () => this.deleteColumn(key) },
                );
            }
        }
        const anchor = opener || this.header(col) || this.renderer.scroller;
        this.openMenu(items, anchor, t.column_menu, opener);
    }

    header(col) {
        return this.renderer.thead.querySelector(`th[data-col="${col}"]`);
    }

    // Separators only between items.
    openMenu(items, anchor, label, opener) {
        const shown = items.filter((item, index) => !(item.separator && (index === 0 || items[index - 1].separator)));
        if (shown[shown.length - 1]?.separator) shown.pop();
        this.menu.open(shown, anchor, { label, opener });
        this.rememberScroll();
    }

    rememberScroll() {
        const { scrollTop, scrollLeft } = this.renderer.scroller;
        this.scrolledAt = { top: scrollTop, left: scrollLeft };
    }

    // --- Rows and columns ---

    // Rows inserted before the model's row at index are selected (they're
    // shown, as rows added while filtered are).
    insertRows(index, count) {
        this.model.insertRows(index, count);
        const top = this.view.displayIndex(index);
        this.selectRows(top, top + count - 1);
    }

    // Moved rows stay selected; they go before the model's row at index (its
    // length: after the last), however many of them were above it.
    moveRows(ids, index) {
        const above = ids.filter((id) => this.model.rowIndex(id) < index).length;
        this.model.moveRows(ids, index - above);
        const top = this.view.displayIndex(this.model.rowIndex(ids[0]));
        this.selectRows(top, top + ids.length - 1);
    }

    // The selection moves to the row that took the first deleted one's place.
    deleteRows(ids, top) {
        const col = this.sheet.selection.focus.col;
        this.model.deleteRows(ids);
        this.sheet.select(top, col);
    }

    selectRows(top, bottom) {
        this.sheet.selectRange({ row: bottom, col: this.sheet.columnCount - 1 }, { row: top, col: 0 }, { row: true });
    }

    sortBy(key, direction) {
        this.model.sortBy(key, direction);
        this.sheet.render();
    }

    addColumn(index) {
        const key = this.model.addColumn(index);
        this.sheet.selectTarget({ kind: "column", col: this.model.columnIndex(key) }, false);
    }

    // The selection goes with the column.
    moveColumn(key, toIndex) {
        this.model.moveColumn(key, toIndex);
        this.sheet.selectTarget({ kind: "column", col: this.model.columnIndex(key) }, false);
    }

    // An extra column's header, double-clicked, is renamed in place.
    headerDoubleClick(event) {
        if (this.isControl(event.target)) return;
        const target = this.sheet.targetOf(event);
        if (target?.kind !== "column") return;
        event.preventDefault();
        this.renameColumn(this.model.columns[target.col]?.key);
    }

    // F2 on a selected column (Ctrl+Space, or its header) renames it.
    renameKey(event) {
        if (event.key !== "F2" || event.ctrlKey || event.metaKey || event.altKey || event.shiftKey) return false;
        if (!this.sheet.selection.column) return false;
        const column = this.model.columns[this.sheet.selection.focus.col];
        if (!column?.extra) return false;
        this.renameColumn(column.key);
        return true;
    }

    // The header's label becomes a field: Enter, Tab or clicking elsewhere
    // renames (a blank name keeps the label), Escape keeps the label. Focus
    // goes back to the sheet, unless the click went elsewhere.
    renameColumn(key) {
        const index = this.model.columnIndex(key);
        const column = this.model.columns[index];
        const th = this.header(index);
        const label = th?.querySelector(".mensa-sheet__header-label");
        if (!column?.extra || !label || this.renaming) return;
        this.sheet.commit();
        this.menu.close(false);

        const field = document.createElement("input");
        field.type = "text";
        field.className = "mensa-sheet__header-input";
        field.setAttribute("aria-label", this.i18n.column_name || "Column name");
        field.value = column.label;
        this.renaming = field;
        const finish = (save, refocus) => {
            if (this.renaming !== field) return;
            this.renaming = null;
            const text = field.value.trim();
            if (refocus) this.sheet.focusGrid();
            field.remove();
            label.hidden = false;
            if (save && text && text !== column.label) this.model.renameColumn(key, text);
        };
        field.addEventListener("keydown", (event) => {
            event.stopPropagation();
            if (event.key === "Enter" || event.key === "Tab" || event.key === "Escape") {
                event.preventDefault();
                finish(event.key !== "Escape", true);
            }
        });
        field.addEventListener("blur", () => finish(true, false));
        label.hidden = true;
        th.insertBefore(field, label);
        field.focus({ preventScroll: true });
        field.select();
    }

    // A column with data is deleted only when confirmed; its width goes too.
    deleteColumn(key) {
        const hasData = this.model.rows.some((data) => data[key] !== undefined && data[key] !== null && data[key] !== "");
        if (hasData && !window.confirm(this.i18n.confirm_delete_column || "This column has data. Delete it anyway?")) return;
        this.model.deleteColumn(key);
        if (key in this.widths) this.storeWidths();
        const { focus } = this.sheet.selection;
        this.sheet.select(focus.row, focus.col);
    }

    // --- Dragging rows and resizing columns ---

    pointerdown(event) {
        if (event.button !== 0) return;
        const handle = event.target.closest(".mensa-sheet__drag-handle, .mensa-sheet__resize");
        if (!handle || !this.sheet.grid.contains(handle)) return;
        event.preventDefault();
        this.sheet.commit();
        this.menu.close(false);
        this.sheet.focusGrid();
        if (handle.classList.contains("mensa-sheet__resize")) this.startResize(event, +handle.closest("th").dataset.col);
        else this.startRowDrag(+handle.closest("th").dataset.row);
    }

    // Follows the pointer until it's let go, or the drag is cancelled (by
    // the browser, or Escape): end gets null then.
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
        const onKey = (event) => {
            if (event.key !== "Escape") return;
            event.preventDefault();
            event.stopPropagation();
            onCancel();
        };
        document.addEventListener("pointermove", onMove);
        document.addEventListener("pointerup", onUp);
        document.addEventListener("pointercancel", onCancel);
        document.addEventListener("keydown", onKey, true);
        this.endPointerDrag = () => {
            document.removeEventListener("pointermove", onMove);
            document.removeEventListener("pointerup", onUp);
            document.removeEventListener("pointercancel", onCancel);
            document.removeEventListener("keydown", onKey, true);
            this.endPointerDrag = null;
        };
    }

    // Whether the pointer is over the sheet's grid (its scroller).
    overGrid({ clientX, clientY }) {
        const box = this.renderer.scroller.getBoundingClientRect();
        return clientX >= box.left && clientX <= box.right && clientY >= box.top && clientY <= box.bottom;
    }

    // A selected block of whole rows moves together; another row alone.
    // Let go outside the grid, nothing moves.
    startRowDrag(row) {
        const { top, bottom } = this.menuRows(row);
        const ids = this.rowIds(top, bottom);
        this.pointerDrag(
            (event) => this.renderer.showDropLine(this.overGrid(event) ? this.renderer.dropIndex(event.clientY) : null),
            (event) => {
                this.renderer.showDropLine(null);
                if (!event || !this.overGrid(event)) return;
                // Dropped before the row shown at index, or after the last shown
                const index = this.renderer.dropIndex(event.clientY);
                this.moveRows(ids, index < this.view.length ? this.view.modelIndex(index) : this.view.addIndex());
            },
        );
    }

    startResize(event, col) {
        const column = this.model.columns[col];
        const th = this.header(col);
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
                this.sheet.render();
            },
        );
    }

    storedWidths() {
        try {
            const stored = JSON.parse(localStorage.getItem(this.sheet.config.storageKey) || "{}");
            return stored && typeof stored.widths === "object" && stored.widths ? stored.widths : {};
        } catch {
            return {};
        }
    }

    // Only the widths of the columns there are now are kept.
    storeWidths() {
        const keys = new Set(this.model.columns.map((column) => column.key));
        this.widths = Object.fromEntries(Object.entries(this.widths).filter(([key]) => keys.has(key)));
        if (!this.sheet.config.storageKey) return;
        try {
            const stored = JSON.parse(localStorage.getItem(this.sheet.config.storageKey) || "{}") || {};
            localStorage.setItem(this.sheet.config.storageKey, JSON.stringify({ ...stored, widths: this.widths }));
        } catch {
            // Without storage widths last until the page is left
        }
    }
}

export default SheetStructure;
