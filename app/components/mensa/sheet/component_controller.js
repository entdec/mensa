import ApplicationController from "mensa/controllers/application_controller";
import { SheetModel } from "mensa/sheet/model";
import { SheetView } from "mensa/sheet/view";
import { parseTSV, toTSV, formatValue } from "mensa/sheet/values";
import { readLines } from "mensa/sheet/lines";
import { SheetRenderer } from "mensa/components/sheet/renderer";
import { SheetStructure } from "mensa/components/sheet/structure";
import { SheetEditors, parseForEditors, valueText } from "mensa/components/sheet/editors";

// A sheet: its model made from the config, drawn by the renderer, a selected
// cell moved and edited as in tables, and the form's hidden input written
// after every change (settled), when the form is submitted and when the page
// calls element.flush().
//
// The selection is {anchor, focus}, each {row, col}: display indexes, of the
// rows the view shows (mensa/sheet/view; the empty row below the last being
// view.length), and the model's columns. rowAt(row) is the model's row shown
// there: what's done to the model goes by its id, or by the view's model
// indexes (the model's clear and paste take the view). Unfiltered, display
// and model indexes are the same. range() is the rectangle between them.
// Copy, cut and paste work on it, as do Delete and the undo keys. A selected
// column (column: true) runs from the first row to the last, whatever rows
// its anchor and focus are on; a selection made by row (row: true) is one of
// whole rows for the row menu, also in a sheet of one column.
//
// Rows and columns as a whole (their menus, dragging rows, column widths,
// a column's filter) are the structure's (mensa/components/sheet/structure),
// how cells are edited by their type the editors'
// (mensa/components/sheet/editors). Filters are a view: never submitted nor
// kept. Above the grid, while some row has an error or rows are filtered, a
// bar has the errors filter, how many rows are shown and Clear filters; the
// page turns the errors filter on or off with element.filterErrors(on).
//
// Columns take a hint (their header's title) and a class (on their header and
// cells), from the column's options or the page's element.setColumn(key,
// {hint, className}). The sheet tells the page its columns (a bubbling
// mensa:sheet-columns, detail: {columns: [{key, label, type, extra}]}) once
// drawn (after the rows load, with rows_url:) and whenever they change.
//
// Rows from rows_url: come as one JSON object, or as JSON lines read as they
// arrive (see load). While they're read element.loading is true; until the
// last is in (also when the load fails partway: incomplete) filters, sorting
// and an extra column's type are off and no row is added past the last.
const WRITE_DELAY = 150;

export default class SheetComponentController extends ApplicationController {
    static targets = ["config", "input"];

    connect() {
        super.connect();
        // What an earlier connection left: a disconnect after this one, while it
        // still loads or when it failed, mustn't tear it down again, nor a write
        // flush its model into the input.
        clearTimeout(this.writeTimer);
        this.writeTimer = null;
        this.editors = this.renderer = this.structure = this.unsubscribe = this.listeners = this.model = this.view = this.fetching = this.loading = this.progress = null;
        this.reading = this.incomplete = this.errorsFilterWaits = false;
        this.received = 0;
        this.config = JSON.parse(this.configTarget.textContent || "{}");
        this.i18n = this.config.i18n || {};
        // A page restored from Turbo's cache has the grid drawn already
        this.element
            .querySelectorAll(
                ":scope > .mensa-sheet__scroller, :scope > .mensa-sheet__status, :scope > .mensa-sheet__loading, :scope > .mensa-sheet__progress, :scope > .mensa-sheet__clipboard, :scope > .mensa-sheet__menu, :scope > .mensa-sheet__error-messages, :scope > .mensa-sheet__filters, :scope > .mensa-sheet__filter",
            )
            .forEach((element) => element.remove());
        // Before the rows are there, or while they load, it's the filter the sheet starts with once they're in;
        // after a load that failed partway it stays off
        this.element.filterErrors = (on) => {
            if (this.view && !this.reading && !this.incomplete) this.filterErrors(on);
            else this.config.filterErrors = !!on;
        };
        // Whether rows are being read from the url
        Object.defineProperty(this.element, "loading", { get: () => this.reading, configurable: true });
        // A column's hint and class, from the page: before the rows are there, on what the model starts from
        this.element.setColumn = (key, attributes) => this.setColumn(key, attributes);
        // The columns as mensa:sheet-columns has them, to read once a listener is attached
        this.element.columns = () => this.columnsJSON();
        // What's typed in an open cell saved, and the input written now, as when the form is submitted: for a page
        // that reads the input (or sends the form) itself. Nothing to write before the rows are there.
        this.element.flush = () => {
            if (this.model) this.flush();
        };
        if (this.config.rowsUrl) this.load(this.config.rowsUrl);
        else this.start(new SheetModel(this.modelOptions({ rows: this.config.rows || [] })), this.config.errors);
    }

