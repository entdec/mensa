require "application_system_test_case"

# A sheet as a form field: its cells selected and edited, the form's input
# submitted and read back by Mensa::Sheet.parse (shown in #result).
class SheetTest < ApplicationSystemTestCase
  test "the sheet shows the given rows" do
    visit sheet_url

    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='5'][aria-colcount='4']"
    assert_selector "th", text: "Question"
    assert_equal "What does it cost?", cell(0, 0).text
    assert_equal "12.5", cell(0, 1).text
    assert_equal "12/31/2026", cell(0, 2).text
    assert_equal "When does it ship?", cell(2, 0).text
    assert_equal "", cell(3, 0).text
  end

  test "clicking a cell and typing replaces its value, Enter saves and moves down" do
    visit sheet_url

    cell(0, 0).click
    type "Who pays?"
    assert_selector ".mensa-sheet__editor"
    type :enter

    assert_no_selector ".mensa-sheet__editor"
    assert_equal "Who pays?", cell(0, 0).text
    assert_selected 1, 0
  end

  test "Tab saves and moves right" do
    visit sheet_url

    cell(1, 1).click
    type "7", :tab

    assert_equal "7", cell(1, 1).text
    assert_selected 1, 2
  end

  test "double-clicking a cell opens its editor with its value" do
    visit sheet_url

    cell(1, 0).double_click

    assert_equal "Is it in stock?", find(".mensa-sheet__editor").value
    type " Yes?", :enter
    assert_equal "Is it in stock? Yes?", cell(1, 0).text
  end

  test "Tab at the last column goes on to the next row, Shift+Tab back" do
    visit sheet_url

    cell(0, 2).click
    type :tab
    assert_selected 1, 0
    type [:shift, :tab]
    assert_selected 0, 2

    cell(2, 2).click
    type "1/2/2027", :tab
    assert_no_selector ".mensa-sheet__editor"
    assert_selected 3, 0
  end

  test "Escape cancels" do
    visit sheet_url

    cell(0, 0).click
    type "Not this"
    type :escape

    assert_no_selector ".mensa-sheet__editor"
    assert_equal "What does it cost?", cell(0, 0).text
    assert_selected 0, 0
  end

  test "F2 edits keeping the value" do
    visit sheet_url

    cell(0, 0).click
    type :f2
    type " Exactly?", :enter

    assert_equal "What does it cost? Exactly?", cell(0, 0).text
  end

  test "the arrows, Home and End move the selected cell" do
    visit sheet_url

    cell(0, 0).click
    type :down, :right
    assert_selected 1, 1
    type :end
    assert_selected 1, 2
    type :home
    assert_selected 1, 0
    type :up
    assert_selected 0, 0
  end

  test "a readonly cell doesn't open an editor" do
    visit sheet_url(readonly: 1)

    cell(0, 3).click
    type "x"
    type :f2

    assert_no_selector ".mensa-sheet__editor"
    assert_equal "A1", cell(0, 3).text
  end

  test "typing in the empty row below the last adds a row" do
    visit sheet_url

    cell(3, 0).click
    type "Can I return it?", :enter

    assert_equal "Can I return it?", cell(3, 0).text
    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='6']"
    assert_equal "", cell(4, 0).text

    click_button "Save"
    rows = result["rows"]
    assert_equal 4, rows.size
    assert_equal "Can I return it?", rows.last["question"]
    assert_match(/\Ar_/, rows.last["id"])
  end

  test "submitting sends the edited JSON" do
    visit sheet_url

    cell(1, 1).click
    type "20", :enter
    click_button "Save"

    assert_equal %w[question price due], result["columns"].map { |column| column["key"] }
    rows = result["rows"]
    assert_equal ["1", "2"], rows.first(2).map { |row| row["id"] }
    assert_match(/\Ar_/, rows[2]["id"])
    assert_equal 20, rows[1]["price"]
    assert_equal "2026-12-31", rows[0]["due"]
  end

  test "submitting while a cell is being edited includes the typed value" do
    visit sheet_url

    cell(0, 0).click
    type "Still typing"
    execute_script("document.getElementById('sheet-form').requestSubmit()")

    assert_equal "Still typing", result["rows"][0]["question"]
  end

  test "a sheet taken off the page while editing keeps the typed value in its input" do
    visit sheet_url

    cell(0, 0).click
    type "Typed before leaving"
    execute_script("window.removedSheet = document.querySelector('mensa-sheet'); window.removedSheet.remove()")

    # Stimulus disconnects the controller a moment later
    question = nil
    10.times do
      question = evaluate_script("JSON.parse(window.removedSheet.querySelector('input[type=hidden]').value).rows[0].question")
      break if question == "Typed before leaving"
      sleep 0.5
    end
    assert_equal "Typed before leaving", question
  end

  test "a word in the number column is marked invalid and still submitted" do
    visit sheet_url

    cell(0, 1).click
    type "lots", :enter

    assert_selector "td.mensa-sheet__cell--invalid[data-row='0'][data-col='1'][title=\"Doesn't fit this column's type\"]"
    click_button "Save"
    assert_equal "lots", result["rows"][0]["price"]
  end

  test "ten thousand rows draw only the rows in view" do
    visit sheet_url(rows: 10_000)

    assert_equal "Question 1", cell(0, 0).text
    assert_operator all(".mensa-sheet tr").size, :<, 200
    cell(0, 0).click
    assert_equal cell(0, 0)[:id], find(".mensa-sheet [role='grid']")["aria-activedescendant"]

    execute_script("const s = document.querySelector('.mensa-sheet__scroller'); s.scrollTop = s.scrollHeight")
    assert_selector ".mensa-sheet td", text: "Question 10000"
    assert_selector ".mensa-sheet [role='grid']:not([aria-activedescendant])"
    assert_operator all(".mensa-sheet tr").size, :<, 200
  end

  test "Shift with the arrows selects a range" do
    visit sheet_url

    assert_selector ".mensa-sheet [role='grid'][aria-multiselectable='true']"
    cell(0, 0).click
    type [:shift, :down, :right]

    assert_selected 1, 1
    assert_in_range [0, 0], [0, 1], [1, 0]
  end

  test "dragging across cells selects a range" do
    visit sheet_url

    cell(0, 0).drag_to(cell(2, 1))

    assert_selected 2, 1
    assert_in_range [0, 0], [0, 1], [1, 0], [1, 1], [2, 0]
  end

  test "Shift-click extends the range" do
    visit sheet_url

    cell(0, 0).click
    cell(1, 2).click(:shift)

    assert_selected 1, 2
    assert_in_range [0, 0], [0, 1], [0, 2], [1, 0], [1, 1]
  end

  test "clicking a column's header selects the column, a row's number the row" do
    visit sheet_url

    find(".mensa-sheet th[data-col='1']").click
    assert_selected 0, 1
    assert_in_range [1, 1], [2, 1]
    assert_no_selector ".mensa-sheet td.mensa-sheet__cell--in-range[data-col='0']"

    find(".mensa-sheet th[data-row='1']").click
    assert_selected 1, 0
    assert_in_range [1, 1], [1, 2]
    assert_no_selector ".mensa-sheet td.mensa-sheet__cell--in-range[data-row='0']"
  end

  test "pasting at the last row adds a row and fills the pasted cells" do
    visit sheet_url

    cell(2, 0).click
    paste "a\tb\r\nc\td\r\n"

    assert_equal "a", cell(2, 0).text
    assert_equal "b", cell(2, 1).text
    assert_equal "c", cell(3, 0).text
    assert_equal "d", cell(3, 1).text
    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='6']"
    assert_selected 2, 0
    assert_in_range [2, 1], [3, 0], [3, 1]
  end

  test "pasting wider than the sheet says what didn't fit until the next change" do
    visit sheet_url

    cell(0, 1).click
    paste "1\t2027-01-01\tmore\n2\t2027-01-02\tless"

    assert_equal "1", cell(0, 1).text
    assert_equal "01/01/2027", cell(0, 2).text
    assert_selector ".mensa-sheet [role='status'].mensa-sheet__status", text: "2 cells didn't fit"

    type "5", :enter
    assert_no_selector ".mensa-sheet__status", text: /\S/
  end

  test "one cell that didn't fit is said in the singular, and said again on the same paste" do
    visit sheet_url

    cell(0, 1).click
    paste "1\t2027-01-01\tmore"
    assert_selector ".mensa-sheet__status", exact_text: "1 cell didn't fit"

    paste "1\t2027-01-01\tmore"
    assert_selector ".mensa-sheet__status", exact_text: "1 cell didn't fit"
  end

  test "a readonly cell that didn't fit is said too" do
    visit sheet_url(readonly: 1)

    cell(0, 3).click
    paste "Z9"
    assert_selector ".mensa-sheet__status", exact_text: "1 cell didn't fit"
    assert_equal "A1", cell(0, 3).text
  end

  test "the hidden clipboard field is named and out of the tab order" do
    visit sheet_url

    field = find(".mensa-sheet__clipboard", visible: :all)
    assert_equal "-1", field[:tabindex]
    assert_equal "Questions", field["aria-label"]
    assert_nil field["aria-hidden"]
  end

  test "pasting wider than the sheet adds columns when extra columns are allowed" do
    visit sheet_url(extra: 1)

    cell(0, 1).click
    paste "1\t2027-01-01\tmore"

    assert_selector ".mensa-sheet th[data-col='3']", text: "Column 4"
    assert_equal "more", cell(0, 3).text
    assert_no_selector ".mensa-sheet__status", text: /\S/
  end

  test "copying puts the range on the clipboard as tab-separated text and a table" do
    visit sheet_url

    cell(0, 0).click
    type [:shift, :down, :right]
    data = clipboard_event("copy")

    assert_equal "What does it cost?\t12.5\nIs it in stock?\t3", data["text"]
    assert_includes data["html"], "<table>"
    assert_includes data["html"], "<td>What does it cost?</td>"
    assert_equal "What does it cost?", cell(0, 0).text
  end

  test "cutting copies the range and clears it" do
    visit sheet_url

    cell(0, 1).click
    type [:shift, :down]
    data = clipboard_event("cut")

    assert_equal "12.5\n3", data["text"]
    assert_equal "", cell(0, 1).text
    assert_equal "", cell(1, 1).text
    type [:control, "z"]
    assert_equal "12.5", cell(0, 1).text
    assert_equal "3", cell(1, 1).text
  end

  test "Ctrl+C and Ctrl+V copy and paste through the browser's clipboard" do
    visit sheet_url

    cell(0, 0).click
    type [:control, "c"]
    cell(1, 0).click
    type [:control, "v"]

    assert_equal "What does it cost?", cell(1, 0).text
    assert_equal "mensa-sheet__table", evaluate_script("document.activeElement.className")
  end

  test "copying the empty row below the last leaves the clipboard alone" do
    visit sheet_url

    cell(3, 0).click
    data = clipboard_event("copy")
    assert_equal "", data["text"]
    assert_equal false, data["prevented"]

    data = clipboard_event("cut")
    assert_equal false, data["prevented"]
  end

  test "Shift+Delete and Shift+Backspace clear the range too" do
    visit sheet_url

    cell(0, 0).click
    type [:shift, :delete]
    assert_equal "", cell(0, 0).text

    cell(1, 0).click
    type [:shift, :backspace]
    assert_equal "", cell(1, 0).text
  end

  test "Delete clears the range" do
    visit sheet_url

    cell(0, 0).click
    type [:shift, :down, :right], :delete

    assert_equal "", cell(0, 0).text
    assert_equal "", cell(1, 1).text
    assert_equal "12/31/2026", cell(0, 2).text
  end

  test "Ctrl+Z undoes a paste and Shift+Ctrl+Z redoes it" do
    visit sheet_url

    cell(2, 0).click
    paste "a\tb\r\nc\td\r\n"
    assert_equal "c", cell(3, 0).text

    type [:control, "z"]
    assert_equal "When does it ship?", cell(2, 0).text
    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='5']"
    assert_selected 2, 0

    type [:control, :shift, "z"]
    assert_equal "a", cell(2, 0).text
    assert_equal "d", cell(3, 1).text
  end

  test "Ctrl+Z in an open editor leaves the sheet's changes" do
    visit sheet_url

    cell(0, 0).click
    type "First", :enter
    type "Second"
    type [:control, "z"]
    type :escape

    assert_equal "First", cell(0, 0).text
  end

  private

  def cell(row, col)
    find(".mensa-sheet td[data-row='#{row}'][data-col='#{col}']")
  end

  def type(*keys)
    page.driver.browser.switch_to.active_element.send_keys(*keys)
  end

  def assert_selected(row, col)
    assert_selector ".mensa-sheet td.mensa-sheet__cell--selected[data-row='#{row}'][data-col='#{col}'][aria-selected='true']"
  end

  def assert_in_range(*cells)
    cells.each do |row, col|
      assert_selector ".mensa-sheet td.mensa-sheet__cell--in-range[data-row='#{row}'][data-col='#{col}'][aria-selected='true']"
    end
    assert_selector ".mensa-sheet td.mensa-sheet__cell--in-range", count: cells.size
  end

  # Clipboard events as the browser sends them. Firefox drops a DataTransfer's
  # data given to ClipboardEvent's constructor, so the event gets it as its own.
  def paste(text)
    execute_script(<<~JS, text)
      const data = new DataTransfer()
      data.setData("text/plain", arguments[0])
      const event = new ClipboardEvent("paste", {bubbles: true, cancelable: true})
      Object.defineProperty(event, "clipboardData", {value: data})
      document.activeElement.dispatchEvent(event)
    JS
  end

  def clipboard_event(name)
    execute_script(<<~JS, name)
      const data = new DataTransfer()
      const event = new ClipboardEvent(arguments[0], {bubbles: true, cancelable: true})
      Object.defineProperty(event, "clipboardData", {value: data})
      document.activeElement.dispatchEvent(event)
      return {text: data.getData("text/plain"), html: data.getData("text/html"), prevented: event.defaultPrevented}
    JS
  end

  def result
    JSON.parse(find("#result").text)
  end
end
