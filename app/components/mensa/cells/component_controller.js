import ApplicationController from "mensa/controllers/application_controller";
import { patch, post } from "@rails/request.js";

// A table's selected cell, moved with the arrows, edited in place, and the
// table's commands (keys that do something to the selected row).
//
// The table is rendered again after every change, so what's selected (the
// row's id and the column) is kept on the table's element, which stays, and
// picked up again when this controller connects.
export default class CellsController extends ApplicationController {
    static values = {
        rowsUrl: String,
        commandsUrl: String,
        commands: Array,
        texts: Object,
    };

    connect() {
        super.connect();
        // The row the server says to select (after a command), and to edit
        const view = this.element.closest("[data-mensa-table-target='view']");
        const host = this.host;
        if (view && host && view.dataset.mensaSelectId) {
            host.dataset.mensaSelectedId = view.dataset.mensaSelectId;
            if (view.dataset.mensaEdit) host.dataset.mensaEdit = view.dataset.mensaEdit;
        }
        this.restore();
    }

    get host() {
        return this.element.closest(".mensa-table");
    }

    // --- Selection ---

    get rows() {
        return Array.from(this.element.querySelectorAll("tbody tr[data-mensa-id]")).filter(
            (row) => !row.classList.contains("hidden"),
        );
    }

    cellsOf(row) {
        return Array.from(row.querySelectorAll("td[data-mensa-column]"));
    }

    get selectedCell() {
        return this.element.querySelector("td.mensa-table__cell--selected");
    }

    get selectedRow() {
        return this.selectedCell?.closest("tr") || null;
    }

    select(cell, { focus = true } = {}) {
        if (!cell) return;
        this.element.querySelectorAll(".mensa-table__cell--selected").forEach((el) => el.classList.remove("mensa-table__cell--selected"));
        this.element.querySelectorAll(".mensa-table__row--selected").forEach((el) => el.classList.remove("mensa-table__row--selected"));
        cell.classList.add("mensa-table__cell--selected");
        const row = cell.closest("tr");
        row.classList.add("mensa-table__row--selected");

        const host = this.host;
        if (host) {
            host.dataset.mensaSelectedId = row.dataset.mensaId;
            host.dataset.mensaSelectedColumn = cell.dataset.mensaColumn;
        }
        if (focus) {
            cell.setAttribute("tabindex", "-1");
            cell.focus({ preventScroll: true });
            cell.scrollIntoView({ block: "nearest", inline: "nearest" });
        }
    }

    // After a render: the row and column kept, and editing when asked
    restore() {
        const host = this.host;
        // Not while editing: that's where the user is
        if (!host || !host.dataset.mensaSelectedId || this.editor) return;

        const row = this.element.querySelector(`tbody tr[data-mensa-id="${CSS.escape(host.dataset.mensaSelectedId)}"]`);
        if (!row) return;

        const cells = this.cellsOf(row);
        let cell = cells.find((each) => each.dataset.mensaColumn === host.dataset.mensaSelectedColumn) || cells[0];
        const edit = host.dataset.mensaEdit;
        delete host.dataset.mensaEdit;
        if (edit === "first") {
            cell = cells.find((each) => each.dataset.mensaEditable) || cell;
        }
        const focus = host.contains(document.activeElement) || document.activeElement === document.body || edit !== undefined;
        this.select(cell, { focus });
        if (edit && cell?.dataset.mensaEditable) this.beginEdit(cell);
    }

    // In the capture phase, before the row's link: an editable cell, or the
    // field editing it, isn't the row's link
    click(event) {
        if (this.editor && this.editor.contains(event.target)) {
            event.stopPropagation();
            return;
        }
        const cell = event.target.closest("td[data-mensa-column]");
        if (!cell || !this.element.contains(cell)) return;
        if (event.target.closest("a, button, input, select, textarea")) return;

        this.select(cell);
        if (cell.dataset.mensaEditable) event.stopPropagation();
    }

    doubleClick(event) {
        const cell = event.target.closest("td[data-mensa-editable]");
        if (!cell || (this.editor && this.editor.contains(event.target))) return;
        event.preventDefault();
        this.select(cell);
        this.beginEdit(cell);
    }

    // --- Keys ---