    modelOptions(options) {
        return {
            columns: this.config.columns || [],
            extraColumns: this.config.extraColumns,
            extraTypes: this.config.extraTypes,
            locale: this.config.locale,
            columnLabel: (n) => (this.i18n.column_label || "Column %{n}").replace("%{n}", n),
            parse: parseForEditors,
            // Cells not edited (an app's editor not registered, an edit waited for) aren't cleared or pasted into
            locked: (column, row) => this.editors.locked(column, row),
            ...options,
        };
    }

    // The rows from the url ({rows: [[id, values…]], errors}): the sheet says
    // it's loading, then is built with them; or says they didn't load (also
    // when a row's values aren't one per column), and its input stays empty,
    // so what is submitted isn't taken for the sheet. A response of JSON lines
    // (its Content-Type ndjson) is read as it arrives (see loadLines).
    async load(url) {
        this.element.setAttribute("aria-busy", "true");
        this.loading = this.message(this.i18n.loading || "Loading…", "status");
        const fetching = (this.fetching = new AbortController());
        this.reading = true;
        let data, model;
        try {
            const response = await fetch(url, {
                credentials: "same-origin",
                headers: { Accept: "application/json" },
                signal: fetching.signal,
            });
            if (!response.ok) throw new Error(`${response.status} ${response.statusText}`);
            if ((response.headers.get("Content-Type") || "").includes("ndjson")) return await this.loadLines(response, fetching);
            data = await response.json();
            if (!Array.isArray(data?.rows)) throw new Error("the rows are missing");
            model = SheetModel.fromCompact(this.modelOptions({ columns: this.config.columns || [], rows: data.rows }));
        } catch (error) {
            if (error.name === "AbortError" || fetching.signal.aborted) return;
            console.error(error);
            this.reading = false;
            this.loadFailed();
            return;
        }
        // Not in the try: a fault in building the sheet isn't the rows not loading
        this.loading.remove();
        this.reading = false;
        try {
            this.start(model, data.errors, { loaded: true });
        } finally {
            this.element.removeAttribute("aria-busy");
        }
        this.element.dispatchEvent(new CustomEvent("mensa:sheet-loaded", { bubbles: true }));
    }

    // Rows as JSON lines: {"total": n} (optional) first, then lines of
    // {"rows": [[id, values…]], "errors": {…}}. The sheet is drawn, and can
    // be edited, from the first line with rows; each later one is appended
    // (as rows given, not undone) and its errors added, a counter under the
    // grid saying how many are in, and the page told (a bubbling
    // mensa:sheet-rows, detail: {loaded, total}: loaded the rows received, not
    // the rows the sheet has after the user's inserts and deletes). A line
    // with neither rows nor a total is skipped. After the last the counter
    // goes, the empty row below the last shows, filters and sorting come on
    // (and filter_errors applies, once a cell being typed in is closed), the
    // whole sheet is written to the input and mensa:sheet-loaded is sent. A
    // load that fails partway (also one ending with fewer rows than its
    // total) says so under the rows that came, which stay: changes to them
    // can be saved, the whole sheet's input stays empty, and filters and
    // sorting stay off (an order of some of the rows is no order).
    async loadLines(response, fetching) {
        let total = null;
        let model = null;
        try {
            for await (const line of readLines(response.body)) {
                if (fetching.signal.aborted) return;
                // A line of rows; or of the total; anything else (another key, a total of null) isn't for the sheet
                const object = line !== null && typeof line === "object" && !Array.isArray(line);
                if (!object || !("rows" in line)) {
                    if (object && Number.isFinite(line.total)) total = line.total;
                    continue;
                }
                if (!Array.isArray(line.rows)) throw new Error("the rows are missing");
                if (model) {
                    this.appendLine(line, total);
                    continue;
                }
                // Until a line has rows there's nothing to draw
                if (line.rows.length === 0) continue;
                model = SheetModel.fromCompact(this.modelOptions({ columns: this.config.columns || [], rows: line.rows }));
                this.startLines(model, line.errors, total);
            }
            if (fetching.signal.aborted) return;
            // A stream that ends before the rows it announced was broken off, also when it closed as it should
            // (a proxy or the app ending it after an error): the rows that came aren't the sheet
            if (total !== null && this.received < total) throw new Error(`${this.received} of ${total} rows arrived`);
            if (!model) this.startLines(SheetModel.fromCompact(this.modelOptions({ columns: this.config.columns || [], rows: [] })), null, total);
        } catch (error) {
            if (error.name === "AbortError" || fetching.signal.aborted) return;
            console.error(error);
            this.reading = false;
            // Nothing drawn yet (or drawing it failed): said in place of the grid
            if (!model || !this.renderer) return this.loadFailed();
            this.renderFilterBar();
            this.showProgress(this.i18n.load_failed || "The rows couldn't be loaded.", "alert");
            return;
        }
        this.finishLines();
    }

