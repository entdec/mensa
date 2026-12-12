# frozen_string_literal: true

require "test_helper"

class SheetComponentTest < ViewComponent::TestCase
  COLUMNS = [
    {key: "question", label: "Question", type: :text, required: true},
    {key: "kind", label: "Kind", type: :choice, options: [["single", "One answer"], ["multi", "Several"]]},
    {key: "price", type: :number}
  ].freeze

  ROWS = [
    {"id" => 1, "question" => "Name?", "kind" => "single", "price" => "1,5"},
    {"question" => "Age?"}
  ].freeze

  def component(**options)
    Mensa::Sheet::Component.new(columns: COLUMNS, rows: ROWS, name: "list[sheet]", **options)
  end

  def config
    JSON.parse(page.find("script[data-mensa-sheet-target='config']", visible: :all).text(:all))
  end

  def input
    page.find("input[type=hidden][data-mensa-sheet-target='input']", visible: :all)
  end

  test "renders the element with its controller" do
    render_inline(component)
    assert_selector "mensa-sheet.mensa-sheet[data-controller='mensa-sheet']"
  end

  test "the input is named after the form builder's object and attribute" do
    builder = ActionView::Helpers::FormBuilder.new(:list, nil, vc_test_controller.view_context, {})
    render_inline(Mensa::Sheet::Component.new(form: builder, attribute: :sheet, columns: COLUMNS))
    assert_equal "list[sheet]", input[:name]
  end

  test "a label names the grid, through the config" do
    render_inline(component(label: "Questions"))
    assert_equal "Questions", config["label"]

    render_inline(component)
    assert_nil config["label"]
  end

  test "without a label the grid is named after the attribute" do
    builder = ActionView::Helpers::FormBuilder.new(:list, nil, vc_test_controller.view_context, {})
    render_inline(Mensa::Sheet::Component.new(form: builder, attribute: :price_list, columns: COLUMNS))
    assert_equal "Price list", config["label"]

    render_inline(Mensa::Sheet::Component.new(form: builder, attribute: :price_list, columns: COLUMNS, label: "Prices"))
    assert_equal "Prices", config["label"]
  end

  test "rows may be nil" do
    render_inline(Mensa::Sheet::Component.new(columns: COLUMNS, name: "x", rows: nil))
    assert_equal [], config["rows"]
  end

  test "an extra column can't be a choice" do
    error = assert_raises(ArgumentError) { component(extra_columns: true, extra_types: [:text, :choice]) }
    assert_match(/choice/, error.message)
    assert_nothing_raised { component(extra_columns: true, extra_types: [:text, :long_text, :number, :date, :boolean, :stars]) }
  end

  test "the input takes the given name" do
    render_inline(component)
    assert_equal "list[sheet]", input[:name]
  end

  test "the config holds the columns, rows and options" do
    render_inline(component(extra_columns: true, extra_types: [:text, :number], errors: {"1" => {"price" => "x"}}, sortable: false))
    assert_equal Mensa::Sheet.columns(COLUMNS).map(&:to_h), config["columns"]
    assert_equal "1", config["rows"][0]["id"]
    assert_equal "1,5", config["rows"][0]["price"]
    assert_not config["rows"][1].key?("id")
    assert_equal true, config["extraColumns"]
    assert_equal %w[text number], config["extraTypes"]
    assert_equal false, config["sortable"]
    assert_equal({"1" => {"price" => "x"}}, config["errors"])
    assert_equal "en", config["locale"]
    assert_equal "mensa:sheet:list[sheet]", config["storageKey"]
  end

  test "extra columns are off by default" do
    render_inline(component)
    assert_equal false, config["extraColumns"]
    assert_equal ["text"], config["extraTypes"]
    assert_equal true, config["sortable"]
  end

  test "the config has Dutch labels in Dutch" do
    I18n.with_locale(:nl) { render_inline(component) }
    assert_equal "nl", config["locale"]
    assert_equal "Kolom %{n}", config["i18n"]["column_label"]
    assert_equal "Rij hierboven invoegen", config["i18n"]["insert_above"]
    assert_equal "1 cel paste niet", config["i18n"]["not_fitted_one"]
    assert_equal "%{count} cellen pasten niet", config["i18n"]["not_fitted_other"]
    assert_equal "Klembord", config["i18n"]["clipboard"]
    assert_equal "Rijmenu", config["i18n"]["row_menu"]
    assert_equal "Kolommenu", config["i18n"]["column_menu"]
    assert_equal "Rij omhoog", config["i18n"]["move_up"]
    assert_equal "Rij omlaag", config["i18n"]["move_down"]
    assert_equal "Sleep om te verplaatsen", config["i18n"]["drag_row"]
  end

  test "the config has the English labels" do
    render_inline(component)
    assert_equal "Column %{n}", config["i18n"]["column_label"]
    assert_equal "1 cell didn't fit", config["i18n"]["not_fitted_one"]
    assert_equal "%{count} cells didn't fit", config["i18n"]["not_fitted_other"]
    assert_equal "Clipboard", config["i18n"]["clipboard"]
    assert_equal "Row menu", config["i18n"]["row_menu"]
    assert_equal "Column menu", config["i18n"]["column_menu"]
    assert_equal "Move row up", config["i18n"]["move_up"]
    assert_equal "Move row down", config["i18n"]["move_down"]
    assert_equal "Drag to move", config["i18n"]["drag_row"]
  end

  test "the input's value parses back to the same rows" do
    render_inline(Mensa::Sheet::Component.new(columns: COLUMNS, rows: [ROWS[0], ROWS[1].merge("id" => 2)], name: "x"))
    parsed = Mensa::Sheet.parse(input[:value], columns: Mensa::Sheet.columns(COLUMNS))
    assert_equal ["Name?", "Age?"], parsed.rows.map { |row| row["question"] }
    assert_equal "1,5", parsed.rows[0]["price"]
  end

  test "the height is a style on the element" do
    render_inline(component(height: "20rem"))
    assert_selector "mensa-sheet[style*='20rem']"
  end

  test "needs a form and an attribute, or a name" do
    error = assert_raises(ArgumentError) { Mensa::Sheet::Component.new(columns: COLUMNS) }
    assert_equal "sheet needs a form and an attribute, or name:", error.message
  end

  test "a row with a blank id is left without one" do
    render_inline(Mensa::Sheet::Component.new(columns: COLUMNS, name: "x", rows: [{"id" => nil, "question" => "a"}, {"id" => "", "question" => "b"}]))
    assert config["rows"].none? { |row| row.key?("id") }
  end

  test "a value closing the script tag round-trips" do
    value = "</script><b>\"x\""
    render_inline(Mensa::Sheet::Component.new(columns: COLUMNS, name: "x", rows: [{"id" => 1, "question" => value}]))
    assert_equal value, config["rows"][0]["question"]
    parsed = Mensa::Sheet.parse(input[:value], columns: Mensa::Sheet.columns(COLUMNS))
    assert_equal value, parsed.rows[0]["question"]
  end

  test "submit: :changes is in the config, the input holds a document without changes" do
    render_inline(component(submit: :changes, rows: [{"id" => 1, "question" => "Name?"}]))

    assert_equal "changes", config["submit"]
    value = JSON.parse(input[:value])
    assert_equal %w[question kind price], value["columns"].map { |column| column["key"] }
    assert_equal({}, value["changed"])
    assert_equal [], value["added"]
    assert_equal [], value["removed"]
    assert_nil value["order"]
  end

  test "a sheet submits all of itself by default" do
    render_inline(component)
    assert_equal "sheet", config["submit"]
    assert_equal %w[columns rows], JSON.parse(input[:value]).keys
  end

  test "an unknown submit raises" do
    error = assert_raises(ArgumentError) { component(submit: :everything) }
    assert_match(/submit/, error.message)
  end

  test "submit: :changes needs rows with ids" do
    error = assert_raises(ArgumentError) { component(submit: :changes) }
    assert_match(/id/, error.message)
    assert_nothing_raised { component(submit: :changes, rows: [{"id" => "1", "question" => "x"}]) }
    assert_nothing_raised { component(submit: :sheet) }
  end

  test "rows_url: puts the url in the config, with no rows, and the input's value empty" do
    render_inline(Mensa::Sheet::Component.new(columns: COLUMNS, name: "list[sheet]", rows_url: "/sheet/rows.json"))

    assert_equal "/sheet/rows.json", config["rowsUrl"]
    assert_equal [], config["rows"]
    assert_equal "", input[:value].to_s
  end

  test "without rows_url the config has none" do
    render_inline(component)
    assert_nil config["rowsUrl"]
  end

  test "rows_url: with rows: raises" do
    error = assert_raises(ArgumentError) { component(rows_url: "/rows.json") }
    assert_match(/rows_url/, error.message)
  end

  test "rows_url: with errors: raises, the errors come with the rows" do
    error = assert_raises(ArgumentError) do
      Mensa::Sheet::Component.new(columns: COLUMNS, name: "x", rows_url: "/rows.json", errors: {"1" => {"question" => "Wrong"}})
    end
    assert_match(/rows_url/, error.message)
    assert_nothing_raised { Mensa::Sheet::Component.new(columns: COLUMNS, name: "x", rows_url: "/rows.json", errors: {}) }
  end

  test "rows_url: with submit: :changes leaves the input empty too" do
    render_inline(Mensa::Sheet::Component.new(columns: COLUMNS, name: "x", rows_url: "/rows.json", submit: :changes))
    assert_equal "", input[:value].to_s
  end

  test "filter_errors: true is in the config, off by default" do
    render_inline(component)
    assert_equal false, config["filterErrors"]

    render_inline(component(filter_errors: true))
    assert_equal true, config["filterErrors"]
  end

  test "the config has the filters' labels" do
    render_inline(component)

    assert_equal "Filter…", config["i18n"]["filter"]
    assert_equal "Rows with errors", config["i18n"]["filter_errors"]
    assert_equal "Clear filters", config["i18n"]["clear_filters"]
    assert_equal "(Empty)", config["i18n"]["filter_empty"]
  end
end
