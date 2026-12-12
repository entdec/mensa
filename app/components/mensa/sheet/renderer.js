import { formatValue, BUILT_IN_TYPES } from "mensa/sheet/values";
import { sheetEditor } from "mensa/sheet";
import { valueText } from "mensa/components/sheet/editors";

// Draws a sheet's model as a grid: the header, and only the rows in view
// (plus OVERSCAN either side) between two spacers that keep the scroll height.
// The rows are those options.view shows (mensa/sheet/view), indexed by their
// display index 0…view.length, the last being the empty row below the last
// (left out while options.endRow() is false: rows still loading);
// a row's number is its place in the model. Columns are 0…model.columns.length
// - 1. Cells carry data-row (the display index) and data-col. A filtered
// column's header has a mark.
//
// What's selected is asked of options.selection() ({anchor, focus}) and
// options.range() ({top, left, bottom, right}), so the controller owns it, as
// cells waiting for an app's edit of options.pending(row, col).
// The app's errors are asked of options.errors() ({row id: {column key:
// {message}, _row: {message}}}): a cell's marks the cell, a row's its number.
// Columns are as wide as options.widths() says ({key: px}), else 12rem.
// Frozen columns (column.frozen, a leading run) stay in view as the sheet
// scrolls sideways: sticky, their left edge the row numbers' width and the
// widths of those before them, kept as custom properties of the table.
// Headers and row numbers carry a menu button, the headers a handle to
// resize at their right edge and, with options.sortable, the row numbers a
// handle to drag; the controller handles them.
const OVERSCAN = 10;
const COLUMN_WIDTH = "12rem";
const ROW_NUMBER_WIDTH = "4.5rem";
const CHEVRON =
    '<svg viewBox="0 0 20 20" fill="currentColor" aria-hidden="true"><path fill-rule="evenodd" d="M5.23 7.21a.75.75 0 0 1 1.06.02L10 11.17l3.71-3.94a.75.75 0 1 1 1.08 1.04l-4.25 4.5a.75.75 0 0 1-1.08 0l-4.25-4.5a.75.75 0 0 1 .02-1.06Z" clip-rule="evenodd"/></svg>';
const GRIP =
    '<svg viewBox="0 0 20 20" fill="currentColor" aria-hidden="true"><circle cx="7" cy="5" r="1.5"/><circle cx="13" cy="5" r="1.5"/><circle cx="7" cy="10" r="1.5"/><circle cx="13" cy="10" r="1.5"/><circle cx="7" cy="15" r="1.5"/><circle cx="13" cy="15" r="1.5"/></svg>';
const FUNNEL =
    '<svg viewBox="0 0 20 20" fill="currentColor" aria-hidden="true"><path fill-rule="evenodd" d="M2.63 3.37A.75.75 0 0 1 3.25 2.5h13.5a.75.75 0 0 1 .58 1.22L12 10.27v5.48a.75.75 0 0 1-.42.67l-3 1.5A.75.75 0 0 1 7.5 17.25v-6.98L2.67 3.72a.75.75 0 0 1-.04-.35Z" clip-rule="evenodd"/></svg>';

export class SheetRenderer {
    constructor(element, model, options = {}) {
        this.element = element;
        this.model = model;
        this.options = options;
        this.view = options.view;
        this.i18n = options.i18n || {};
        this.id = options.id || `mensa-sheet-${Math.random().toString(36).slice(2, 10)}`;
        // Bumped on every change of the model: the drawn rows are kept while
        // it and the rows in view stay the same.
        this.version = 0;
        this.unsubscribe = model.onChange(() => this.version++);
        this.build();
    }

    // The rows shown; the empty row below the last counts as a row, when it's shown.
    get rowCount() {
        return this.view.length + (this.options.endRow?.() === false ? 0 : 1);
    }

    // The model's row at a display index, undefined for the empty row.
    rowAt(row) {
        return this.model.rows[this.view.modelIndex(row)];
    }