    // The first line's rows drawn, the rest still to come.
    startLines(model, errors, total) {
        this.loading.remove();
        this.incomplete = true;
        this.received = model.rows.length;
        try {
            this.start(model, errors, { loaded: true });
        } finally {
            this.element.removeAttribute("aria-busy");
        }
        this.rowsRead(total);
    }

    // A later line's rows at the end and its errors with the others; drawn
    // again only where that shows (the rows in view, the grid's height).
    appendLine(line, total) {
        this.model.appendRows(line.rows);
        this.received += line.rows.length;
        const errors = this.readErrors(line.errors);
        for (const rowId in errors) this.errors[rowId] = { ...this.errors[rowId], ...errors[rowId] };
        this.render();
        this.rowsRead(total);
    }

    // How many rows were received: the user's inserts and deletes meanwhile aren't counted.
    rowsRead(total) {
        const loaded = this.received;
        const number = (n) => formatValue("number", n, this.model.locale);
        const text = total === null
            ? (this.i18n.rows_loaded || "%{loaded} rows").replace("%{loaded}", number(loaded))
            : (this.i18n.loading_rows || "Loading rows… %{loaded} of %{total}").replace("%{loaded}", number(loaded)).replace("%{total}", number(total));
        this.showProgress(text, "status");
        this.element.dispatchEvent(new CustomEvent("mensa:sheet-rows", { bubbles: true, detail: { loaded, total } }));
    }

    finishLines() {
        this.reading = this.incomplete = false;
        this.progress?.remove();
        this.progress = null;
        // The empty row below the last, and the rows it may have let in view
        this.renderer.invalidate();
        if (this.config.filterErrors && this.hasErrors()) {
            // Not while a cell is typed in: that would save it and close it under the user's hands
            if (this.editing) this.errorsFilterWaits = true;
            else this.filterErrors(true);
        }
        this.renderFilterBar();
        this.render();
        this.writeInput();
        this.element.dispatchEvent(new CustomEvent("mensa:sheet-loaded", { bubbles: true }));
    }

    // The counter under the grid while rows load, or what went wrong.
    showProgress(text, role) {
        if (!this.progress) {
            this.progress = document.createElement("div");
            this.progress.className = "mensa-sheet__progress";
            this.renderer.scroller.after(this.progress);
        }
        this.progress.setAttribute("role", role);
        this.progress.classList.toggle("mensa-sheet__progress--failed", role === "alert");
        this.progress.textContent = text;
    }

    // In place of the grid: the rows couldn't be loaded.
    loadFailed() {
        this.loading.remove();
        this.loading = this.message(this.i18n.load_failed || "The rows couldn't be loaded.", "alert");
        this.element.removeAttribute("aria-busy");
    }

    // A message in the sheet's box, in place of the grid.
    message(text, role) {
        const element = document.createElement("div");
        element.className = "mensa-sheet__loading";
        element.setAttribute("role", role);
        element.textContent = text;
        this.element.appendChild(element);
        return element;
    }

