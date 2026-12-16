require "application_system_test_case"

# A sheet as a form field: its cells selected and edited, the form's input
# submitted and read back by Mensa::Sheet.parse (shown in #result).
class SheetTest < ApplicationSystemTestCase
  # The window as it was is given back: the browser is shared by the tests.
  teardown { page.driver.browser.manage.window.size = @window_size if @window_size }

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

  test "submitting only the changes sends what was edited and removed" do
    visit sheet_url(changes: 1)

    cell(1, 0).click
    type "Is it here?", :enter
    open_row_menu 2
    choose_in_menu "Delete rows"
    click_button "Save"

    assert_equal ["2"], result["changed"].keys
    assert_equal "Is it here?", result["changed"]["2"]["question"]
    assert_equal ["3"], result["removed"]
    assert_equal [], result["added"]
    assert_nil result["order"]
  end

  test "loads its rows from a URL" do
    visit sheet_url(url: 1)

    assert_cell 0, 0, "What does it cost?"
    assert_equal "12.5", cell(0, 1).text
    assert_equal "When does it ship?", cell(2, 0).text
    assert_no_selector ".mensa-sheet[aria-busy='true']"
    assert_selector ".mensa-sheet__loading", count: 0

    cell(1, 0).click
    type "Is it here?", :enter
    click_button "Save"
    assert_equal "Is it here?", result["rows"][1]["question"]
    assert_equal "12.5", cell(0, 1).text
  end

  test "a row of a URL's rows with an error is marked" do
    visit sheet_url(url: 1, rows: 3, wrong: 2)

    assert_selector ".mensa-sheet td.mensa-sheet__cell--error[data-row='1'][data-col='0']"
    assert_selector ".mensa-sheet td.mensa-sheet__cell--error", count: 1
  end

  test "a sheet whose rows didn't load says so and can't be saved" do
    visit sheet_url(url: 1, fail: 1)

    assert_selector ".mensa-sheet__loading", text: "The rows couldn't be loaded"
    assert_no_selector ".mensa-sheet td"
    click_button "Save"

    assert_match(/\AInvalid/, find("#result").text)
  end

  test "rows from a URL with a row of the wrong length don't load, the input stays empty" do
    visit sheet_url(url: 1, rows: 3, short: 2)

    assert_selector ".mensa-sheet__loading", text: "The rows couldn't be loaded"
    assert_no_selector ".mensa-sheet td"
    assert_no_selector ".mensa-sheet[aria-busy='true']"
    assert_equal "", input_value
  end

  test "an edit is quick with an error on each of 400,000 rows, and clears only its own" do
    visit sheet_url(url: 1, rows: 400_000, wrong: "all", changes: 1)
    assert_selector ".mensa-sheet td[data-row='0'][data-col='0']", wait: 30
    assert_selector ".mensa-sheet td.mensa-sheet__cell--error[data-row='0'][data-col='0']"

    times = evaluate_script(<<~JS)
      (() => {
        const element = document.querySelector("mensa-sheet")
        const sheet = window.Stimulus.getControllerForElementAndIdentifier(element, "mensa-sheet")
        return Array.from({ length: 10 }, (_, i) => {
          const start = performance.now()
          sheet.model.setCells([{ rowId: String(i + 1), key: "question", text: `Edited ${i}` }])
          return performance.now() - start
        })
      })()
    JS
    puts "\n400k rows with errors: an edit takes #{times.map { |time| time.round(1) }.join(", ")} ms"

    # The typical edit is a few ms; GC pauses add up to 50 ms to some, more on a busy machine.
    # An edit that is O(rows) takes hundreds of ms every time, so the median
    # catches it, and the ceiling catches a pause that is too long to be a GC.
    median = times.sort[times.size / 2]
    assert_operator median, :<, 40, "edits took #{times.inspect} ms"
    assert_operator times.max, :<, 150, "edits took #{times.inspect} ms"
    assert_no_selector ".mensa-sheet td.mensa-sheet__cell--error[data-row='0'][data-col='0']"
    assert_selector ".mensa-sheet td.mensa-sheet__cell--error[data-row='10'][data-col='0']"
    assert_selector ".mensa-sheet__filters-errors:not([hidden])"
  end

  test "a large sheet from a URL stays usable" do
    visit sheet_url(url: 1, rows: 400_000, changes: 1)

    assert_selector ".mensa-sheet td[data-row='0'][data-col='0']", wait: 20
    assert_no_selector ".mensa-sheet[aria-busy='true']"
    cell(0, 0).click
    type "Edited", :enter
    assert_equal "Edited", cell(0, 0).text
    click_button "Save"

    assert_equal ["1"], result["changed"].keys
  end

  test "a frozen column stays in view while the sheet scrolls sideways" do
    visit sheet_url(frozen: 1, types: 1)
    narrow_window
    assert_selector ".mensa-sheet th.mensa-sheet__frozen", count: 1

    before = header_left("Question")
    page.execute_script("document.querySelector('.mensa-sheet__scroller').scrollLeft = 400")
    assert_equal 400, page.evaluate_script("document.querySelector('.mensa-sheet__scroller').scrollLeft")

    assert_in_delta before, header_left("Question"), 1
    assert_in_delta before, cell_left(0, 0), 1
    assert_operator header_left("Price"), :<, before + 1000
  end

  test "moving to a cell scrolls it clear of the frozen column" do
    visit sheet_url(frozen: 1, types: 1)
    narrow_window

    cell(0, 1).click
    type :end
    assert_selected 0, 8
    type :home
    assert_selected 0, 0
    type :right
    assert_selected 0, 1

    frozen_right = page.evaluate_script("document.querySelector('.mensa-sheet th.mensa-sheet__frozen').getBoundingClientRect().right")
    assert_operator cell_left(0, 1), :>=, frozen_right - 1
    assert_equal 0, page.evaluate_script("document.querySelector('.mensa-sheet__scroller').scrollLeft")
  end

  test "a frozen cell shows its range, invalid and error tints" do
    visit sheet_url(frozen: 1, url: 1, rows: 3, wrong: 2)
    plain = background(0, 0)

    assert_not_equal "rgba(0, 0, 0, 0)", plain
    assert_not_equal plain, background(1, 0), "the error tint shows on the frozen cell"

    cell(0, 0).click
    cell(2, 1).click(:shift)
    assert_selector ".mensa-sheet td.mensa-sheet__cell--in-range[data-row='2'][data-col='0']"
    assert_not_equal plain, background(2, 0), "the range shows on the frozen cell"

    visit sheet_url(frozen: 2, rows: 3)
    cell(0, 1).click
    type "word", :enter
    assert_selector ".mensa-sheet td.mensa-sheet__cell--invalid[data-row='0'][data-col='1']"
    assert_not_equal background(1, 1), background(0, 1), "the invalid tint shows on the frozen cell"
  end

  test "the menu doesn't move a column into or out of the frozen ones" do
    visit sheet_url(frozen: 1, extra: 1)

    open_column_menu 0
    within(".mensa-sheet__menu") do
      assert_no_button "Move left"
      assert_no_button "Move right"
      assert_no_button "Insert column left"
      assert_button "Insert column right"
    end
    type :escape

    open_column_menu 1
    within(".mensa-sheet__menu") do
      assert_no_button "Move left"
      assert_button "Move right"
      assert_button "Insert column left"
    end
  end

  test "dragging a frozen column's edge moves the offset of the one after it" do
    visit sheet_url(frozen: 2, types: 1)
    narrow_window

    page.execute_script("document.querySelector('.mensa-sheet__scroller').scrollLeft = 300")
    width = header_width(0)
    handle = find(".mensa-sheet th[data-col='0'] .mensa-sheet__resize")
    page.driver.browser.action.move_to(handle.native).click_and_hold.move_by(60, 0).release.perform

    assert_in_delta width + 60, header_width(0), 2
    assert_in_delta header_left("Question") + header_width(0), header_left("Price"), 1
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

  test "element.flush() saves what's typed in a cell and writes the input now" do
    visit sheet_url(changes: 1)

    cell(0, 0).click
    type "Typed, not left"
    assert_selector ".mensa-sheet__editor"
    assert_equal({}, JSON.parse(input_value)["changed"])
    execute_script("document.querySelector('mensa-sheet').flush()")

    assert_no_selector ".mensa-sheet__editor"
    assert_equal "Typed, not left", JSON.parse(input_value)["changed"]["1"]["question"]
  end

  test "element.flush() before the rows load leaves the input empty" do
    visit sheet_url(url: 1, fail: 1)
    assert_selector ".mensa-sheet__loading", text: "The rows couldn't be loaded"

    execute_script("document.querySelector('mensa-sheet').flush()")
    assert_equal "", input_value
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

  test "the app's errors mark their cells and rows, and the values are as submitted" do
    visit sheet_url

    cell(0, 0).click
    type "fout", :enter
    cell(1, 1).click
    type "-5", :enter
    click_button "Save"

    assert_selector "td.mensa-sheet__cell--error[data-row='0'][data-col='0'][title='Question is wrong'][aria-invalid='true']"
    assert_equal "fout", cell(0, 0).text
    assert_equal "Is it in stock?", cell(1, 0).text
    assert_equal "-5", cell(1, 1).text
    assert_selector "th.mensa-sheet__row-number--error[data-row='1'][title='Price is negative']"
    assert_no_selector "td.mensa-sheet__cell--error[data-row='1']"
    assert_no_selector "th.mensa-sheet__row-number--error[data-row='0']"
    description = cell(0, 0)[:"aria-describedby"]
    assert_equal "Question is wrong", find("##{description}", visible: :all).text(:all)
  end

  test "a row with an error is tinted until its error clears" do
    visit sheet_url(frozen: 1, rows: 3)

    cell(0, 0).click
    type "fout", :enter
    cell(1, 1).click
    type "-5", :enter
    plain = background(2, 0)
    plain_cell = background(2, 1)
    click_button "Save"

    assert_selector "tr.mensa-sheet__row--error[data-row='0']"
    assert_selector "tr.mensa-sheet__row--error[data-row='1']"
    assert_no_selector "tr.mensa-sheet__row--error[data-row='2']"
    assert_not_equal plain_cell, background(0, 1), "the tint shows across the row"
    assert_not_equal plain, background(1, 0), "the tint shows on the frozen cell of a row with only a row error"
    assert_not_equal plain_cell, background(1, 1)

    cell(1, 1).click
    type "5", :enter
    assert_no_selector "tr.mensa-sheet__row--error[data-row='1']"
    assert_equal plain, background(1, 0)
    cell(0, 0).click
    type "Fixed", :enter
    assert_no_selector "tr.mensa-sheet__row--error"
  end

  test "an error stays until its cell is edited, and a row's until any of its cells is" do
    visit sheet_url

    cell(0, 0).click
    type "fout", :enter
    cell(1, 1).click
    type "-5", :enter
    click_button "Save"
    assert_selector "td.mensa-sheet__cell--error[data-row='0'][data-col='0']"

    cell(0, 1).click
    type "7", :enter
    assert_selector "td.mensa-sheet__cell--error[data-row='0'][data-col='0']"
    assert_selector "th.mensa-sheet__row-number--error[data-row='1']"

    cell(1, 0).click
    type "Fine", :enter
    assert_no_selector "th.mensa-sheet__row-number--error"
    assert_selector "td.mensa-sheet__cell--error[data-row='0'][data-col='0']"

    cell(0, 0).click
    type "Fixed", :enter
    assert_no_selector ".mensa-sheet__cell--error"
  end

  test "errors don't block submitting again" do
    visit sheet_url

    cell(0, 0).click
    type "fout", :enter
    click_button "Save"
    assert_selector "td.mensa-sheet__cell--error[data-row='0'][data-col='0']"

    click_button "Save"
    assert_equal "fout", result["rows"][0]["question"]
    assert_selector "td.mensa-sheet__cell--error[data-row='0'][data-col='0']"
  end

  test "filters a column by its values" do
    visit sheet_url

    open_column_menu 0
    choose_in_menu "Filter…"
    within(".mensa-sheet__filter") do
      assert_field "What does it cost?", checked: true
      assert_field "Is it in stock?", checked: true
      uncheck "Is it in stock?"
    end

    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='4']"
    assert_cell 0, 0, "What does it cost?"
    assert_cell 1, 0, "When does it ship?"
    assert_equal %w[1 3], row_labels
    assert_selector ".mensa-sheet th[data-col='0'] .mensa-sheet__filter-mark"
    assert_no_selector ".mensa-sheet th[data-col='1'] .mensa-sheet__filter-mark"

    type :escape
    assert_no_selector ".mensa-sheet__filter"
    open_column_menu 0
    choose_in_menu "Clear filters"
    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='5']"
    assert_cell 1, 0, "Is it in stock?"
    assert_no_selector ".mensa-sheet__filter-mark"
  end

  test "a column's filter searches its values, and lists the empty ones" do
    visit sheet_url

    open_column_menu 2
    choose_in_menu "Filter…"
    within(".mensa-sheet__filter") do
      assert_field "(Empty)", checked: true
      fill_in "Search values", with: "2027"
      assert_no_field "(Empty)"
      uncheck "Select all"
    end

    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='4']"
    assert_cell 0, 0, "What does it cost?"
    assert_cell 1, 0, "Is it in stock?"
  end

  test "filters rows with errors" do
    visit sheet_url

    assert_no_button "Rows with errors"
    cell(0, 0).click
    type "fout", :enter
    cell(1, 1).click
    type "-5", :enter
    click_button "Save"

    click_button "Rows with errors"
    assert_selector ".mensa-sheet button[aria-pressed='true']", text: "Rows with errors"
    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='4']"
    assert_cell 0, 0, "fout"
    assert_cell 1, 0, "Is it in stock?"

    cell(0, 0).click
    type "Fixed", :enter
    assert_no_selector ".mensa-sheet .mensa-sheet__cell--error"
    assert_cell 0, 0, "Fixed"
    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='4']"

    click_button "Clear filters"
    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='5']"
    assert_cell 2, 0, "When does it ship?"
  end

  test "filter_errors starts with the errors filter on, and the page turns it off" do
    visit sheet_url(url: 1, rows: 3, wrong: 2, filter_errors: 1)

    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='3']"
    assert_cell 0, 0, "fout"
    assert_equal %w[2], row_labels

    execute_script("document.querySelector('mensa-sheet').filterErrors(false)")
    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='5']"
    execute_script("document.querySelector('mensa-sheet').filterErrors(true)")
    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='3']"
  end

  test "pasting while filtered skips hidden rows" do
    visit sheet_url
    filter_out "Is it in stock?"

    cell(0, 0).click
    type [:shift, :down]
    paste "a\r\nb\r\n"
    assert_cell 0, 0, "a"
    assert_cell 1, 0, "b"

    click_button "Clear filters"
    assert_cell 0, 0, "a"
    assert_cell 1, 0, "Is it in stock?"
    assert_cell 2, 0, "b"
  end

  test "pasting past the last row shown adds the rows after it" do
    visit sheet_url
    filter_out "When does it ship?"

    cell(1, 0).click
    paste "a\r\nb\r\n"
    assert_cell 1, 0, "a"
    assert_cell 2, 0, "b"

    click_button "Clear filters"
    assert_cell 1, 0, "a"
    assert_cell 2, 0, "b"
    assert_cell 3, 0, "When does it ship?"
  end

  test "deleting while filtered deletes only rows shown" do
    visit sheet_url
    filter_out "Is it in stock?"

    find(".mensa-sheet th[data-row='0']").click
    find(".mensa-sheet th[data-row='1']").click(:shift)
    open_row_menu 1
    choose_in_menu "Delete rows"
    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='2']"

    click_button "Clear filters"
    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='3']"
    assert_cell 0, 0, "Is it in stock?"
  end

  test "the row menu moves a row past the rows hidden while filtered" do
    visit sheet_url
    filter_out "Is it in stock?"

    open_row_menu 1
    choose_in_menu "Move row up"
    assert_cell 0, 0, "When does it ship?"
    assert_cell 1, 0, "What does it cost?"
    assert_selector ".mensa-sheet th.mensa-sheet__row-number--active[data-row='0']"

    click_button "Clear filters"
    assert_cell 2, 0, "Is it in stock?"
  end

  test "Delete while filtered clears only rows shown" do
    visit sheet_url
    filter_out "Is it in stock?"

    cell(0, 1).click
    type [:shift, :down], :delete
    click_button "Clear filters"

    assert_cell 0, 1, ""
    assert_cell 1, 1, "3"
  end

  test "undo works across a filter" do
    visit sheet_url
    filter_out "Is it in stock?"

    cell(1, 0).click
    type "Edited", :enter
    click_button "Clear filters"
    assert_cell 2, 0, "Edited"

    cell(0, 1).click
    type [:control, "z"]
    assert_cell 2, 0, "When does it ship?"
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

  test "the row number's menu inserts rows above and below and deletes them" do
    visit sheet_url

    open_row_menu 1
    choose_in_menu "Insert row above"
    assert_no_selector ".mensa-sheet__menu"
    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='6']"
    assert_equal "", cell(1, 0).text
    assert_equal "Is it in stock?", cell(2, 0).text

    open_row_menu 2
    choose_in_menu "Insert row below"
    assert_equal "", cell(3, 0).text
    assert_equal "When does it ship?", cell(4, 0).text

    open_row_menu 1
    choose_in_menu "Delete rows"
    assert_equal "Is it in stock?", cell(1, 0).text
    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='6']"
    assert_selected 1, 0
  end

  test "the selected rows are deleted at once" do
    visit sheet_url

    find(".mensa-sheet th[data-row='0']").click
    find(".mensa-sheet th[data-row='1']").click(:shift)
    open_row_menu 1
    choose_in_menu "Delete rows"

    assert_equal "When does it ship?", cell(0, 0).text
    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='3']"
    type [:control, "z"]
    assert_equal "What does it cost?", cell(0, 0).text
  end

  test "dragging a row's handle moves it, and undo puts it back" do
    visit sheet_url

    number = find(".mensa-sheet th[data-row='0']")
    number.hover
    handle = number.find(".mensa-sheet__drag-handle")
    # From the middle of the first row to the line below the third
    page.driver.browser.action.click_and_hold(handle.native).move_by(0, 40).move_by(0, 40).release.perform

    assert_equal ["Is it in stock?", "When does it ship?", "What does it cost?"], (0..2).map { |row| cell(row, 0).text }
    assert_selected 2, 0
    type [:control, "z"]
    assert_equal ["What does it cost?", "Is it in stock?", "When does it ship?"], (0..2).map { |row| cell(row, 0).text }
  end

  test "a row dropped outside the sheet stays where it was" do
    visit sheet_url

    number = find(".mensa-sheet th[data-row='0']")
    number.hover
    handle = number.find(".mensa-sheet__drag-handle")
    page.driver.browser.action.click_and_hold(handle.native).move_by(0, 40)
      .move_to(find_button("Save").native).release.perform

    assert_no_selector ".mensa-sheet__drop-line"
    assert_equal ["What does it cost?", "Is it in stock?", "When does it ship?"], (0..2).map { |row| cell(row, 0).text }
  end

  test "Escape cancels dragging a row" do
    visit sheet_url

    number = find(".mensa-sheet th[data-row='0']")
    number.hover
    handle = number.find(".mensa-sheet__drag-handle")
    page.driver.browser.action.click_and_hold(handle.native).move_by(0, 40).move_by(0, 40)
      .send_keys(:escape).release.perform

    assert_no_selector ".mensa-sheet__drop-line"
    assert_equal ["What does it cost?", "Is it in stock?", "When does it ship?"], (0..2).map { |row| cell(row, 0).text }
  end

  test "the row menu moves the selected row up and down" do
    visit sheet_url

    open_row_menu 0
    choose_in_menu "Move row down"
    assert_equal "What does it cost?", cell(1, 0).text
    open_row_menu 1
    choose_in_menu "Move row up"
    assert_equal "What does it cost?", cell(0, 0).text
  end

  test "without sortable rows have no handle and columns no sorting" do
    visit sheet_url(sortable: 0)

    find(".mensa-sheet th[data-row='0']").hover
    assert_no_selector ".mensa-sheet__drag-handle", visible: :all
    open_row_menu 0
    within(".mensa-sheet__menu") { assert_no_button "Move row up" }
    type :escape
    open_column_menu 0
    within(".mensa-sheet__menu") { assert_no_button "Sort ascending" }
  end

  test "the column menu sorts the rows, and undo restores their order" do
    visit sheet_url

    open_column_menu 0
    choose_in_menu "Sort ascending"
    assert_equal ["Is it in stock?", "What does it cost?", "When does it ship?"], (0..2).map { |row| cell(row, 0).text }

    type [:control, "z"]
    assert_equal ["What does it cost?", "Is it in stock?", "When does it ship?"], (0..2).map { |row| cell(row, 0).text }

    open_column_menu 0
    choose_in_menu "Sort descending"
    assert_equal ["When does it ship?", "What does it cost?", "Is it in stock?"], (0..2).map { |row| cell(row, 0).text }
  end

  test "a known column's menu has no Rename, Type or Delete; it moves" do
    visit sheet_url(extra: 1)

    open_column_menu 0
    within(".mensa-sheet__menu") do
      assert_button "Insert column right"
      assert_no_button "Rename column"
      assert_no_selector "[role='menuitemradio']"
      assert_no_button "Delete column"
      assert_no_button "Move left"
    end
    choose_in_menu "Move right"

    assert_equal %w[Price Question Due], column_labels
    assert_selected 0, 1
    click_button "Save"
    assert_equal %w[price question due], result["columns"].map { |column| column["key"] }
  end

  test "an extra column is added as Kolom 4, renamed, retyped and submitted as extra" do
    visit sheet_url(extra: 1, locale: "nl")

    open_column_menu 2
    choose_in_menu "Kolom rechts invoegen"
    assert_selector ".mensa-sheet th[data-col='3']", text: "Kolom 4"

    find(".mensa-sheet th[data-col='3']").double_click
    field = find(".mensa-sheet th[data-col='3'] input")
    assert_equal "Kolom 4", field.value
    field.fill_in with: "Notes"
    field.send_keys :enter
    assert_selector ".mensa-sheet th[data-col='3']", text: "Notes"
    assert_no_selector ".mensa-sheet th input"

    open_column_menu 3
    within(".mensa-sheet__menu") do
      assert_equal %w[Tekst Getal Datum], all("[role='menuitemradio']").map(&:text)
      assert_selector "[role='menuitemradio'][aria-checked='true']", text: "Tekst"
    end
    choose_in_menu "Getal"
    cell(0, 3).click
    type "12", :enter
    assert_selector ".mensa-sheet td.mensa-sheet__cell--number[data-row='0'][data-col='3']", text: "12"

    click_button "Save"
    column = result["columns"].last
    assert_equal({"key" => "kolom_4", "label" => "Notes", "type" => "number", "extra" => true}, column)
    assert_equal 12, result["rows"][0]["kolom_4"]
  end

  test "an extra column and its values are still there after saving twice" do
    visit sheet_url(extra: 1)

    open_column_menu 2
    choose_in_menu "Insert column right"
    cell(0, 3).click
    type "Boxed", :enter
    click_button "Save"

    assert_selector ".mensa-sheet th[data-col='3']", text: "Column 4"
    assert_cell 0, 3, "Boxed"
    click_button "Save"

    assert_selector ".mensa-sheet th[data-col='3']", text: "Column 4"
    assert_cell 0, 3, "Boxed"
    assert_equal({"key" => "column_4", "label" => "Column 4", "type" => "text", "extra" => true}, result["columns"].last)
    assert_equal "Boxed", result["rows"][0]["column_4"]
  end

  test "Escape in the rename field keeps the label" do
    visit sheet_url(extra: 1)

    open_column_menu 2
    choose_in_menu "Insert column left"
    assert_equal %w[Question Price Column\ 4 Due], column_labels
    find(".mensa-sheet th[data-col='2']").double_click
    find(".mensa-sheet th[data-col='2'] input").send_keys "Other", :escape

    assert_no_selector ".mensa-sheet th input"
    assert_equal %w[Question Price Column\ 4 Due], column_labels
  end

  test "deleting an extra column with data asks first" do
    visit sheet_url(extra: 1)

    open_column_menu 2
    choose_in_menu "Insert column right"
    cell(0, 3).click
    type "kept", :enter

    open_column_menu 3
    dismiss_confirm "This column has data. Delete it anyway?" do
      choose_in_menu "Delete column"
    end
    assert_selector ".mensa-sheet th[data-col='3']", text: "Column 4"

    open_column_menu 3
    accept_confirm "This column has data. Delete it anyway?" do
      choose_in_menu "Delete column"
    end
    assert_no_selector ".mensa-sheet th[data-col='3']"
    assert_selected 0, 2
  end

  test "an empty extra column is deleted without asking" do
    visit sheet_url(extra: 1)

    open_column_menu 2
    choose_in_menu "Insert column right"
    open_column_menu 3
    choose_in_menu "Delete column"

    assert_no_selector ".mensa-sheet th[data-col='3']"
  end

  test "the Free sheet sample has only the user's columns" do
    visit sheet_url
    click_link "Free sheet"

    assert_equal ["Column 1"], column_labels
  end

  test "a sheet of only the user's columns starts with one, renamed, added to and submitted" do
    visit sheet_url(extra: 1, no_columns: 1, locale: "nl")
    assert_equal %w[Kolom\ 1], column_labels

    open_column_menu 0
    within(".mensa-sheet__menu") { assert_no_text "Kolom verwijderen" }
    type :escape
    find(".mensa-sheet th[data-col='0']").double_click
    find(".mensa-sheet th[data-col='0'] input").fill_in with: "Vraag"
    find(".mensa-sheet th[data-col='0'] input").send_keys :enter
    open_column_menu 0
    choose_in_menu "Kolom rechts invoegen"
    assert_equal %w[Vraag Kolom\ 2], column_labels

    cell(0, 0).click
    type "Wat kost het?", :enter
    click_button "Save"

    assert_equal [{"key" => "kolom_1", "label" => "Vraag", "type" => "text", "extra" => true},
      {"key" => "kolom_2", "label" => "Kolom 2", "type" => "text", "extra" => true}], result["columns"]
    assert_equal "Wat kost het?", result["rows"][0]["kolom_1"]
    assert_equal %w[Vraag Kolom\ 2], column_labels
  end

  test "Shift+F10 opens the selected cell's column menu, a whole row's the row menu" do
    visit sheet_url

    cell(0, 0).click
    type [:shift, :f10]
    assert_selector ".mensa-sheet__menu[role='menu']"
    assert_equal "Sort ascending", evaluate_script("document.activeElement.textContent")
    type :down
    assert_equal "Sort descending", evaluate_script("document.activeElement.textContent")
    type :escape
    assert_no_selector ".mensa-sheet__menu"
    assert_equal "mensa-sheet__table", evaluate_script("document.activeElement.className")

    find(".mensa-sheet th[data-row='1']").click
    type [:shift, :f10]
    assert_equal "Insert row above", evaluate_script("document.activeElement.textContent")
    type :enter
    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='6']"
    assert_equal "", cell(1, 0).text
    assert_equal "mensa-sheet__table", evaluate_script("document.activeElement.className")
  end

  test "in a sheet of one column Shift+F10 opens the column menu, on a selected row the row menu" do
    visit sheet_url(one_column: 1)

    cell(0, 0).click
    type [:shift, :f10]
    assert_equal "Sort ascending", evaluate_script("document.activeElement.textContent")
    type :escape

    find(".mensa-sheet th[data-row='1']").click
    type [:shift, :f10]
    assert_equal "Insert row above", evaluate_script("document.activeElement.textContent")
  end

  test "a dragged column width is still there after reloading" do
    visit sheet_url

    width = header_width(0)
    handle = find(".mensa-sheet th[data-col='0'] .mensa-sheet__resize")
    page.driver.browser.action.click_and_hold(handle.native).move_by(50, 0).move_by(50, 0).release.perform
    assert_in_delta width + 100, header_width(0), 2
    widened = header_width(0)

    visit sheet_url
    assert_selector ".mensa-sheet th[data-col='0']"
    assert_in_delta widened, header_width(0), 1
  end

  test "a column is no narrower than 3rem" do
    visit sheet_url

    handle = find(".mensa-sheet th[data-col='1'] .mensa-sheet__resize")
    page.driver.browser.action.click_and_hold(handle.native).move_by(-400, 0).release.perform
    assert_in_delta 48, header_width(1), 1
  end

  test "Shift+F10 on many selected rows opens the row menu under the row in view" do
    visit sheet_url(rows: 100)

    find(".mensa-sheet th[data-row='0']").click
    type [:shift, *Array.new(40, :down)]
    assert_selected 40, 0
    # Sent to the focused grid as keys only: WebDriver's send_keys scrolls its element into view first
    page.driver.browser.action.key_down(:shift).send_keys(:f10).key_up(:shift).perform

    assert_selector ".mensa-sheet__menu[role='menu']"
    assert_equal "Insert row above", evaluate_script("document.activeElement.textContent")
    choose_in_menu "Delete rows"
    assert_equal "Question 42", cell(0, 0).text
  end

  test "clicking elsewhere saves the typed column name" do
    visit sheet_url(extra: 1)

    open_column_menu 2
    choose_in_menu "Insert column right"
    find(".mensa-sheet th[data-col='3']").double_click
    find(".mensa-sheet th[data-col='3'] input").fill_in with: "Notes"
    cell(1, 0).click

    assert_no_selector ".mensa-sheet th input"
    assert_selector ".mensa-sheet th[data-col='3']", text: "Notes"
    assert_selected 1, 0
  end

  test "Ctrl+Space selects the column and F2 renames it in its header, Tab saving" do
    visit sheet_url(extra: 1)

    open_column_menu 2
    choose_in_menu "Insert column right"
    cell(1, 3).click
    type [:control, :space]
    type :f2
    field = find(".mensa-sheet th[data-col='3'] input")
    assert_equal "Column 4", field.value
    field.send_keys "Notes", :tab

    assert_selector ".mensa-sheet th[data-col='3']", text: "Notes"
    assert evaluate_script("document.activeElement === document.querySelector('.mensa-sheet table')")
  end

  test "a known column's header doesn't rename, nor F2 on it" do
    visit sheet_url(extra: 1)

    find(".mensa-sheet th[data-col='0']").double_click
    assert_no_selector ".mensa-sheet th input"
    type :f2
    assert_no_selector ".mensa-sheet th input"
  end

  test "a deleted column's width is no longer kept" do
    visit sheet_url(extra: 1)

    open_column_menu 2
    choose_in_menu "Insert column right"
    handle = find(".mensa-sheet th[data-col='3'] .mensa-sheet__resize")
    page.driver.browser.action.click_and_hold(handle.native).move_by(50, 0).release.perform
    assert_equal ["column_4"], stored_widths.keys

    open_column_menu 3
    choose_in_menu "Delete column"
    assert_no_selector ".mensa-sheet th[data-col='3']"
    assert_equal({}, stored_widths)
  end

  test "the menu buttons are hidden from the cells' names" do
    visit sheet_url

    assert_equal "true", find(".mensa-sheet th[data-col='0'] .mensa-sheet__menu-button", visible: :all)["aria-hidden"]
    assert_equal "true", find(".mensa-sheet th[data-row='0'] .mensa-sheet__menu-button", visible: :all)["aria-hidden"]
  end

  test "selecting a column keeps the view where it is" do
    visit sheet_url(rows: 100)

    assert_selector ".mensa-sheet td[data-row='0'][data-col='0']"
    execute_script("document.querySelector('.mensa-sheet__scroller').scrollTop = 30 * document.querySelector('.mensa-sheet__row').offsetHeight")
    assert_selector ".mensa-sheet td", text: "Question 31"
    scroll_top = evaluate_script("document.querySelector('.mensa-sheet__scroller').scrollTop")

    find(".mensa-sheet th[data-col='1']").click
    assert_selected 30, 1
    assert_equal scroll_top, evaluate_script("document.querySelector('.mensa-sheet__scroller').scrollTop")

    # The whole column is selected: Delete clears its first row too
    type :delete
    execute_script("document.querySelector('.mensa-sheet__scroller').scrollTop = 0")
    assert_equal "", cell(0, 1).text
    assert_equal "Question 1", cell(0, 0).text
  end

  test "a long text cell shows its first line and edits in a larger field over the cell" do
    visit sheet_url(types: 1)

    assert_cell 0, 3, "Comes in a box"
    cell(0, 3).double_click
    editor = find("textarea.mensa-sheet__editor")
    assert_equal "Comes in a box\nWith a manual", editor.value
    assert_operator editor.rect.height, :>, cell(0, 3).rect.height
    assert_operator editor.rect.width, :>=, cell(0, 3).rect.width

    type :enter, "And a cable"
    assert_selector "textarea.mensa-sheet__editor"
    type [:control, :enter]
    assert_no_selector ".mensa-sheet__editor"
    assert_cell 0, 3, "Comes in a box"

    cell(1, 3).click
    type "Fragile", :escape
    assert_no_selector ".mensa-sheet__editor"
    assert_cell 1, 3, ""

    click_button "Save"
    assert_equal "Comes in a box\nWith a manual\nAnd a cable", result["rows"][0]["notes"]
  end

  test "a choice cell edits with a select of its options' labels and submits the value" do
    visit sheet_url(types: 1)

    assert_cell 0, 4, "Medium"
    cell(0, 4).click
    type :enter
    select = find("select.mensa-sheet__editor")
    assert_equal ["", "Small", "Medium", "Large"], select.all("option", visible: :all).map { |option| option.text(:all) }
    assert_equal "m", select.value
    select.find("option", text: "Large").select_option

    assert_no_selector ".mensa-sheet__editor"
    assert_cell 0, 4, "Large"
    click_button "Save"
    assert_equal "l", result["rows"][0]["size"]
  end

  test "Space toggles a yes/no cell, in one step that undoes" do
    visit sheet_url(types: 1)

    assert_cell 0, 5, "✓"
    assert_equal "yes", cell(0, 5)["aria-label"]
    assert_cell 1, 5, ""
    assert_equal "no", cell(1, 5)["aria-label"]

    cell(0, 5).click
    type :space
    assert_cell 0, 5, ""
    assert_no_selector ".mensa-sheet__editor"
    type :enter
    assert_cell 0, 5, "✓"
    type [:control, "z"]
    assert_cell 0, 5, ""

    click_button "Save"
    assert_equal false, result["rows"][0]["in_stock"]
  end

  test "a date cell shows the date as Dutch writes it and submits it as ISO" do
    visit sheet_url(locale: "nl")

    assert_cell 0, 2, "31-12-2026"
    cell(1, 2).click
    type "15-1-2027", :enter
    assert_cell 1, 2, "15-01-2027"

    click_button "Save"
    assert_equal ["2026-12-31", "2027-01-15"], result["rows"].first(2).map { |row| row["due"] }
  end

  test "an editor the app registers draws its cells, edits them and reads what's pasted" do
    visit sheet_url(types: 1)

    assert_cell 0, 6, "★★★★"
    cell(1, 6).click
    type :enter
    assert_cell 1, 6, "★★★"
    assert_no_selector ".mensa-sheet__editor"

    paste "2"
    assert_cell 1, 6, "★★"
    paste "lots"
    assert_cell 1, 6, "★★"
    assert_selector ".mensa-sheet__status", text: "1 cell didn't fit"

    click_button "Save"
    assert_equal [4, 2], result["rows"].first(2).map { |row| row["rating"] }
  end

  test "a column of an editor the app hasn't registered shows its value as text and doesn't edit" do
    visit sheet_url(types: 1)

    assert_cell 0, 7, "box.png"
    cell(0, 7).double_click
    assert_no_selector ".mensa-sheet__editor"
    type :enter
    type "x"
    assert_no_selector ".mensa-sheet__editor"

    paste "crate.png"
    assert_selector ".mensa-sheet__status", text: "1 cell didn't fit"
    assert_cell 0, 7, "box.png"

    # Delete and cut don't clear it either
    type :delete
    assert_cell 0, 7, "box.png"
    assert_equal "box.png", clipboard_event("cut")["text"]
    assert_cell 0, 7, "box.png"
  end

  test "an editor registered after the sheet is shown draws its cells" do
    visit sheet_url(types: 1)
    assert_cell 0, 7, "box.png"

    # A module script of the page's, as WebDriver's scripts don't use its import map
    execute_script(<<~JS)
      const script = document.createElement("script")
      script.type = "module"
      script.textContent = `
        import { registerSheetEditor } from "mensa/sheet"
        registerSheetEditor("image", {render: (value) => "[" + value + "]", text: (value) => "image " + value})
      `
      document.head.appendChild(script)
    JS
    assert_cell 0, 7, "[box.png]"

    # Copied by its text
    cell(0, 7).click
    assert_equal "image box.png", clipboard_event("copy")["text"]
  end

  test "edits of an app's editor are waited for together, each cell marked and left alone until done" do
    visit sheet_url(types: 1)

    cell(0, 8).click
    type :enter
    assert_selector ".mensa-sheet td.mensa-sheet__cell--pending[data-row='0'][data-col='8'][aria-busy='true']"

    # Its cell takes no paste, keys or another edit meanwhile
    paste "9"
    assert_selector ".mensa-sheet__status", text: "1 cell didn't fit"
    type :enter
    type :delete

    cell(1, 8).click
    type :enter
    assert_selector ".mensa-sheet td.mensa-sheet__cell--pending", count: 2

    execute_script("window.resolveSlow(5)")
    assert_cell 0, 8, "#5"
    execute_script("window.resolveSlow(7)")
    assert_cell 1, 8, "#7"
    assert_no_selector ".mensa-sheet td.mensa-sheet__cell--pending"
    assert_raises(Selenium::WebDriver::Error::JavascriptError) { execute_script("window.resolveSlow(1)") }

    click_button "Save"
    assert_equal [5, 7], result["rows"].first(2).map { |row| row["count"] }
  end

  test "a column's hint is its header's title" do
    visit sheet_url(hint: 1)

    assert_equal "Asked first", find(".mensa-sheet th[data-col='0']")[:title]
    assert_equal "", find(".mensa-sheet th[data-col='1']")[:title].to_s
  end

  test "the page sets a column's class, on its header and cells, as its label changes, undone too" do
    visit sheet_url(extra: 1)

    open_column_menu 2
    choose_in_menu "Insert column right"
    cell(0, 3).click
    type "x", :enter
    assert_no_selector ".mensa-sheet .shouty"

    rename_column 3, "NOTE"
    assert_selector ".mensa-sheet th[data-col='3'].shouty"
    assert_selector ".mensa-sheet td.shouty[data-col='3']", count: 4
    assert_selector ".mensa-sheet .shouty", count: 5

    rename_column 3, "Note"
    assert_no_selector ".mensa-sheet .shouty"

    cell(0, 3).click
    type [:control, "z"]
    assert_selector ".mensa-sheet th[data-col='3'].shouty"
    assert_selector ".mensa-sheet td.shouty[data-col='3']", count: 4

    click_button "Save"
    assert_equal({"key" => "column_4", "label" => "NOTE", "type" => "text", "extra" => true}, result["columns"].last)
  end

  test "the sheet tells the page its columns once drawn, and when they change" do
    visit sheet_url(extra: 1)
    assert_equal [["Question", "Price", "Due"]], sheet_column_events

    open_column_menu 2
    choose_in_menu "Insert column right"
    rename_column 3, "Note"
    open_column_menu 3
    choose_in_menu "Number"
    open_column_menu 3
    choose_in_menu "Move left"
    expected = [
      ["Question", "Price", "Due"],
      ["Question", "Price", "Due", "Column 4"],
      ["Question", "Price", "Due", "Note"],
      ["Question", "Price", "Due", "Note"],
      ["Question", "Price", "Note", "Due"]
    ]
    assert_equal expected, sheet_column_events

    open_column_menu 2
    choose_in_menu "Delete column"
    assert_equal expected + [["Question", "Price", "Due"]], sheet_column_events
    type [:control, "z"]
    assert_equal expected + [["Question", "Price", "Due"], ["Question", "Price", "Note", "Due"]], sheet_column_events
    type [:control, :shift, "z"]
    assert_equal 8, sheet_column_events.size

    # Editing a cell isn't a change of columns
    cell(0, 0).click
    type "Edited", :enter
    assert_equal 8, sheet_column_events.size
  end

  test "the page can read the columns with element.columns(), after the rows load and after a rename" do
    visit sheet_url(extra: 1, url: 1, rows: 3)
    expected = [{"key" => "question", "label" => "Question", "type" => "text"}, {"key" => "price", "label" => "Price", "type" => "number"},
      {"key" => "due", "label" => "Due", "type" => "date"}]
    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='5']"
    assert_equal expected, evaluate_script("document.querySelector('mensa-sheet').columns()")

    open_column_menu 2
    choose_in_menu "Insert column right"
    rename_column 3, "Note"
    assert_equal expected + [{"key" => "column_4", "label" => "Note", "type" => "text", "extra" => true}],
      evaluate_script("document.querySelector('mensa-sheet').columns()")
  end

  test "the sheet tells the page its columns after loading its rows, with their types" do
    visit sheet_url(url: 1, rows: 3)

    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='5']"
    assert_equal [["Question", "Price", "Due"]], sheet_column_events
    assert_equal [{"key" => "question", "label" => "Question", "type" => "text"}, {"key" => "price", "label" => "Price", "type" => "number"},
      {"key" => "due", "label" => "Due", "type" => "date"}], evaluate_script("window.lastSheetColumns")
  end

  test "a filter changed from the page while a field is open commits the field into its own row first" do
    visit sheet_url(url: 1, rows: 3, wrong: 2)

    cell(1, 0).click
    type :f2
    assert_selector ".mensa-sheet__editor"
    find(".mensa-sheet__editor").send_keys "Typed"
    execute_script("document.querySelector('mensa-sheet').filterErrors(true)")

    assert_no_selector ".mensa-sheet__editor"
    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='3']"
    execute_script("document.querySelector('mensa-sheet').filterErrors(false)")
    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='5']"
    assert_cell 0, 0, "Question 1"
    assert_cell 1, 0, "foutTyped"
    assert_cell 2, 0, "Question 3"
  end

  test "deleting a column drops its filter, so no rows stay hidden" do
    visit sheet_url(extra: 1)

    open_column_menu 2
    choose_in_menu "Insert column right"
    cell(0, 3).click
    type "kept", :enter
    open_column_menu 3
    choose_in_menu "Filter…"
    within(".mensa-sheet__filter") { uncheck "kept" }
    type :escape
    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='4']"

    open_column_menu 3
    accept_confirm("This column has data. Delete it anyway?") { choose_in_menu "Delete column" }
    assert_no_selector ".mensa-sheet th[data-col='3']"
    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='5']"
    assert_no_selector ".mensa-sheet__filters-clear", visible: true
    assert_no_selector ".mensa-sheet__filter-mark"

    type [:control, "z"]
    assert_selector ".mensa-sheet th[data-col='3']"
    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='5']"
    assert_no_selector ".mensa-sheet__filter-mark"
  end

  test "a column's menu never ends with a separator nor has two in a row" do
    [{one_column: 1}, {one_column: 1, sortable: 0}, {one_column: 1, extra: 1}, {frozen: 2}, {frozen: 2, one_column: 1, extra: 1}].each do |options|
      visit sheet_url(options)
      last = column_labels.size - 1
      (0..last).each do |col|
        open_column_menu col
        roles = menu_roles
        assert_not_equal "separator", roles.first, "#{options}, column #{col}: #{roles}"
        assert_not_equal "separator", roles.last, "#{options}, column #{col}: #{roles}"
        assert_no_match(/separator,separator/, roles.join(","), "#{options}, column #{col}: #{roles}")
        type :escape
        assert_no_selector ".mensa-sheet__menu"
      end
    end
  end

  test "shows the first rows before the rest have loaded" do
    visit sheet_url(url: 1, lines: 1, rows: 5000, slow: 1)

    assert_cell 0, 0, "Question 1"
    assert_match(/\ALoading rows… \d{1,3}(,\d{3})? of 5,000\z/, find(".mensa-sheet__progress").text)
    assert_equal true, evaluate_script("document.querySelector('mensa-sheet').loading")
    assert_no_selector ".mensa-sheet[aria-busy='true']"

    assert_no_selector ".mensa-sheet__progress", wait: 30
    assert_equal false, evaluate_script("document.querySelector('mensa-sheet').loading")
    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='5002']"
    execute_script("const s = document.querySelector('.mensa-sheet__scroller'); s.scrollTop = s.scrollHeight")
    assert_cell 4999, 0, "Question 5000"
  end

  test "tells the page how many rows have loaded, and when the last has" do
    visit sheet_url(url: 1, lines: 1, rows: 250, slow: 1)

    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='252']"
    assert_no_selector ".mensa-sheet__progress"
    assert_equal [[100, 250], [200, 250], [250, 250]], evaluate_script("window.sheetRowEvents")
    assert_equal 3, evaluate_script("window.sheetLoadedAfter")
  end

  test "edits made while loading are saved as changes" do
    visit sheet_url(url: 1, lines: 1, rows: 5000, slow: 1, changes: 1)

    assert_cell 0, 0, "Question 1"
    assert_selector ".mensa-sheet__progress"
    cell(0, 0).click
    type "Edited", :enter
    assert_cell 0, 0, "Edited"
    assert_selector ".mensa-sheet__progress"

    assert_no_selector ".mensa-sheet__progress", wait: 30
    click_button "Save"
    assert_equal ["1"], result["changed"].keys
    assert_equal "Edited", result["changed"]["1"]["question"]
    assert_equal [], result["added"]
    assert_equal [], result["removed"]
    assert_nil result["order"]
  end

  test "filters wait for the last row" do
    visit sheet_url(url: 1, lines: 1, rows: 5000, slow: 1)

    assert_cell 0, 0, "Question 1"
    open_column_menu 0
    assert_selector ".mensa-sheet__menu button[aria-disabled='true']", text: "Filter…"
    assert_selector ".mensa-sheet__menu button[aria-disabled='true']", text: "Sort ascending"
    choose_in_menu "Filter…"
    assert_no_selector ".mensa-sheet__filter"
    type :escape

    assert_no_selector ".mensa-sheet__progress", wait: 30
    open_column_menu 0
    assert_no_selector ".mensa-sheet__menu button[aria-disabled]"
    choose_in_menu "Filter…"
    assert_selector ".mensa-sheet__filter"
  end

  test "a whole-sheet save while loading saves nothing" do
    visit sheet_url(url: 1, lines: 1, rows: 5000, slow: 1)

    assert_cell 0, 0, "Question 1"
    cell(0, 0).click
    type "Edited", :enter
    assert_selector ".mensa-sheet__progress"
    assert_equal "", input_value
    click_button "Save"

    assert_match(/\AInvalid/, find("#result").text)
  end

  test "a load failing partway keeps the loaded rows" do
    visit sheet_url(url: 1, lines: 1, rows: 3000, fail_after: 2)

    assert_selector ".mensa-sheet [role='alert']", text: "The rows couldn't be loaded"
    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='201']"
    assert_no_selector ".mensa-sheet__progress", text: "Loading rows"
    assert_equal false, evaluate_script("document.querySelector('mensa-sheet').loading")
    assert_cell 0, 0, "Question 1"
    assert_equal "", input_value
  end

  test "a load ending before the rows announced counts as broken off" do
    visit sheet_url(url: 1, lines: 1, rows: 1, total: 2)

    assert_selector ".mensa-sheet [role='alert']", text: "The rows couldn't be loaded"
    assert_cell 0, 0, "Question 1"
    assert_equal false, evaluate_script("document.querySelector('mensa-sheet').loading")
    assert_equal "", input_value
  end

  test "a load with more rows than announced finishes" do
    visit sheet_url(url: 1, lines: 1, rows: 2, total: 1)

    assert_no_selector ".mensa-sheet [role='alert']"
    assert_no_selector ".mensa-sheet__progress"
    assert_cell 1, 0, "Question 2"
    assert_not_equal "", input_value
  end

  test "a load failing partway with changes keeps the loaded rows editable and saved" do
    visit sheet_url(url: 1, lines: 1, rows: 3000, fail_after: 2, changes: 1)

    assert_selector ".mensa-sheet [role='alert']", text: "The rows couldn't be loaded"
    cell(0, 0).click
    type "Edited", :enter
    assert_cell 0, 0, "Edited"
    click_button "Save"

    assert_equal ["1"], result["changed"].keys
  end

  test "the empty row below the last waits for the last row" do
    visit sheet_url(url: 1, lines: 1, rows: 20, line: 2, slow: 1)

    assert_cell 0, 0, "Question 1"
    loading, new_rows = evaluate_script(<<~JS)
      [document.querySelector('mensa-sheet').loading, document.querySelectorAll('.mensa-sheet__row--new').length]
    JS
    assert_equal [true, 0], [loading, new_rows]

    assert_no_selector ".mensa-sheet__progress", wait: 10
    assert_selector ".mensa-sheet__row--new", count: 1
    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='22']"
  end

  test "a paste past the rows loaded so far is cut off and said" do
    visit sheet_url(url: 1, lines: 1, rows: 20, line: 2, slow: 1)

    assert_cell 0, 0, "Question 1"
    pasted = evaluate_script(<<~'JS')
      (() => {
        const element = document.querySelector("mensa-sheet")
        const sheet = window.Stimulus.getControllerForElementAndIdentifier(element, "mensa-sheet")
        const loaded = sheet.model.rows.length
        sheet.selectRange({ row: loaded - 1, col: 0 }, { row: loaded - 1, col: 0 })
        sheet.focusGrid()
        const data = new DataTransfer()
        data.setData("text/plain", "a\nb\nc")
        const event = new ClipboardEvent("paste", { bubbles: true, cancelable: true })
        Object.defineProperty(event, "clipboardData", { value: data })
        sheet.grid.dispatchEvent(event)
        return [loaded, sheet.model.rows.length, sheet.model.rows[loaded - 1].question]
      })()
    JS
    loaded, after, value = pasted
    assert_equal [loaded, "a"], [after, value]
    assert_selector ".mensa-sheet__status", text: "2 cells didn't fit"
  end

  test "a paste cut off at the rows loaded so far, its cut rows blank, isn't a fill of the selection" do
    visit sheet_url(url: 1, lines: 1, rows: 20, line: 2, slow: 1)

    assert_cell 0, 0, "Question 1"
    pasted = evaluate_script(<<~'JS')
      (() => {
        const element = document.querySelector("mensa-sheet")
        const sheet = window.Stimulus.getControllerForElementAndIdentifier(element, "mensa-sheet")
        const loaded = sheet.model.rows.length
        sheet.selectRange({ row: loaded - 1, col: 1 }, { row: loaded - 1, col: 0 })
        sheet.focusGrid()
        const data = new DataTransfer()
        data.setData("text/plain", "a\n\t")
        const event = new ClipboardEvent("paste", { bubbles: true, cancelable: true })
        Object.defineProperty(event, "clipboardData", { value: data })
        sheet.grid.dispatchEvent(event)
        const row = sheet.model.rows[loaded - 1]
        return [loaded, row.question, row.price]
      })()
    JS
    loaded, question, price = pasted
    assert_equal ["a", loaded], [question, price]
  end

  test "an extra column's type can't be changed while rows load" do
    visit sheet_url(url: 1, lines: 1, rows: 20, line: 2, slow: 1, extra: 1)

    assert_cell 0, 0, "Question 1"
    open_column_menu 0
    choose_in_menu "Insert column right"
    open_column_menu 1
    assert_selector ".mensa-sheet__menu [role='group'] button[aria-disabled='true']", text: "Number"
    type :escape

    assert_no_selector ".mensa-sheet__progress", wait: 10
    open_column_menu 1
    assert_no_selector ".mensa-sheet__menu [role='group'] button[aria-disabled]"
    choose_in_menu "Number"
    assert_equal "number", evaluate_script("document.querySelector('mensa-sheet').columns()[1].type")
  end

  test "the errors filter waits for a cell being typed in when the last row comes" do
    visit sheet_url(url: 1, lines: 1, rows: 20, line: 2, slow: 1, wrong: 3, filter_errors: 1)

    assert_cell 0, 0, "Question 1"
    cell(0, 0).click
    type "x"
    assert_selector ".mensa-sheet__editor"
    typed = "x"
    "abcdefghijklmn".each_char do |char|
      sleep 0.2
      type char
      typed += char
    end
    assert_no_selector ".mensa-sheet__progress", wait: 10
    assert_equal typed, find(".mensa-sheet__editor").value
    assert_selected 0, 0

    type :enter
    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='3']"
    assert_cell 0, 0, "fout"
    execute_script("document.querySelector('mensa-sheet').filterErrors(false)")
    assert_cell 0, 0, typed
  end

  test "after a load fails partway, filters and sorting stay off" do
    visit sheet_url(url: 1, lines: 1, rows: 3000, fail_after: 2, wrong: 3, filter_errors: 1)

    assert_selector ".mensa-sheet [role='alert']", text: "The rows couldn't be loaded"
    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='201']"
    assert_no_selector ".mensa-sheet__filters-errors", visible: true
    execute_script("document.querySelector('mensa-sheet').filterErrors(true)")
    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='201']"
    open_column_menu 0
    assert_selector ".mensa-sheet__menu button[aria-disabled='true']", text: "Filter…"
    assert_selector ".mensa-sheet__menu button[aria-disabled='true']", text: "Sort ascending"
  end

  test "lines with neither rows nor a total are skipped" do
    visit sheet_url(url: 1, lines: 1, rows: 250, odd: 1)

    assert_no_selector ".mensa-sheet__progress", wait: 10
    assert_selector ".mensa-sheet [role='grid'][aria-rowcount='252']"
    assert_equal [250, 250], evaluate_script("window.sheetRowEvents").last
  end

  test "counts the rows received, also when rows are deleted while loading" do
    visit sheet_url(url: 1, lines: 1, rows: 20, line: 2, slow: 1)

    assert_cell 0, 0, "Question 1"
    execute_script(<<~JS)
      (() => {
        const element = document.querySelector("mensa-sheet")
        const sheet = window.Stimulus.getControllerForElementAndIdentifier(element, "mensa-sheet")
        sheet.model.deleteRows(["1"])
      })()
    JS
    assert_no_selector ".mensa-sheet__progress", wait: 10
    events = evaluate_script("window.sheetRowEvents")
    assert_equal [20, 20], events.last
    assert_equal (1..10).map { |n| [n * 2, 20] }, events
  end

  private

  def sheet_column_events
    evaluate_script("window.sheetColumnEvents")
  end

  def rename_column(col, label)
    find(".mensa-sheet th[data-col='#{col}']").double_click
    field = find(".mensa-sheet th[data-col='#{col}'] input")
    field.fill_in with: label
    field.send_keys :enter
    assert_no_selector ".mensa-sheet th input"
  end

  def menu_roles
    evaluate_script("Array.from(document.querySelector('.mensa-sheet__menu').children).map((e) => e.getAttribute('role') || e.tagName)")
  end

  def stored_widths
    evaluate_script("JSON.parse(localStorage.getItem('mensa:sheet:list[sheet]') || '{}').widths || {}")
  end

  def open_column_menu(col)
    header = find(".mensa-sheet th[data-col='#{col}']")
    header.hover
    header.find(".mensa-sheet__menu-button").click
    assert_selector ".mensa-sheet__menu[role='menu']"
  end

  def open_row_menu(row)
    number = find(".mensa-sheet th[data-row='#{row}']")
    number.hover
    number.find(".mensa-sheet__menu-button").click
    assert_selector ".mensa-sheet__menu[role='menu']"
  end

  def choose_in_menu(label)
    within(".mensa-sheet__menu") { click_button label }
  end

  # Hides the rows of a question through the question column's filter, and closes it.
  def filter_out(question)
    open_column_menu 0
    choose_in_menu "Filter…"
    within(".mensa-sheet__filter") { uncheck question }
    type :escape
    assert_no_selector ".mensa-sheet__filter"
    assert_selector ".mensa-sheet__filter-mark"
  end

  def row_labels
    all(".mensa-sheet .mensa-sheet__row-label").map(&:text)
  end

  def column_labels
    all(".mensa-sheet th[data-col]").map(&:text)
  end

  def header_width(col)
    evaluate_script("document.querySelector(\".mensa-sheet th[data-col='#{col}']\").getBoundingClientRect().width")
  end

  def background(row, col)
    evaluate_script("getComputedStyle(document.querySelector(\".mensa-sheet td[data-row='#{row}'][data-col='#{col}']\")).backgroundColor")
  end

  def narrow_window
    window = page.driver.browser.manage.window
    @window_size = window.size
    window.resize_to(500, 700)
  end

  def header_left(label)
    page.evaluate_script("[...document.querySelectorAll('.mensa-sheet th[data-col]')].find((th) => th.textContent.includes('#{label}')).getBoundingClientRect().left")
  end

  def cell_left(row, col)
    page.evaluate_script("document.querySelector(\".mensa-sheet td[data-row='#{row}'][data-col='#{col}']\").getBoundingClientRect().left")
  end

  def cell(row, col)
    find(".mensa-sheet td[data-row='#{row}'][data-col='#{col}']")
  end

  def assert_cell(row, col, text)
    assert_selector ".mensa-sheet td[data-row='#{row}'][data-col='#{col}']", exact_text: text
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

  def input_value
    evaluate_script("document.querySelector('mensa-sheet input[type=hidden]').value")
  end
end