    build() {
        this.scroller = document.createElement("div");
        this.scroller.className = "mensa-sheet__scroller";

        this.table = document.createElement("table");
        this.table.className = "mensa-sheet__table";
        this.table.setAttribute("role", "grid");
        this.table.tabIndex = 0;
        if (this.options.label) this.table.setAttribute("aria-label", this.options.label);

        this.colgroup = document.createElement("colgroup");
        this.thead = document.createElement("thead");
        this.tbody = document.createElement("tbody");
        this.table.append(this.colgroup, this.thead, this.tbody);
        this.scroller.appendChild(this.table);
        this.element.appendChild(this.scroller);

        this.scroller.addEventListener("scroll", () => this.scheduleRender(), { passive: true });
        // Shown (out of a hidden tab) or resized: more or fewer rows in view
        this.resizeObserver = new ResizeObserver(() => this.scheduleRender());
        this.resizeObserver.observe(this.scroller);
    }

    scheduleRender() {
        if (this.frame) return;
        this.frame = requestAnimationFrame(() => {
            this.frame = null;
            this.render();
        });
    }

    // Draws what changed since the last render: the rows in view again when
    // the model or the window moved, else only the selection's marks (a
    // drawn cell stays the same element, so a double click lands on it) and
    // the space below them (rows appended out of view lengthen it).
    // invalidate() forces a full redraw (an editor registered later).
    invalidate() {
        this.version++;
    }

    render() {
        const columns = this.model.columns;
        this.frozen = this.frozenCount(columns);
        this.table.setAttribute("aria-rowcount", this.rowCount + 1);
        this.table.setAttribute("aria-colcount", columns.length + 1);

        const filtered = (column) => (this.view.columnFilter(column.key) ? 1 : 0);
        const signature = columns.map((column) => `${column.key}:${column.label}:${column.type}:${column.frozen ? 1 : 0}:${filtered(column)}:${column.hint || ""}:${column.className || ""}`).join("|");
        if (signature !== this.columnsSignature) {
            this.columnsSignature = signature;
            this.renderHeader(columns);
        }
        const widths = this.widths();
        const widthsSignature = columns.map((column) => widths[column.key] || "").join("|");
        if (widthsSignature !== this.widthsSignature || signature !== this.colsSignature) {
            this.widthsSignature = widthsSignature;
            this.colsSignature = signature;
            this.renderWidths(columns, widths);
        }

        const { first, last } = this.visibleRows();
        this.renderErrorMessages(first, last);
        const drawn = `${this.version}:${first}:${last}:${this.rowHeight}`;
        if (drawn === this.drawn) {
            const below = this.tbody.lastElementChild?.firstElementChild;
            if (below) below.style.height = `${Math.max((this.rowCount - 1 - last) * (this.rowHeight || 0), 0)}px`;
            return this.renderSelection();
        }
        this.drawn = drawn;

        const rowHeight = this.rowHeight || 0;
        const rows = [this.spacer(first * rowHeight)];
        for (let row = first; row <= last; row++) rows.push(this.renderRow(row, columns));
        rows.push(this.spacer((this.rowCount - 1 - last) * rowHeight));
        this.tbody.replaceChildren(...rows);
        this.renderSelection();

        if (!this.rowHeight) {
            // The row height is fixed by CSS: read once, then draw again with
            // it. Not while hidden, when there's nothing to measure.
            const height = this.tbody.querySelector(".mensa-sheet__row")?.getBoundingClientRect().height;
            if (height) {
                this.rowHeight = height;
                this.headerHeight = this.thead.getBoundingClientRect().height;
                this.render();
            }
        }
    }

    widths() {
        return this.options.widths?.() || {};
    }

