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

  def result
    JSON.parse(find("#result").text)
  end
end
