// The sheet's one popover menu: the row's or the column's actions, opened
// under what it's for. Items are buttons (role menuitem, or menuitemradio
// with checked); the arrows, Home and End move between them, Enter and Space
// activate one, Escape and Tab close the menu. A prompt (renaming) shows a
// field in the menu instead, Enter or a click elsewhere saving and Escape
// cancelling.
//
// open(items, anchor, {label, opener}) takes items as
//   {label, action, checked?} | {separator: true} | {group: label, items: [...]}
// and an anchor element to lie under. onClose is called when it closes, with
// whether focus should go back to the sheet.
export class SheetMenu {
    constructor(host, { onClose } = {}) {
        this.host = host;
        this.onClose = onClose;
        this.element = document.createElement("div");
        this.element.className = "mensa-sheet__menu";
        this.element.setAttribute("role", "menu");
        this.element.hidden = true;
        this.element.addEventListener("keydown", (event) => this.keydown(event));
        this.element.addEventListener("click", (event) => this.click(event));
        this.outside = (event) => {
            if (this.element.contains(event.target)) return;
            // The button that opened it closes it on its click
            if (this.opener && this.opener.contains(event.target)) return;
            const save = this.pendingSave;
            this.close(false);
            save?.();
        };
        host.appendChild(this.element);
    }

    get isOpen() {
        return !this.element.hidden;
    }

    open(items, anchor, { label, opener = null } = {}) {
        this.close(false);
        this.actions = [];
        this.opener = opener;
        if (label) this.element.setAttribute("aria-label", label);
        else this.element.removeAttribute("aria-label");
        this.element.replaceChildren(...items.flatMap((item) => this.build(item)));
        this.element.hidden = false;
        this.place(anchor);
        this.openedAt = performance.now();
        opener?.setAttribute("aria-expanded", "true");
        document.addEventListener("pointerdown", this.outside, true);
        this.items()[0]?.focus({ preventScroll: true });
    }

    build(item) {
        if (item.separator) {
            const separator = document.createElement("div");
            separator.className = "mensa-sheet__menu-separator";
            separator.setAttribute("role", "separator");
            return [separator];
        }
        if (item.group) {
            const group = document.createElement("div");
            group.setAttribute("role", "group");
            group.setAttribute("aria-label", item.group);
            const heading = document.createElement("div");
            heading.className = "mensa-sheet__menu-heading";
            heading.setAttribute("aria-hidden", "true");
            heading.textContent = item.group;
            group.append(heading, ...item.items.flatMap((each) => this.build(each)));
            return [group];
        }

        const button = document.createElement("button");
        button.type = "button";
        button.className = "mensa-sheet__menu-item";
        button.tabIndex = -1;
        button.textContent = item.label;
        if (item.checked === undefined) {
            button.setAttribute("role", "menuitem");
        } else {
            button.setAttribute("role", "menuitemradio");
            button.setAttribute("aria-checked", item.checked ? "true" : "false");
        }
        button.dataset.action = this.actions.length;
        this.actions.push(item.action);
        return [button];
    }

    // Under the anchor, kept inside the sheet where it fits.
    place(anchor) {
        const host = this.host.getBoundingClientRect();
        const box = anchor.getBoundingClientRect();
        const width = this.element.offsetWidth;
        const left = Math.max(Math.min(box.left - host.left, host.width - width), 0);
        this.element.style.top = `${box.bottom - host.top}px`;
        this.element.style.left = `${left}px`;
    }

    items() {
        return Array.from(this.element.querySelectorAll("[role^='menuitem']"));
    }

    click(event) {
        const button = event.target.closest("button[data-action]");
        if (!button) return;
        const action = this.actions[+button.dataset.action];
        this.close(true);
        action?.();
    }

    keydown(event) {
        event.stopPropagation();
        if (event.target.matches?.(".mensa-sheet__menu-input")) return;

        const items = this.items();
        const index = items.indexOf(document.activeElement);
        const to = {
            ArrowDown: index + 1,
            ArrowUp: index - 1,
            Home: 0,
            End: items.length - 1,
        }[event.key];
        if (to !== undefined) {
            event.preventDefault();
            items[(to + items.length) % items.length]?.focus({ preventScroll: true });
            return;
        }
        if (event.key === "Enter" || event.key === " ") {
            event.preventDefault();
            items[index]?.click();
            return;
        }
        if (event.key === "Escape" || event.key === "Tab") {
            event.preventDefault();
            this.close(true);
        }
    }

    // A field in the menu, for a value to type: Enter gives it to save,
    // Escape closes the menu without.
    prompt({ label, value, save }) {
        const field = document.createElement("input");
        field.type = "text";
        field.className = "mensa-sheet__menu-input";
        field.setAttribute("aria-label", label);
        field.value = value;
        this.pendingSave = () => save(field.value);
        field.addEventListener("keydown", (event) => {
            if (event.key === "Enter") {
                event.preventDefault();
                const text = field.value;
                this.close(true);
                save(text);
            } else if (event.key === "Escape") {
                event.preventDefault();
                this.close(true);
            }
        });
        const heading = document.createElement("div");
        heading.className = "mensa-sheet__menu-heading";
        heading.setAttribute("aria-hidden", "true");
        heading.textContent = label;
        this.element.replaceChildren(heading, field);
        this.element.hidden = false;
        this.openedAt = performance.now();
        document.addEventListener("pointerdown", this.outside, true);
        field.focus({ preventScroll: true });
        field.select();
    }

    close(refocus) {
        if (!this.isOpen) return;
        this.element.hidden = true;
        this.pendingSave = null;
        this.element.replaceChildren();
        this.opener?.setAttribute("aria-expanded", "false");
        this.opener = null;
        document.removeEventListener("pointerdown", this.outside, true);
        this.onClose?.(refocus);
    }

    disconnect() {
        document.removeEventListener("pointerdown", this.outside, true);
        this.element.remove();
    }
}

export default SheetMenu;