    // The columns' widths, and the table's as their sum: a dragged edge
    // follows the pointer.
    renderWidths(columns, widths) {
        const width = (column) => (widths[column.key] ? `${widths[column.key]}px` : COLUMN_WIDTH);
        this.colgroup.replaceChildren(this.col(ROW_NUMBER_WIDTH), ...columns.map((column) => this.col(width(column))));
        this.table.style.width = `calc(${[ROW_NUMBER_WIDTH, ...columns.map(width)].join(" + ")})`;

        for (let col = 0; col < (this.frozenOffsets || 0); col++) this.table.style.removeProperty(`--mensa-sheet-left-${col}`);
        const frozen = this.frozenCount(columns);
        for (let col = 0, left = [ROW_NUMBER_WIDTH]; col < frozen; col++) {
            this.table.style.setProperty(`--mensa-sheet-left-${col}`, `calc(${left.join(" + ")})`);
            left.push(width(columns[col]));
        }
        this.frozenOffsets = frozen;
    }

    // How many columns are frozen: the leading run of them.
    frozenCount(columns = this.model.columns) {
        const first = columns.findIndex((column) => !column.frozen);
        return first < 0 ? columns.length : first;
    }

    // A frozen column's header or cell sticks at its offset.
    freeze(element, col) {
        if (col >= this.frozen) return;
        element.classList.add("mensa-sheet__frozen");
        element.style.left = `var(--mensa-sheet-left-${col})`;
    }

    // A column's width while its edge is dragged (the controller keeps it).
    setWidth(col, px) {
        const columns = this.model.columns;
        if (!columns[col]) return;
        this.renderWidths(columns, { ...this.widths(), [columns[col].key]: px });
        this.widthsSignature = null;
    }

    renderHeader(columns) {
        const tr = document.createElement("tr");
        tr.setAttribute("role", "row");
        tr.setAttribute("aria-rowindex", 1);
        const corner = document.createElement("th");
        corner.className = "mensa-sheet__header mensa-sheet__row-number";
        corner.setAttribute("aria-colindex", 1);
        tr.appendChild(corner);
        columns.forEach((column, col) => {
            const th = document.createElement("th");
            th.className = "mensa-sheet__header";
            th.setAttribute("role", "columnheader");
            th.setAttribute("aria-colindex", col + 2);
            th.dataset.col = col;
            this.freeze(th, col);
            if (column.hint) th.title = column.hint;
            if (column.className) th.classList.add(...column.className.split(/\s+/).filter(Boolean));
            const label = document.createElement("span");
            label.className = "mensa-sheet__header-label";
            label.textContent = column.label;
            const resize = document.createElement("span");
            resize.className = "mensa-sheet__resize";
            resize.setAttribute("aria-hidden", "true");
            th.append(label);
            if (this.view.columnFilter(column.key)) {
                th.classList.add("mensa-sheet__header--filtered");
                const mark = document.createElement("span");
                mark.className = "mensa-sheet__filter-mark";
                mark.setAttribute("role", "img");
                mark.setAttribute("aria-label", this.i18n.filtered || "Filtered");
                mark.title = this.i18n.filtered || "Filtered";
                mark.innerHTML = FUNNEL;
                th.append(mark);
            }
            th.append(this.menuButton(this.i18n.column_menu || "Column menu"), resize);
            tr.appendChild(th);
        });
        this.thead.replaceChildren(tr);
    }

    menuButton(label) {
        const button = document.createElement("button");
        button.type = "button";
        button.className = "mensa-sheet__menu-button";
        button.tabIndex = -1;
        button.setAttribute("aria-label", label);
        // Out of the cells' names: from the keyboard, Shift+F10 opens the menus
        button.setAttribute("aria-hidden", "true");
        button.setAttribute("aria-haspopup", "menu");
        button.setAttribute("aria-expanded", "false");
        button.innerHTML = CHEVRON;
        return button;
    }

    col(width) {
        const col = document.createElement("col");
        col.style.width = width;
        return col;
    }

    spacer(height) {
        const tr = document.createElement("tr");
        tr.className = "mensa-sheet__spacer";
        tr.setAttribute("aria-hidden", "true");
        const td = document.createElement("td");
        td.colSpan = this.model.columns.length + 1;
        td.style.height = `${Math.max(height, 0)}px`;
        tr.appendChild(td);
        return tr;
    }