    keydown(event) {
        if (this.editor) return this.editorKeydown(event);
        // Keys in a field of a cell (a render block's) are the field's
        if (event.target.closest("input, select, textarea, [contenteditable]")) return;

        const cell = this.selectedCell;
        if (!cell) {
            if (["ArrowDown", "ArrowUp"].includes(event.key) && this.rows[0]) {
                event.preventDefault();
                this.select(this.cellsOf(this.rows[0])[0]);
            }
            return;
        }

        const command = this.commandsValue.find((each) => this.matches(event, each.key));
        if (command) {
            event.preventDefault();
            this.run(command.name, cell.closest("tr").dataset.mensaId);
            return;
        }

        switch (event.key) {
            case "ArrowUp":
                event.preventDefault();
                return this.moveRow(-1);
            case "ArrowDown":
                event.preventDefault();
                return this.moveRow(1);
            case "ArrowLeft":
                event.preventDefault();
                return this.moveCell(-1);
            case "ArrowRight":
                event.preventDefault();
                return this.moveCell(1);
            case "Home":
                event.preventDefault();
                return this.select(this.cellsOf(this.selectedRow)[0]);
            case "End":
                event.preventDefault();
                return this.select(this.cellsOf(this.selectedRow).at(-1));
            case "Enter":
            case "F2":
                if (cell.dataset.mensaEditable) {
                    event.preventDefault();
                    this.beginEdit(cell);
                }
                return;
            case "Escape":
                return;
        }

        // Typing starts editing, with what's typed
        if (event.key.length === 1 && !event.ctrlKey && !event.metaKey && !event.altKey && cell.dataset.mensaEditable) {
            event.preventDefault();
            this.beginEdit(cell, event.key);
        }
    }

    moveRow(step) {
        const rows = this.rows;
        const index = rows.indexOf(this.selectedRow);
        const target = rows[index + step];
        if (!target) return;
        const column = this.selectedCell.dataset.mensaColumn;
        const cells = this.cellsOf(target);
        this.select(cells.find((each) => each.dataset.mensaColumn === column) || cells[0]);
    }

    moveCell(step) {
        const cells = this.cellsOf(this.selectedRow);
        const target = cells[cells.indexOf(this.selectedCell) + step];
        if (target) this.select(target);
    }

    // "Alt+Shift+ArrowUp": its modifiers exactly, and its key. Ctrl is also
    // Cmd, for macOS
    matches(event, key) {
        if (!key) return false;
        const parts = key.split("+");
        const name = parts.pop();
        const mods = new Set(parts.map((part) => part.toLowerCase()));
        const ctrl = event.ctrlKey || event.metaKey;
        if (mods.has("ctrl") !== ctrl) return false;
        if (mods.has("alt") !== event.altKey) return false;
        if (mods.has("shift") !== event.shiftKey) return false;
        const pressed = event.key.length === 1 ? event.key.toLowerCase() : event.key;
        return pressed === (name.length === 1 ? name.toLowerCase() : name);
    }

    // --- Editing ---

    beginEdit(cell, typed = null) {
        if (!cell?.dataset.mensaEditable || this.editor) return;

        const as = cell.dataset.mensaEditAs || "text";
        const value = cell.dataset.mensaEditValue || "";
        let input;
        if (as === "select") {
            input = document.createElement("select");
            let options = [];
            try {
                options = JSON.parse(cell.dataset.mensaEditCollection || "[]");
            } catch (e) { }
            options.forEach(([label, optionValue]) => {
                const option = document.createElement("option");
                option.value = optionValue;
                option.textContent = label;
                option.selected = optionValue === value;
                input.appendChild(option);
            });
        } else {
            input = document.createElement("input");
            input.type = { number: "number", date: "date", time: "time" }[as] || "text";
            if (as === "number") input.step = "any";
            input.value = typed !== null && input.type === "text" ? typed : value;
        }
        input.className = "mensa-table__editor";
        input.dataset.original = value;

        this.editing = { cell, html: cell.innerHTML };
        this.editor = input;
        cell.classList.add("mensa-table__cell--editing");
        cell.classList.remove("mensa-table__cell--error");
        cell.removeAttribute("title");
        this.placeEditor(cell, input);
        input.addEventListener("blur", () => this.commit());
        input.focus();
        if (input.select && typed === null && input.type === "text") input.select();
    }