    // The columns as the event carries them: from the model, or the config's while the rows load.
    columnsJSON() {
        if (this.model) return this.model.columnsJSON();
        return (this.config.columns || []).map((column) => {
            const json = { key: column.key, label: column.label, type: column.type };
            if (column.extra) json.extra = true;
            return json;
        });
    }

    // A column's hint and className (see the model's setColumn), drawn again at once.
    setColumn(key, attributes) {
        // While the rows load there's no model: the config's column is what it will start from
        const target = this.model ? null : (this.config.columns || []).find((column) => column.key === key);
        if (!this.model && !target) throw new Error(`No column ${key}`);
        if (target) {
            for (const name of ["hint", "className"]) {
                const value = attributes?.[name];
                if (value === undefined) continue;
                if (value === null || value === "") delete target[name];
                else target[name] = String(value);
            }
            return;
        }
        const column = this.model.columns[this.model.columnIndex(key)];
        const before = column && [column.hint, column.className];
        this.model.setColumn(key, attributes);
        // Called for every column on every event: drawn again only for a change, and not while the sheet
        // announces its columns (it draws right after, from the version bumped here)
        if (before.every((value, i) => value === [column.hint, column.className][i])) return;
        this.renderer.invalidate();
        if (!this.announcing) this.render();
    }

    // Tells the page the columns, when they differ from what it was last told: a bubbling mensa:sheet-columns.
    announceColumns() {
        const columns = this.columnsJSON();
        const signature = JSON.stringify(columns);
        if (signature === this.announcedColumns) return;
        this.announcedColumns = signature;
        this.announcing = true;
        try {
            this.element.dispatchEvent(new CustomEvent("mensa:sheet-columns", { bubbles: true, detail: { columns } }));
        } finally {
            this.announcing = false;
        }
    }

    // The sheet, drawn and listening, on its model and the app's errors;
    // loaded when its rows came from the url, after the page's scripts ran.
    start(model, errors, { loaded = false } = {}) {
        this.model = model;
        this.view = new SheetView(model, {
            text: (column, value) => valueText(column, value, model.locale),
            emptyText: this.i18n.filter_empty || "(Empty)",
        });
        this.selection = { anchor: { row: 0, col: 0 }, focus: { row: 0, col: 0 } };
        this.editors = new SheetEditors(this);

        this.structure = new SheetStructure(this);
        this.errors = this.readErrors(errors);
        this.renderer = new SheetRenderer(this.element, this.model, {
            view: this.view,
            i18n: this.i18n,
            label: this.config.label,
            sortable: this.structure.sortable,
            selection: () => this.selection,
            range: () => this.range(),
            widths: () => this.structure.widths,
            pending: (row, col) => this.editors.pendingAt(row, col),
            errors: () => this.errors,
            // The empty row below the last waits for the last row
            endRow: () => !this.incomplete,
        });
        this.grid = this.renderer.table;
        this.grid.setAttribute("aria-multiselectable", "true");
        this.status = document.createElement("div");
        this.status.className = "mensa-sheet__status";
        this.status.setAttribute("role", "status");
        this.element.appendChild(this.status);
        this.clipboard = this.clipboardTarget();
        this.filterBar = this.filterBarTarget();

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
            // An app's editor registered after the sheet was drawn
            [document, "mensa:sheet-editor", () => this.editorRegistered()],
        ];
        this.form = this.element.closest("form");
        if (this.form) this.listeners.push([this.form, "submit", () => this.flush(), true]);
        this.listeners.forEach(([target, name, listener, capture]) => target.addEventListener(name, listener, capture));