    renderRow(row, columns) {
        const data = this.rowAt(row);
        const tr = document.createElement("tr");
        tr.className = "mensa-sheet__row";
        tr.setAttribute("role", "row");
        tr.setAttribute("aria-rowindex", row + 2);
        tr.dataset.row = row;
        if (!data) tr.classList.add("mensa-sheet__row--new");
        if (data && Object.keys(this.options.errors?.()?.[data.id] || {}).length) tr.classList.add("mensa-sheet__row--error");

        const number = document.createElement("th");
        number.className = "mensa-sheet__row-number";
        number.setAttribute("role", "rowheader");
        number.setAttribute("aria-colindex", 1);
        number.dataset.row = row;
        const rowError = data && this.errorFor(data.id, "_row");
        if (rowError) {
            number.classList.add("mensa-sheet__row-number--error");
            number.title = rowError.message;
            number.setAttribute("aria-describedby", rowError.id);
        }
        if (data) {
            if (this.options.sortable) {
                const handle = document.createElement("span");
                handle.className = "mensa-sheet__drag-handle";
                handle.setAttribute("aria-hidden", "true");
                handle.title = this.i18n.drag_row || "";
                handle.innerHTML = GRIP;
                number.appendChild(handle);
            }
            const label = document.createElement("span");
            label.className = "mensa-sheet__row-label";
            label.textContent = this.view.modelIndex(row) + 1;
            number.append(label, this.menuButton(this.i18n.row_menu || "Row menu"));
        }
        tr.appendChild(number);

        columns.forEach((column, col) => tr.appendChild(this.renderCell(row, col, column, data)));
        return tr;
    }

    renderCell(row, col, column, data) {
        const td = document.createElement("td");
        td.id = this.cellId(row, col);
        td.className = `mensa-sheet__cell mensa-sheet__cell--${column.type}`;
        td.setAttribute("role", "gridcell");
        td.setAttribute("aria-colindex", col + 2);
        td.dataset.row = row;
        td.dataset.col = col;
        this.freeze(td, col);
        if (column.className) td.classList.add(...column.className.split(/\s+/).filter(Boolean));
        if (column.readonly) {
            td.classList.add("mensa-sheet__cell--readonly");
            td.setAttribute("aria-readonly", "true");
        }

        const value = data ? data[column.key] : undefined;
        this.renderValue(td, column, value);

        if (data && this.model.invalid(data.id, column.key)) {
            td.classList.add("mensa-sheet__cell--invalid");
            const empty = value === undefined || value === null || value === "";
            td.title = (empty && column.required ? this.i18n.required : this.i18n.invalid) || "";
        }

        const error = data && this.errorFor(data.id, column.key);
        if (error) {
            td.classList.add("mensa-sheet__cell--error");
            td.title = error.message;
            td.setAttribute("aria-invalid", "true");
            td.setAttribute("aria-describedby", error.id);
        }

        this.markSelection(td, row, col);
        return td;
    }

    // An error of the app's: its message and the id of the element that says
    // it to a screen reader.
    errorFor(rowId, key) {
        const error = this.options.errors?.()?.[rowId]?.[key];
        const id = this.errorIds?.get(`${rowId}\u0000${key}`);
        return error && id ? { message: error.message, id } : null;
    }

    // The messages of the rows drawn (first to last), out of sight, for their
    // cells to be described by: kept while they're the same. Only the rows
    // drawn, so it takes as long with an error on every row as with a few.
    renderErrorMessages(first, last) {
        const errors = this.options.errors?.() || {};
        const entries = [];
        for (let row = first; row <= last; row++) {
            const id = this.rowAt(row)?.id;
            const messages = id === undefined ? null : errors[id];
            if (messages) Object.entries(messages).forEach(([key, error]) => entries.push([id, key, error.message]));
        }
        const signature = JSON.stringify(entries);
        if (signature === this.errorsSignature) return;
        this.errorsSignature = signature;
        this.errorIds = new Map();
        this.errorList ||= Object.assign(document.createElement("div"), { className: "mensa-sheet__error-messages", hidden: true });
        if (!this.errorList.isConnected) this.element.appendChild(this.errorList);
        this.errorList.replaceChildren(
            ...entries.map(([rowId, key, message], index) => {
                const id = `${this.id}-error-${index}`;
                this.errorIds.set(`${rowId}\u0000${key}`, id);
                return Object.assign(document.createElement("span"), { id, textContent: message });
            }),
        );
        this.version++;
    }

