# A form with a sheet of questions. Create reads the sheet back with
# Mensa::Sheet.parse and shows what it read under the form again.
# ?extra=1 allows extra columns, ?readonly=1 adds a readonly column,
# ?types=1 columns of the other types, two of the app's editors (stars and
# slow, which the view registers) and one of an editor that isn't registered
# (image),
# A "fout" question and a negative price come back with errors.
# ?sortable=0 turns off moving and sorting rows and ?rows=10000 fills the sheet
# with that many rows, ?one_column=1 leaves only the question column, ?no_columns=1
# none (with ?extra=1, only the user's).
# ?url=1 loads the rows from sheet/rows.json (compact: [id, values…] and the
# errors) instead of having them in the page, ?fail=1 makes that a 500,
# ?wrong=N makes row N of ?rows=… a "fout" question (?wrong=all every row), and
# ?short=N sends row N one value short.
# ?changes=1 makes the sheet submit only what changed (every row has an id then),
# read back with Mensa::Sheet.parse_changes and shown as it was read.
# ?frozen=1 freezes the question column, ?frozen=2 the price column too.
# ?hint=1 gives the question column a hint (its header's title).
# ?filter_errors=1 starts the sheet showing only the rows with errors.
# Saved, the sheet is shown again with the columns and rows parse returned, so
# extra columns stay.
class SheetsController < ApplicationController
  EXTRA_TYPES = %i[text number date].freeze

  def show
    @rows = given_rows
  end

  # The rows as a sheet loads them from a URL: arrays in the columns' order
  # after the row's id, and the errors the rows have.
  def rows
    return head :internal_server_error if params[:fail].present?

    rows = given_rows
    render json: {
      rows: rows.map.with_index(1) do |row, number|
        values = [row["id"], *columns.map { |column| row[column[:key]] }]
        (number == params[:short].to_i) ? values[0...-1] : values
      end,
      errors: errors_for(rows)
    }
  end

  def create
    return create_changes if changes?

    data = Mensa::Sheet.parse(params.dig(:list, :sheet), columns: Mensa::Sheet.columns(columns),
      extra_columns: extra_columns?, extra_types: EXTRA_TYPES)
    @columns = data.columns
    @rows = data.rows
    @errors = errors_for(data.rows)
    @result = JSON.pretty_generate(
      columns: data.columns.map { |column| column.to_h.slice("key", "label", "type", "extra") },
      rows: data.rows
    )
    render :show
  rescue Mensa::Sheet::Invalid => e
    @rows = given_rows
    @errors = {}
    @result = "Invalid: #{e.message}"
    render :show
  end

  private

  def create_changes
    changes = Mensa::Sheet.parse_changes(params.dig(:list, :sheet), columns: Mensa::Sheet.columns(columns),
      extra_columns: extra_columns?, extra_types: EXTRA_TYPES)
    @columns = changes.columns
    @rows = given_rows
    @errors = {}
    @result = JSON.pretty_generate(changed: changes.changed, added: changes.added, removed: changes.removed, order: changes.order)
    render :show
  rescue Mensa::Sheet::Invalid => e
    @rows = given_rows
    @errors = {}
    @result = "Invalid: #{e.message}"
    render :show
  end

  def changes?
    params[:changes].present?
  end
  helper_method :changes?

  # An error for every row whose question is "fout", one for the row itself
  # when its price is negative.
  def errors_for(rows)
    rows.each_with_object({}) do |row, errors|
      messages = {}
      messages["question"] = "Question is wrong" if row["question"] == "fout"
      messages["_row"] = "Price is negative" if row["price"].is_a?(Numeric) && row["price"].negative?
      errors[row["id"]] = messages if messages.any?
    end
  end

  def columns
    return [] if params[:no_columns].present?
    question = {key: "question", label: "Question", type: :text, required: true, frozen: params[:frozen].to_i >= 1}
    question[:hint] = "Asked first" if params[:hint].present?
    return [question] if params[:one_column].present?

    columns = [
      question,
      {key: "price", label: "Price", type: :number, frozen: params[:frozen].to_i >= 2},
      {key: "due", label: "Due", type: :date}
    ]
    columns << {key: "code", label: "Code", type: :text, readonly: true} if params[:readonly].present?
    if params[:types].present?
      columns.push(
        {key: "notes", label: "Notes", type: :long_text},
        {key: "size", label: "Size", type: :choice, options: [["s", "Small"], ["m", "Medium"], ["l", "Large"]]},
        {key: "in_stock", label: "In stock", type: :boolean},
        {key: "rating", label: "Rating", type: :stars},
        {key: "photo", label: "Photo", type: :image},
        {key: "count", label: "Count", type: :slow}
      )
    end
    columns
  end
  helper_method :columns

  def extra_columns?
    params[:extra].present?
  end
  helper_method :extra_columns?

  def sortable?
    params[:sortable] != "0"
  end
  helper_method :sortable?

  # The third row has no id: the sheet gives it one (except with ?changes=1).
  def given_rows
    return [] if params[:no_columns].present?
    if params[:rows].present?
      return (1..params[:rows].to_i).map do |n|
        {"id" => n.to_s, "question" => ((params[:wrong] == "all" || n == params[:wrong].to_i) ? "fout" : "Question #{n}"), "price" => n}
      end
    end

    keys = ["id", *columns.map { |column| column[:key] }]
    [
      {"id" => "1", "question" => "What does it cost?", "price" => 12.5, "due" => "2026-12-31", "code" => "A1",
       "notes" => "Comes in a box\nWith a manual", "size" => "m", "in_stock" => true, "rating" => 4, "photo" => "box.png"},
      {"id" => "2", "question" => "Is it in stock?", "price" => 3, "code" => "B2", "in_stock" => false},
      {"id" => (changes? ? "3" : nil), "question" => "When does it ship?", "due" => "2027-01-15", "code" => "C3"}
    ].map { |row| row.slice(*keys).compact }
  end
end
