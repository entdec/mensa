// A column's filter, for the sheet's structure: a popover under its header
// listing the column's distinct values as shown (the most common first, the
// empty ones as "(Empty)"), each with a check box, and a search field over
// them. Only rows whose value is checked are shown; a change applies at once.
// With more than LIMIT values the most common are listed and the search finds
// the others. Escape closes it, as a click outside it does.
//
// The values come from the sheet's view (mensa/sheet/view), which is what
// filters; the sheet applies a column's values through filterColumn.
const LIMIT = 500;

export class SheetFilter {
    constructor(sheet) {
        this.sheet = sheet;
        this.element = null;
        this.outside = (event) => {
            if (!this.element?.contains(event.target)) this.close(false);
        };
    }

    get i18n() {
        return this.sheet.i18n;
    }

    get isOpen() {
        return !!this.element;
    }

    open(key, anchor) {
        this.close(false);
        const model = this.sheet.model;
        const column = model.columns[model.columnIndex(key)];
        if (!column) return;
        const view = this.sheet.view;
        const t = this.i18n;

        // All its values, once: what's checked is kept by value
        this.key = key;
        this.values = view.distinctValues(key, { limit: Infinity });
        const current = view.columnFilter(key);
        this.checked = new Set(this.values.filter(({ value }) => !current || current.has(value)).map(({ value }) => value));

        const element = document.createElement("div");
        element.className = "mensa-sheet__filter";
        element.setAttribute("role", "dialog");
        element.setAttribute("aria-label", (t.filter_dialog || "Filter %{column}").replace("%{column}", column.label));

        this.search = document.createElement("input");
        this.search.type = "search";
        this.search.className = "mensa-sheet__filter-search";
        this.search.placeholder = t.filter_search || "Search values";
        this.search.setAttribute("aria-label", t.filter_search || "Search values");
        this.search.addEventListener("input", () => this.renderValues());

        this.all = this.checkbox(t.filter_select_all || "Select all", "mensa-sheet__filter-all");
        this.all.input.addEventListener("change", () => this.checkAll(this.all.input.checked));

        this.list = document.createElement("div");
        this.list.className = "mensa-sheet__filter-values";
        this.list.addEventListener("change", (event) => this.checkValue(event.target));

        this.more = document.createElement("p");
        this.more.className = "mensa-sheet__filter-more";
        this.more.textContent = t.filter_more || "More values: search to find them";

        element.append(this.search, this.all.row, this.list, this.more);
        element.addEventListener("keydown", (event) => this.keydown(event));
        this.element = element;
        this.renderValues();
        this.sheet.element.appendChild(element);
        this.place(anchor);
        document.addEventListener("pointerdown", this.outside, true);
        this.search.focus({ preventScroll: true });
    }

    // A check box in a label, and a row for it with what follows it.
    checkbox(text, className, count = null) {
        const row = document.createElement("div");
        row.className = `mensa-sheet__filter-value ${className || ""}`.trim();
        const label = document.createElement("label");
        const input = document.createElement("input");
        input.type = "checkbox";
        const span = document.createElement("span");
        span.textContent = text;
        label.append(input, span);
        row.append(label);
        if (count !== null) {
            const number = document.createElement("span");
            number.className = "mensa-sheet__filter-count";
            number.setAttribute("aria-hidden", "true");
            number.textContent = count;
            row.append(number);
        }
        return { row, input };
    }

    // The values whose text has what's searched, the most common LIMIT.
    listed() {
        const needle = this.search.value.trim().toLocaleLowerCase();
        const found = needle ? this.values.filter(({ text }) => text.toLocaleLowerCase().includes(needle)) : this.values;
        return { values: found.slice(0, LIMIT), more: found.length > LIMIT };
    }

    renderValues() {
        const { values, more } = this.listed();
        this.shown = values;
        this.list.replaceChildren(
            ...values.map(({ value, text, count }, index) => {
                const { row, input } = this.checkbox(text, null, count);
                input.dataset.index = index;
                input.checked = this.checked.has(value);
                return row;
            }),
        );
        this.more.hidden = !more;
        this.all.row.hidden = values.length === 0;
        this.renderAll();
    }

    // Select all is checked when all the values listed are, mixed when some.
    renderAll() {
        const checked = this.shown.filter(({ value }) => this.checked.has(value)).length;
        this.all.input.checked = checked > 0 && checked === this.shown.length;
        this.all.input.indeterminate = checked > 0 && checked < this.shown.length;
    }

    checkValue(input) {
        const value = this.shown[+input.dataset.index]?.value;
        if (value === undefined) return;
        if (input.checked) this.checked.add(value);
        else this.checked.delete(value);
        this.renderAll();
        this.apply();
    }

    checkAll(on) {
        this.shown.forEach(({ value }) => (on ? this.checked.add(value) : this.checked.delete(value)));
        this.list.querySelectorAll("input[type=checkbox]").forEach((input) => (input.checked = on));
        this.renderAll();
        this.apply();
    }

    // All values checked is no filter.
    apply() {
        this.sheet.filterColumn(this.key, this.checked.size === this.values.length ? null : this.checked);
    }

    keydown(event) {
        event.stopPropagation();
        if (event.key === "Escape") {
            event.preventDefault();
            this.close(true);
        }
    }

    // Under the anchor, kept inside the sheet where it fits.
    place(anchor) {
        const host = this.sheet.element.getBoundingClientRect();
        const box = anchor.getBoundingClientRect();
        const left = Math.max(Math.min(box.left - host.left, host.width - this.element.offsetWidth), 0);
        this.element.style.top = `${box.bottom - host.top}px`;
        this.element.style.left = `${left}px`;
    }

    close(refocus) {
        if (!this.element) return;
        document.removeEventListener("pointerdown", this.outside, true);
        this.element.remove();
        this.element = null;
        if (refocus) this.sheet.focusGrid();
    }

    disconnect() {
        this.close(false);
    }
}

export default SheetFilter;
