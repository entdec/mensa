// application_controller.js
import { Controller } from '@hotwired/stimulus'

export default class ApplicationController extends Controller {
  connect() {
    this.element[this.identifier] = this
  }

  // Turbo streams re-render parts of the table via Mensa's own controllers, so the keys
  // rendered on the page's table element are the only stable ones.
  // The layout key (column order, hidden columns) is per table.
  get tableStorageKey() {
    return this.element.closest('.mensa-table')?.dataset.mensaTableStorageKeyValue
  }

  // The state key (page, filters, order, view, grouping, folds, ...) is per table and params.
  get tableStateKey() {
    return this.element.closest('.mensa-table')?.dataset.mensaTableStateKeyValue
  }

  // Appends a member id to a collection URL while keeping its query string
  // (e.g. the table's params[...]) intact.
  memberUrl(collectionUrl, id) {
    const url = new URL(collectionUrl, window.location.origin)
    url.pathname += `/${encodeURIComponent(id)}`
    return url.toString()
  }

  getController(element, identifier) {
    return this.application.getControllerForElementAndIdentifier(element, identifier)
  }

  triggerEvent(el, name, data) {
    let event
    if (typeof window.CustomEvent === 'function') {
      event = new CustomEvent(name, { detail: data, cancelable: true, bubbles: true })
    } else {
      event = document.createEvent('CustomEvent')
      event.initCustomEvent(name, true, true, data)
    }
    el.dispatchEvent(event)
  }

  elementScrolled(element) {
    if (element.scrollHeight - Math.round(element.scrollTop) === element.clientHeight) {
      return true
    }
    return false
  }

  debouncedHover(element, timeout, handler) {
    var timeoutId = null
    element.addEventListener(marker, 'mouseover', function () {
      timeoutId = setTimeout(handler, timeout)
    })

    element.addEventListener(marker, 'mouseout', function () {
      clearTimeout(timeoutId)
    })
  }
}