    // A cell's value as its type shows it: yes as a check (named yes or no),
    // long text's first line, an app's editor by its render. A value kept as
    // typed shows as text.
    renderValue(td, column, value) {
        if (column.type === "boolean" && typeof value === "boolean") {
            td.textContent = value ? "✓" : "";
            td.setAttribute("aria-label", formatValue("boolean", value, this.model.locale));
            return;
        }
        const empty = value === undefined || value === null || value === "";
        const editor = !empty && !BUILT_IN_TYPES.includes(column.type) && sheetEditor(column.type);
        if (editor?.render) {
            try {
                const shown = editor.render(value);
                if (shown instanceof Node) td.replaceChildren(shown);
                else td.textContent = shown ?? "";
                return;
            } catch (error) {
                console.error(error);
            }
        }

        const text = valueText(column, value, this.model.locale);
        if (column.type !== "long_text") {
            td.textContent = text;
            return;
        }
        const lines = text.split(/\r\n|\r|\n/);
        td.textContent = lines[0];
        if (lines.length > 1) {
            td.classList.add("mensa-sheet__cell--more");
            td.setAttribute("aria-label", text);
        }
    }

    // Updates only what's selected, on the cells drawn, and marks the
    // headers and row numbers that hold it (their buttons show): the selected
    // cell's, and those of whole columns or rows selected.
    renderSelection() {
        this.tbody.querySelectorAll("td[data-col]").forEach((td) => this.markSelection(td, +td.dataset.row, +td.dataset.col));
        const focus = this.options.selection?.()?.focus;
        const range = this.options.range?.();
        if (focus && range) {
            const lastRow = Math.max(this.view.length - 1, 0);
            const columns = range.top === 0 && range.bottom >= lastRow;
            const rows = range.left === 0 && range.right === this.model.columns.length - 1;
            this.thead.querySelectorAll("th[data-col]").forEach((th) => {
                const col = +th.dataset.col;
                const active = col === focus.col || (columns && col >= range.left && col <= range.right);
                th.classList.toggle("mensa-sheet__header--active", active);
            });
            this.tbody.querySelectorAll("th[data-row]").forEach((th) => {
                const row = +th.dataset.row;
                const active = row === focus.row || (rows && row >= range.top && row <= range.bottom);
                th.classList.toggle("mensa-sheet__row-number--active", active);
            });
        }
        if (focus && this.cellAt(focus.row, focus.col)) this.table.setAttribute("aria-activedescendant", this.cellId(focus.row, focus.col));
        else this.table.removeAttribute("aria-activedescendant");
    }

    markSelection(td, row, col) {
        const focus = this.options.selection?.()?.focus;
        const range = this.options.range?.();
        const selected = !!focus && focus.row === row && focus.col === col;
        const inRange = !!range && row >= range.top && row <= range.bottom && col >= range.left && col <= range.right;
        td.classList.toggle("mensa-sheet__cell--selected", selected);
        td.classList.toggle("mensa-sheet__cell--in-range", inRange && !selected);
        td.setAttribute("aria-selected", selected || inRange ? "true" : "false");
        const pending = !!this.options.pending?.(row, col);
        td.classList.toggle("mensa-sheet__cell--pending", pending);
        if (pending) td.setAttribute("aria-busy", "true");
        else td.removeAttribute("aria-busy");
    }

    cellId(row, col) {
        return `${this.id}-${row}-${col}`;
    }