        this.unsubscribe = this.model.onChange((change) => this.changed(change));
        if (this.config.filterErrors && !this.reading && !this.incomplete && this.errorRowIds().length) this.view.setErrorsFilter(this.errorRowIds());
        this.renderFilterBar();
        this.announcedColumns = null;
        // Rows loaded from the url come after the page's scripts: the page is told before the first draw,
        // which has what it set then, so a page that sees the rows has been told
        if (loaded) this.announceColumns();
        this.render();
        // Rows given without ids are submitted with the ids the model gave them
        this.writeInput();
        if (loaded) return;
        // A frame later: a page's module script that listens may run just after this connects
        this.announceFrame = requestAnimationFrame(() => {
            if (this.model !== model) return;
            this.announceColumns();
            this.render();
        });
    }

    disconnect() {
        this.fetching?.abort();
        this.reading = false;
        this.loading?.remove();
        this.progress?.remove();
        this.editors?.disconnect();
        if (this.writeTimer) this.writeInput();
        this.listeners?.forEach(([target, name, listener, capture]) => target.removeEventListener(name, listener, capture));
        this.unsubscribe?.();
        this.renderer?.disconnect();
        cancelAnimationFrame(this.sayFrame);
        cancelAnimationFrame(this.announceFrame);
        this.status?.remove();
        this.clipboard?.remove();
        this.filterBar?.element.remove();
        this.structure?.disconnect();
        this.view = null;
    }

    // --- Drawing and the input ---

    render() {
        this.renderer.render();
    }

    editorRegistered() {
        this.renderer.invalidate();
        this.render();
    }

    changed(change) {
        this.say("");
        this.clearEditedErrors(change?.rowIds);
        this.dropFiltersOfDeletedColumns();
        this.renderFilterBar();
        // Before drawing, so what the page sets then is drawn at once
        this.announceColumns();
        this.render();
        this.scheduleWrite();
    }

    // The app's errors, {row id: {column key: message, _row: message}}, each
    // with the value it was given for, as {message, value}: an error stays
    // until that cell (for _row, any cell of the row) is edited.
    readErrors(given) {
        const errors = {};
        Object.entries(given || {}).forEach(([rowId, messages]) => {
            const row = this.model.rows[this.model.rowIndex(rowId)];
            if (!row || !messages || typeof messages !== "object") return;
            Object.entries(messages).forEach(([key, message]) => {
                if (message === null || message === undefined || message === "") return;
                errors[row.id] ||= {};
                errors[row.id][key] = { message: String(message), value: this.errorValue(row, key) };
            });
        });
        return errors;
    }

    errorValue(row, key) {
        if (key !== "_row") return JSON.stringify(row[key] ?? null);
        return JSON.stringify(this.model.columns.map((column) => row[column.key] ?? null));
    }

    // Of the rows a change touched (rowIds, see the model's onChange), every
    // row's when it may have touched any (null): an edit takes as long with
    // many errors as with none.
    clearEditedErrors(rowIds = null) {
        for (const rowId of rowIds || Object.keys(this.errors)) {
            const messages = this.errors[rowId];
            if (!messages) continue;
            const row = this.model.rows[this.model.rowIndex(rowId)];
            Object.entries(messages).forEach(([key, error]) => {
                if (row && this.errorValue(row, key) === error.value) return;
                delete messages[key];
            });
            if (Object.keys(messages).length === 0) delete this.errors[rowId];
        }
    }

    scheduleWrite() {
        clearTimeout(this.writeTimer);
        this.writeTimer = setTimeout(() => {
            this.writeInput();
            this.inputTarget.dispatchEvent(new Event("change", { bubbles: true }));
        }, WRITE_DELAY);
    }

    // The whole sheet isn't written before its last row is in: a save then
    // sends an empty input, which the server's parse refuses.
    writeInput() {
        clearTimeout(this.writeTimer);
        this.writeTimer = null;
        if (this.incomplete && this.config.submit !== "changes") {
            this.inputTarget.value = "";
            return;
        }
        const payload = this.config.submit === "changes"
            ? { columns: this.model.columnsJSON(), ...this.model.changes() }
            : this.model.toJSON();
        this.inputTarget.value = JSON.stringify(payload);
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
    // the range grows to it (rows selected staying rows).
    select(row, col, { extend = false } = {}) {
        const focus = this.clamp({ row, col });
        this.selection = { anchor: extend ? this.selection.anchor : focus, focus, row: extend && !!this.selection.row };
        this.renderer.scrollIntoView(focus.row, focus.col);
    }

    // Selects from anchor to focus as given (a column, a row, what was pasted),
    // both clamped, with the focus in view.
    selectRange(anchor, focus, { column = false, row = false } = {}) {
        this.selection = { anchor: this.clamp(anchor), focus: this.clamp(focus), column, row };
        this.renderer.scrollIntoView(this.selection.focus.row, this.selection.focus.col);
    }

    clamp({ row, col }) {
        return {
            // Not below 0 while rows load with none left (no empty row then)
            row: Math.max(Math.min(Math.max(row, 0), this.rowCount - 1), 0),
            col: Math.min(Math.max(col, 0), Math.max(this.columnCount - 1, 0)),
        };
    }

    // The last row a column's selection reaches: the last shown, the empty
    // row below it only when there's none.
    get lastRow() {
        return Math.max(this.view.length - 1, 0);
    }

    // The model's row shown at a display index; undefined for the empty row.
    rowAt(row) {
        return this.renderer.rowAt(row);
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
                return this.selectRange(
                    { row: extend ? anchor.row : target.row, col: this.columnCount - 1 },
                    { row: target.row, col: 0 },
                    { row: true },
                );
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
        return [
            (event) => this.structure.menuKey(event),
            (event) => this.structure.renameKey(event),
            this.rangeKey,
            this.navigationKey,
            this.editingKey,
        ];
    }

    // A cell waiting for an app's edit takes no keys but moving away.
    keydown(event) {
        if (this.editing || event.target !== this.grid) return;
        const { row, col } = this.selection.focus;
        const handlers = this.editors.pendingAt(row, col) ? [this.navigationKey] : this.keyHandlers;
        for (const handler of handlers) {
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

        // Ctrl+Space selects the focused cell's column
        if (event.ctrlKey && !event.metaKey && !event.altKey && !event.shiftKey && key === " ") {
            this.selectTarget({ kind: "column", col: this.selection.focus.col }, false);
            return true;
        }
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
            this.model.clear(this.range(), { rows: this.view });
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
        const { anchor, focus, column, row } = this.selection;
        this.selectRange(anchor, focus, { column, row });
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
        // Space toggles yes/no
        if (event.key === " " && this.model.columns[col]?.type === "boolean") {
            this.edit(row, col);
            return true;
        }
        // Typing starts editing, with what's typed
        if (event.key.length === 1 && this.editors.startsWithTyping(col)) {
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
        const rows = [];
        for (let row = top; row <= Math.min(bottom, this.view.length - 1); row++) rows.push(this.rowAt(row));
        if (!rows.length || !columns.length) return false;
        const grid = rows.map((data) => columns.map((column) => valueText(column, data[column.key], this.model.locale)));

        event.clipboardData.setData("text/plain", toTSV(grid));
        event.clipboardData.setData("text/html", this.htmlTable(grid));
        event.preventDefault();
        return true;
    }

    cut(event) {
        if (this.copy(event)) this.model.clear(this.range(), { rows: this.view });
    }

    // Pasted text goes in from the range's top left cell (one value fills the
    // range), into the rows shown, adding rows (after the last shown), and
    // columns when extra columns are allowed. What's pasted is selected; what
    // didn't fit is said.
    paste(event) {
        if (!this.ownsClipboard(event)) return;
        event.preventDefault();
        const grid = parseTSV(event.clipboardData.getData("text/plain"));
        if (!grid.length) return;

        const range = this.range();
        // While rows load none is added past the last: what's below it isn't pasted
        const rows = grid.length;
        let cut = 0;
        if (this.incomplete && grid.length > 1 && range.top + grid.length > this.view.length) {
            const room = Math.max(this.view.length - range.top, 0);
            for (const cells of grid.slice(room)) cut += cells.filter((text) => text !== "" && text != null).length;
            grid.length = room;
            if (!grid.length) return this.say(this.notFitted(cut));
        }
        // Cut (even when only blank cells were), it's pasted from the range's top left cell: what's left isn't a
        // value to fill it with
        const truncated = grid.length < rows;
        const at = truncated ? { row: range.top, col: range.left } : range;
        const { skipped } = this.model.paste(at, grid, { rows: this.view });
        const fill = !truncated && grid.length === 1 && grid[0].length === 1;
        if (!fill) {
            const width = grid.reduce((max, cells) => Math.max(max, cells.length), 0);
            const bottom = Math.max(Math.min(range.top + grid.length - 1, this.lastRow), range.top);
            this.selectRange({ row: bottom, col: range.left + width - 1 }, { row: range.top, col: range.left });
        } else {
            this.render();
        }
        if (skipped + cut > 0) this.say(this.notFitted(skipped + cut));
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

    // --- Filters ---

    // A column's rows shown for its values (as the view lists them), all of
    // them with null.
    filterColumn(key, values) {
        this.filtersChanged(() => this.view.setColumnFilter(key, values));
    }

    // Only the rows with an error now (on), until it's turned on again; off
    // when no row has one.
    filterErrors(on) {
        this.errorsFilterWaits = false;
        const ids = this.errorRowIds();
        this.filtersChanged(() => this.view.setErrorsFilter(on && ids.length ? ids : null));
    }

    clearFilters() {
        this.structure.filter.close(false);
        this.filtersChanged(() => this.view.clear());
    }

    errorRowIds() {
        return Object.keys(this.errors || {});
    }

    // Whether some row has an error, without listing them all.
    hasErrors() {
        for (const _ in this.errors || {}) return true;
        return false;
    }

    // The selected cell stays on its row when that's still shown, else it
    // goes to the first row.
    filtersChanged(change) {
        // A field open is saved into its own row before the rows shown change
        this.commit();
        const { focus } = this.selection;
        const id = this.rowAt(focus.row)?.id;
        change();
        this.renderer.invalidate();
        this.renderFilterBar();
        const index = id === undefined ? -1 : this.view.displayIndex(this.model.rowIndex(id));
        this.select(index >= 0 ? index : 0, focus.col);
    }

    // A column deleted takes its filter with it: no filter stays on that hides rows and can't be seen. Undoing
    // the delete doesn't bring it back.
    dropFiltersOfDeletedColumns() {
        const gone = this.view.columnFilterKeys.filter((key) => this.model.columnIndex(key) < 0);
        if (gone.length) this.filtersChanged(() => gone.forEach((key) => this.view.setColumnFilter(key, null)));
    }

    filterBarTarget() {
        const element = document.createElement("div");
        element.className = "mensa-sheet__filters";
        const button = (text, className) => {
            const button = document.createElement("button");
            button.type = "button";
            button.className = `mensa-sheet__filters-button ${className}`;
            button.textContent = text;
            return button;
        };
        const errors = button(this.i18n.filter_errors || "Rows with errors", "mensa-sheet__filters-errors");
        errors.setAttribute("aria-pressed", "false");
        errors.addEventListener("click", () => this.filterErrors(!this.view.errorsFiltered));
        const shown = document.createElement("span");
        shown.className = "mensa-sheet__filters-shown";
        const clear = button(this.i18n.clear_filters || "Clear filters", "mensa-sheet__filters-clear");
        clear.addEventListener("click", () => this.clearFilters());
        element.append(errors, shown, clear);
        this.element.insertBefore(element, this.renderer.scroller);
        return { element, errors, shown, clear };
    }

    // The errors filter while some row has an error (or it's on), how many
    // rows are shown and Clear filters while filtered; hidden when neither.
    renderFilterBar() {
        const { element, errors, shown, clear } = this.filterBar;
        const filtered = this.view.filtered;
        // Not while rows load, nor after a load that failed partway: it would miss the rows still to come
        errors.hidden = !(this.view.errorsFiltered || this.hasErrors()) || this.reading || this.incomplete;
        errors.setAttribute("aria-pressed", this.view.errorsFiltered ? "true" : "false");
        shown.hidden = clear.hidden = !filtered;
        if (filtered) {
            shown.textContent = (this.i18n.filter_shown || "%{shown} of %{count} rows shown")
                .replace("%{shown}", this.view.length)
                .replace("%{count}", this.model.rows.length);
        }
        element.hidden = errors.hidden && !filtered;
    }

    // --- Editing ---

    get editing() {
        return this.editors.open;
    }

    edit(row, col, typed = null) {
        this.editors.edit(row, col, typed);
    }

    commit() {
        this.editors.commit();
    }

    // A cell's field closed (saved or cancelled): the errors filter that waited
    // for it applies, after what closed it (Enter going down, a click) is done.
    fieldClosed() {
        if (!this.errorsFilterWaits) return;
        queueMicrotask(() => {
            if (!this.errorsFilterWaits || !this.view || this.editing) return;
            this.filterErrors(true);
        });
    }
}
