import ApplicationController from "mensa/controllers/application_controller";

// Folds a tree's rows (`tree` tables): a row's toggle hides the rows below it
// that are deeper, which are its descendants as rows come depth first. Folded
// rows are remembered per table and params, by their ids.
export default class TreeController extends ApplicationController {
    static targets = ["row"];

    get storageKey() {
        return `mensa:folded_rows:${this.tableStateKey || this.tableStorageKey}`;
    }

    connect() {
        super.connect();
        this.folded = new Set(this._load());
        this.apply();
    }

    toggle(event) {
        // Not the row's link
        event.preventDefault();
        event.stopPropagation();
        const row = event.currentTarget.closest("tr");
        this.setFolded(row, !this.folded.has(row.dataset.mensaId));
    }

    setFolded(row, folded) {
        if (!row || !row.querySelector(".mensa-tree__toggle")) return;

        const id = row.dataset.mensaId;
        if (folded) {
            this.folded.add(id);
        } else {
            this.folded.delete(id);
        }
        this._save();
        this.apply();
    }

    isFolded(row) {
        return this.folded.has(row.dataset.mensaId);
    }

    hasChildren(row) {
        return !!row.querySelector(".mensa-tree__toggle");
    }

    // The row it's under, the nearest one before it that is less deep
    parentOf(row) {
        const depth = this._depth(row);
        let previous = row.previousElementSibling;
        while (previous) {
            if (previous.dataset.mensaDepth !== undefined && this._depth(previous) < depth) return previous;
            previous = previous.previousElementSibling;
        }
        return null;
    }

    apply() {
        let foldedAt = null;
        this.rowTargets.forEach((row) => {
            const depth = this._depth(row);
            if (foldedAt !== null && depth > foldedAt) {
                row.classList.add("hidden");
                return;
            }
            foldedAt = null;
            row.classList.remove("hidden");

            const toggle = row.querySelector(".mensa-tree__toggle");
            const folded = toggle && this.folded.has(row.dataset.mensaId);
            if (toggle) toggle.setAttribute("aria-expanded", (!folded).toString());
            if (folded) foldedAt = depth;
        });
        this.triggerEvent(this.element, "mensa:layout", {});
    }

    _depth(row) {
        return parseInt(row.dataset.mensaDepth || "0", 10);
    }

    _load() {
        try {
            return JSON.parse(window.localStorage.getItem(this.storageKey) || "[]");
        } catch (e) {
            return [];
        }
    }

    _save() {
        try {
            if (this.folded.size > 0) {
                window.localStorage.setItem(this.storageKey, JSON.stringify([...this.folded]));
            } else {
                window.localStorage.removeItem(this.storageKey);
            }
        } catch (e) { }
    }
}