    // The editor lies over the cell, so the row keeps its height and the
    // column its width: the cell's content stays, hidden, and the editor takes
    // its place in the cell's font, its text where the content's was. A
    // tree's indent and toggle stay visible before it.
    placeEditor(cell, input) {
        const style = getComputedStyle(cell);
        const indent = cell.querySelector(".mensa-tree__indent");
        const content = document.createElement("span");
        content.className = "mensa-table__editing-content";
        [...cell.childNodes].filter((node) => node !== indent).forEach((node) => content.appendChild(node));
        cell.append(content, input);

        const indented = indent ? Math.max(content.offsetLeft - 4, 0) : 0;
        Object.assign(input.style, {
            position: "absolute",
            top: "0",
            bottom: "0",
            left: `${indented}px`,
            right: "0",
            width: "auto",
            height: "100%",
            margin: "0",
            boxSizing: "border-box",
            fontFamily: style.fontFamily,
            fontSize: style.fontSize,
            fontWeight: style.fontWeight,
            lineHeight: style.lineHeight,
            paddingTop: "0",
            paddingBottom: "0",
            paddingLeft: indent ? "4px" : style.paddingLeft,
            paddingRight: input.tagName === "SELECT" ? "" : style.paddingRight
        });
    }

    editorKeydown(event) {
        event.stopPropagation();
        switch (event.key) {
            case "Enter":
                event.preventDefault();
                return this.commit();
            case "Escape":
                event.preventDefault();
                return this.cancel();
            case "Tab": {
                event.preventDefault();
                const next = this.neighbourEditable(this.editing.cell, event.shiftKey ? -1 : 1);
                return this.commit(next);
            }
        }
    }

    // The editable cell after (or before) cell, on to the next rows
    neighbourEditable(cell, step) {
        const all = this.rows.flatMap((row) => this.cellsOf(row)).filter((each) => each.dataset.mensaEditable);
        return all[all.indexOf(cell) + step] || null;
    }

    cancel() {
        if (!this.editing) return;
        const { cell, html } = this.editing;
        this.editing = null;
        this.editor = null;
        cell.innerHTML = html;
        cell.classList.remove("mensa-table__cell--editing");
        this.select(cell);
    }

    // Saves what's edited when it changed, then selects next (and edits it)
    async commit(next = null) {
        if (!this.editing || this.committing) return;
        const { cell } = this.editing;
        const input = this.editor;
        const value = input.value;
        const host = this.host;

        if (value === input.dataset.original) {
            this.cancel();
            if (next) {
                this.select(next);
                this.beginEdit(next);
            }
            return;
        }

        this.committing = true;
        const html = this.editing.html;
        this.editing = null;
        this.editor = null;
        const row = cell.closest("tr");
        if (host) {
            const target = next || cell;
            host.dataset.mensaSelectedId = target.closest("tr").dataset.mensaId;
            host.dataset.mensaSelectedColumn = target.dataset.mensaColumn;
            if (next) host.dataset.mensaEdit = "cell";
        }

        try {
            const response = await patch(this.memberUrl(this.rowsUrlValue, row.dataset.mensaId), {
                body: JSON.stringify({ column: cell.dataset.mensaColumn, value, ...this.tableState() }),
                contentType: "application/json",
                responseKind: "turbo-stream",
            });
            if (!response.ok) {
                let errors = [];
                try {
                    errors = (await response.json).errors || [];
                } catch (e) { }
                if (host) delete host.dataset.mensaEdit;
                // Still editing, with what didn't save
                this.editing = { cell, html };
                this.editor = input;
                this.showError(cell, errors.join(", ") || this.textsValue.not_saved);
            }
        } finally {
            this.committing = false;
        }
    }

    showError(cell, message) {
        cell.classList.add("mensa-table__cell--error");
        cell.setAttribute("title", message);
        if (this.editor) {
            this.editor.setCustomValidity(message);
            this.editor.reportValidity();
            this.editor.addEventListener("input", () => this.editor?.setCustomValidity(""), { once: true });
            this.editor.focus();
        }
    }

    // --- Commands ---

    async run(name, id) {
        if (this.running) return;
        this.running = true;
        try {
            const url = new URL(this.commandsUrlValue, window.location.origin);
            url.pathname += `/${encodeURIComponent(name)}/${encodeURIComponent(id)}`;
            const response = await post(url.toString(), {
                body: JSON.stringify(this.tableState()),
                contentType: "application/json",
                responseKind: "turbo-stream",
            });
            // The rows are rendered again, with the row to select
            await response;
        } finally {
            this.running = false;
        }
    }

    // The table as the user sees it, to render it again the same way
    tableState() {
        const table = this.host?.["mensa-table"];
        const state = table?.requestState ? table.requestState() : {};
        const frame = this.element.closest("turbo-frame");
        return { ...state, turbo_frame_id: frame?.id };
    }
}
