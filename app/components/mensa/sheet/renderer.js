import { formatValue } from "mensa/sheet/values";

// Draws a sheet's model as a grid: the header, and only the rows in view
// (plus OVERSCAN either side) between two spacers that keep the scroll height.
// Rows are indexed 0…model.rows.length, the last being the empty row below
// the last; columns 0…model.columns.length - 1. Cells carry data-row and
// data-col.
//
// What's selected is asked of options.selection() ({anchor, focus}) and
// options.range() ({top, left, bottom, right}), so the controller owns it.
const OVERSCAN = 10;
const COLUMN_WIDTH = "12rem";
const ROW_NUMBER_WIDTH = "3.5rem";

export class SheetRenderer {
    constructor(element, model, options = {}) {
        this.element = element;
        this.model = model;
        this.options = options;
        this.i18n = options.i18n || {};
        this.id = options.id || `mensa-sheet-${Math.random().toString(36).slice(2, 10)}`;
        // Bumped on every change of the model: the drawn rows are kept while
        // it and the rows in view stay the same.
        this.version = 0;
        this.unsubscribe = model.onChange(() => this.version++);
        this.build();
    }

    // The empty row below the last counts as a row.
    get rowCount() {
        return this.model.rows.length + 1;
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
    // drawn cell stays the same element, so a double click lands on it).
    // invalidate() forces a full redraw (an editor registered later).
    invalidate() {
        this.version++;
    }

    render() {
        const columns = this.model.columns;
        this.table.setAttribute("aria-rowcount", this.rowCount + 1);
        this.table.setAttribute("aria-colcount", columns.length + 1);
        this.table.style.width = `max(100%, calc(${ROW_NUMBER_WIDTH} + ${columns.length} * ${COLUMN_WIDTH}))`;

        const signature = columns.map((column) => `${column.key}:${column.label}:${column.type}`).join("|");
        if (signature !== this.columnsSignature) {
            this.columnsSignature = signature;
            this.renderHeader(columns);
        }

        const { first, last } = this.visibleRows();
        const drawn = `${this.version}:${first}:${last}:${this.rowHeight}`;
        if (drawn === this.drawn) return this.renderSelection();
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

    renderHeader(columns) {
        const cols = [this.col(ROW_NUMBER_WIDTH), ...columns.map(() => this.col(COLUMN_WIDTH))];
        this.colgroup.replaceChildren(...cols);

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
            th.textContent = column.label;
            tr.appendChild(th);
        });
        this.thead.replaceChildren(tr);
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
        const data = this.model.rows[row];
        const tr = document.createElement("tr");
        tr.className = "mensa-sheet__row";
        tr.setAttribute("role", "row");
        tr.setAttribute("aria-rowindex", row + 2);
        tr.dataset.row = row;
        if (!data) tr.classList.add("mensa-sheet__row--new");

        const number = document.createElement("th");
        number.className = "mensa-sheet__row-number";
        number.setAttribute("role", "rowheader");
        number.setAttribute("aria-colindex", 1);
        number.dataset.row = row;
        number.textContent = data ? row + 1 : "";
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
        if (column.readonly) {
            td.classList.add("mensa-sheet__cell--readonly");
            td.setAttribute("aria-readonly", "true");
        }

        const value = data ? data[column.key] : undefined;
        td.textContent = formatValue(column.type, value, this.model.locale, column);

        if (data && this.model.invalid(data.id, column.key)) {
            td.classList.add("mensa-sheet__cell--invalid");
            const empty = value === undefined || value === null || value === "";
            td.title = (empty && column.required ? this.i18n.required : this.i18n.invalid) || "";
        }

        this.markSelection(td, row, col);
        return td;
    }

    // Updates only what's selected, on the cells drawn.
    renderSelection() {
        this.tbody.querySelectorAll("td[data-col]").forEach((td) => this.markSelection(td, +td.dataset.row, +td.dataset.col));
        const focus = this.options.selection?.()?.focus;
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
        const numbers = this.thead.querySelector(".mensa-sheet__row-number")?.offsetWidth || 0;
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

    disconnect() {
        if (this.frame) cancelAnimationFrame(this.frame);
        this.resizeObserver.disconnect();
        this.unsubscribe();
        this.scroller.remove();
    }
}

export default SheetRenderer;