    // The rows to draw: those in view and OVERSCAN either side.
    visibleRows() {
        const last = this.rowCount - 1;
        if (!this.rowHeight) return { first: 0, last: Math.min(last, OVERSCAN) };

        const top = this.scroller.scrollTop;
        const first = Math.max(Math.floor(top / this.rowHeight) - OVERSCAN, 0);
        const end = Math.ceil((top + this.scroller.clientHeight) / this.rowHeight) + OVERSCAN;
        return { first: Math.min(first, last), last: Math.min(end, last) };
    }

    // The first row wholly in view, below the sticky header.
    topRow() {
        if (!this.rowHeight) return 0;
        return Math.min(Math.ceil(this.scroller.scrollTop / this.rowHeight), this.rowCount - 1);
    }

    // The cell's element, or null when it isn't drawn.
    cellAt(row, col) {
        return this.tbody.querySelector(`td[data-row="${row}"][data-col="${col}"]`);
    }

    // Scrolls so the cell is in view (below the sticky header, right of the
    // row numbers), and draws it.
    scrollIntoView(row, col) {
        const scroller = this.scroller;
        if (this.rowHeight) {
            const top = row * this.rowHeight;
            const view = scroller.clientHeight - this.headerHeight;
            if (top < scroller.scrollTop) scroller.scrollTop = top;
            else if (top + this.rowHeight > scroller.scrollTop + view) scroller.scrollTop = top + this.rowHeight - view;
        }
        this.render();

        const cell = this.cellAt(row, col);
        if (!cell) return;
        // A frozen cell is always in view; another must clear the numbers and the frozen columns
        if (col < this.frozen) return;
        const fixed = this.thead.querySelectorAll(".mensa-sheet__row-number, .mensa-sheet__frozen");
        const numbers = [...fixed].reduce((sum, th) => sum + th.offsetWidth, 0);
        const left = cell.offsetLeft;
        const right = left + cell.offsetWidth;
        if (left - numbers < scroller.scrollLeft) scroller.scrollLeft = left - numbers;
        else if (right > scroller.scrollLeft + scroller.clientWidth) scroller.scrollLeft = right - scroller.clientWidth;
    }

    // Where a cell is in the scroller's content, for what lies over it.
    cellBox(row, col) {
        const cell = this.cellAt(row, col);
        if (!cell) return null;
        const outer = this.scroller.getBoundingClientRect();
        const box = cell.getBoundingClientRect();
        return {
            top: box.top - outer.top + this.scroller.scrollTop - this.scroller.clientTop,
            left: box.left - outer.left + this.scroller.scrollLeft - this.scroller.clientLeft,
            width: box.width,
            height: box.height,
        };
    }

    // Where rows dropped at the pointer would go: before the row shown at the
    // returned index (view.length: after the last).
    dropIndex(clientY) {
        if (!this.rowHeight) return 0;
        const top = this.tbody.getBoundingClientRect().top;
        return Math.min(Math.max(Math.round((clientY - top) / this.rowHeight), 0), this.view.length);
    }

    // A line where dropped rows would go; null hides it.
    showDropLine(index) {
        if (index === null) {
            this.dropLine?.remove();
            this.dropLine = null;
            return;
        }
        if (!this.dropLine) {
            this.dropLine = document.createElement("div");
            this.dropLine.className = "mensa-sheet__drop-line";
            this.dropLine.setAttribute("aria-hidden", "true");
            this.scroller.appendChild(this.dropLine);
        }
        const outer = this.scroller.getBoundingClientRect();
        const top = this.tbody.getBoundingClientRect().top - outer.top + this.scroller.scrollTop - this.scroller.clientTop;
        this.dropLine.style.top = `${top + index * (this.rowHeight || 0) - 1}px`;
        this.dropLine.style.width = `${this.table.offsetWidth}px`;
    }

    disconnect() {
        if (this.frame) cancelAnimationFrame(this.frame);
        this.resizeObserver.disconnect();
        this.unsubscribe();
        this.scroller.remove();
        this.errorList?.remove();
    }
}

export default SheetRenderer;
