# frozen_string_literal: true

require "test_helper"

module Mensa
  class SheetTest < ActiveSupport::TestCase
    def columns
      Sheet.columns([
        {key: "question", label: "Question", type: :text, required: true},
        {key: "price", label: "Price", type: :number},
        {key: "kind", label: "Kind", type: :choice, options: [["a", "A"], ["b", "B"]]}
      ])
    end

    def base_columns
      [
        {"key" => "question", "label" => "Question", "type" => "text"},
        {"key" => "price", "label" => "Price", "type" => "number"},
        {"key" => "kind", "label" => "Kind", "type" => "choice"}
      ]
    end

    def json(columns: base_columns, rows: [])
      {"columns" => columns, "rows" => rows}
    end

    test "columns builds columns with string keys and symbol types" do
      question, _price, kind = columns
      assert_equal "question", question.key
      assert_equal :text, question.type
      assert question.required
      assert_equal :choice, kind.type
    end

    test "a frozen column says so in its hash" do
      assert_equal true, Sheet::Column.new(key: "q", frozen: true).to_h["frozen"]
      assert_equal false, Sheet::Column.new(key: "q").to_h["frozen"]
    end

    test "a column's hint and class are in its hash, left out when not given" do
      hash = Sheet::Column.new(key: "q", hint: "Asked first", class_name: "shouty").to_h
      assert_equal "Asked first", hash["hint"]
      assert_equal "shouty", hash["className"]

      plain = Sheet::Column.new(key: "q").to_h
      refute plain.key?("hint")
      refute plain.key?("className")
    end

    test "a column's hash gives the column back" do
      column = Sheet::Column.new(key: "q", label: "Q", type: :choice, required: true, readonly: true, extra: true,
        frozen: true, hint: "Asked first", class_name: "shouty", options: [["a", "A"]])
      again = Sheet.columns([column.to_h]).first

      assert_equal column.to_h, again.to_h
      assert_equal "shouty", again.class_name
    end

    test "frozen columns are a leading run" do
      columns = Sheet.columns([{key: "a", frozen: true}, {key: "b", frozen: true}, {key: "c"}, {key: "d", extra: true}])
      assert_equal [true, true, false, false], columns.map(&:frozen)

      error = assert_raises(ArgumentError) { Sheet.columns([{key: "a"}, {key: "b", frozen: true}]) }
      assert_equal "frozen columns come first", error.message
    end

    test "an extra column may be frozen" do
      assert_equal [true], Sheet.columns([{key: "a", extra: true, frozen: true}]).map(&:frozen)
    end

    test "to_h is JSON-ready with options as value and label" do
      assert_equal(
        {"key" => "kind", "label" => "Kind", "type" => "choice", "required" => false, "readonly" => false,
         "extra" => false, "frozen" => false, "options" => [{"value" => "a", "label" => "A"}, {"value" => "b", "label" => "B"}]},
        columns.last.to_h
      )
    end

    test "label defaults to the humanized key" do
      assert_equal "Price", Sheet::Column.new(key: "price").label
    end

    test "parse returns columns in the given order and rows as hashes" do
      data = Sheet.parse(
        json(rows: [{"question" => "Why?", "price" => 3, "id" => "r1"}]).to_json,
        columns: columns
      )
      assert_equal %w[question price kind], data.columns.map(&:key)
      assert_equal [{"id" => "r1", "question" => "Why?", "price" => 3}], data.rows
      assert_equal %w[id question price], data.rows.first.keys
    end

    test "parse accepts a hash and a moved column keeps the JSON order" do
      moved = json(columns: [
        {"key" => "price", "type" => "number"},
        {"key" => "question", "type" => "text"},
        {"key" => "kind", "type" => "choice"}
      ])
      assert_equal %w[price question kind], Sheet.parse(moved, columns: columns).columns.map(&:key)
    end

    test "parse takes a known column's label from the declaration" do
      data = Sheet.parse(json(columns: [
        {"key" => "question", "label" => "Other", "type" => "text"},
        {"key" => "price", "type" => "number"},
        {"key" => "kind", "type" => "choice"}
      ]), columns: columns)
      assert_equal "Question", data.columns.first.label
    end

    test "a missing known column is invalid" do
      assert_raises(Sheet::Invalid) do
        Sheet.parse(json(columns: [{"key" => "question", "type" => "text"}]), columns: columns)
      end
    end

    test "a known column with another type is invalid" do
      assert_raises(Sheet::Invalid) do
        Sheet.parse(json(columns: [
          {"key" => "question", "type" => "number"},
          {"key" => "price", "type" => "number"},
          {"key" => "kind", "type" => "choice"}
        ]), columns: columns)
      end
    end

    test "an extra column without extra_columns is invalid" do
      assert_raises(Sheet::Invalid) { Sheet.parse(with_extra("text"), columns: columns) }
    end

    test "an extra column is allowed with extra_columns and marked extra" do
      data = Sheet.parse(with_extra("text"), columns: columns, extra_columns: true)
      assert_equal "notes", data.columns.last.key
      assert_equal "Notes", data.columns.last.label
      assert data.columns.last.extra
      assert_equal :text, data.columns.last.type
    end

    test "an extra column of a type outside extra_types is invalid" do
      assert_raises(Sheet::Invalid) { Sheet.parse(with_extra("number"), columns: columns, extra_columns: true) }
      data = Sheet.parse(with_extra("number"), columns: columns, extra_columns: true, extra_types: %i[text number])
      assert_equal :number, data.columns.last.type
    end

    test "an extra column needs a key other than id" do
      ["", "id"].each do |key|
        extra = json(columns: base_columns + [{"key" => key, "type" => "text"}])
        assert_raises(Sheet::Invalid) { Sheet.parse(extra, columns: columns, extra_columns: true) }
      end
    end

    test "a row may use an extra column's key" do
      data = Sheet.parse(with_extra("text").merge("rows" => [{"id" => "r1", "notes" => "hi"}]),
        columns: columns, extra_columns: true)
      assert_equal "hi", data.rows.first["notes"]
    end

    test "options may be pairs, a hash or hashes" do
      expected = [{"value" => "a", "label" => "A"}]
      [[["a", "A"]], {"a" => "A"}, [{value: "a", label: "A"}], [{"value" => "a", "label" => "A"}]].each do |options|
        assert_equal expected, Sheet::Column.new(key: "k", type: :choice, options: options).to_h["options"]
      end
    end

    test "options of another shape raise" do
      [[["a"]], [{value: "a"}], "a"].each do |options|
        assert_raises(ArgumentError) { Sheet::Column.new(key: "k", type: :choice, options: options) }
      end
    end

    test "a plain option is its own value and label" do
      assert_equal [{"value" => "General", "label" => "General"}, {"value" => 2, "label" => "2"}],
        Sheet::Column.new(key: "k", type: :choice, options: ["General", 2]).to_h["options"]
    end

    test "parse takes columns as hashes too" do
      data = Sheet.parse(json, columns: [
        {key: "question", type: :text}, {key: "price", type: :number}, {key: "kind", type: :choice}
      ])
      assert_equal %w[question price kind], data.columns.map(&:key)
      assert_equal "Question", data.columns.first.label
    end

    test "an extra column's key is lower case letters, digits and underscores" do
      ["Notes", "_notes", "no tes", "notes!", "é"].each do |key|
        extra = json(columns: base_columns + [{"key" => key, "type" => "text"}])
        assert_raises(Sheet::Invalid, key) { Sheet.parse(extra, columns: columns, extra_columns: true) }
      end
      %w[notes kolom_4 2nd_column].each do |key|
        extra = json(columns: base_columns + [{"key" => key, "type" => "text"}])
        assert_equal key, Sheet.parse(extra, columns: columns, extra_columns: true).columns.last.key
      end
    end

    test "a declared extra column is kept, renamed and retyped within extra_types" do
      declared = columns + Sheet.columns([{key: "notes", label: "Notes", type: :text, extra: true}])

      kept = Sheet.parse(with_extra("text"), columns: declared, extra_columns: true)
      assert_equal "Notes", kept.columns.last.label
      assert kept.columns.last.extra

      renamed = json(columns: base_columns + [{"key" => "notes", "label" => "Remarks", "type" => "number", "extra" => true}])
      data = Sheet.parse(renamed, columns: declared, extra_columns: true, extra_types: %i[text number])
      assert_equal "Remarks", data.columns.last.label
      assert_equal :number, data.columns.last.type
      assert data.columns.last.extra
    end

    test "a declared extra column may be deleted" do
      declared = columns + Sheet.columns([{key: "notes", label: "Notes", type: :text, extra: true}])
      data = Sheet.parse(json, columns: declared, extra_columns: true)
      assert_equal %w[question price kind], data.columns.map(&:key)
    end

    test "a declared extra column still needs extra_columns and a type of extra_types" do
      declared = columns + Sheet.columns([{key: "notes", label: "Notes", type: :text, extra: true}])
      assert_raises(Sheet::Invalid) { Sheet.parse(with_extra("text"), columns: declared) }
      assert_raises(Sheet::Invalid) { Sheet.parse(with_extra("number"), columns: declared, extra_columns: true) }
    end

    test "the columns parse returned, given back, read the same JSON again" do
      first = Sheet.parse(with_extra("text").merge("rows" => [{"id" => "r1", "notes" => "hi"}]),
        columns: columns, extra_columns: true)
      again = Sheet.parse(with_extra("text").merge("rows" => [{"id" => "r1", "notes" => "hi"}]),
        columns: Sheet.columns(first.columns.map(&:to_h)), extra_columns: true)
      assert_equal %w[question price kind notes], again.columns.map(&:key)
      assert_equal "hi", again.rows.first["notes"]
    end

    test "a duplicate column key is invalid" do
      assert_raises(Sheet::Invalid) do
        Sheet.parse(json(columns: base_columns + [{"key" => "price", "type" => "number"}]), columns: columns)
      end
    end

    test "a row without an id is invalid" do
      assert_raises(Sheet::Invalid) { Sheet.parse(json(rows: [{"question" => "Why?"}]), columns: columns) }
    end

    test "a row key that is no column is invalid" do
      assert_raises(Sheet::Invalid) do
        Sheet.parse(json(rows: [{"id" => "r1", "nope" => "x"}]), columns: columns)
      end
    end

    test "malformed JSON is invalid" do
      assert_raises(Sheet::Invalid) { Sheet.parse("{nope", columns: columns) }
      assert_raises(Sheet::Invalid) { Sheet.parse("[]", columns: columns) }
    end

    test "values are kept as given" do
      data = Sheet.parse(json(rows: [{"id" => "r1", "price" => "abc"}]), columns: columns)
      assert_equal "abc", data.rows.first["price"]
    end

    test "an editor type is accepted as given" do
      custom = Sheet.columns([{key: "pick", type: :color}])
      data = Sheet.parse({"columns" => [{"key" => "pick", "type" => "color"}], "rows" => []}, columns: custom)
      assert_equal :color, data.columns.first.type
    end

    private

    def with_extra(type)
      json(columns: base_columns + [{"key" => "notes", "label" => "Notes", "type" => type, "extra" => true}])
    end

    test "parse without known columns reads every column as the user's" do
      json = {columns: [{key: "kolom_1", label: "Vraag", type: "text", extra: true}],
              rows: [{id: "r_1", kolom_1: "Wat kost het?"}]}.to_json
      data = Sheet.parse(json, columns: [], extra_columns: true)

      assert_equal ["kolom_1"], data.columns.map(&:key)
      assert data.columns.first.extra
      assert_equal "Wat kost het?", data.rows.first["kolom_1"]
    end

    def changes_json(columns: base_columns, **parts)
      {"columns" => columns, "changed" => {}, "added" => [], "removed" => [], "order" => nil}.merge(parts.stringify_keys)
    end

    test "parse_changes returns the parts of a valid document" do
      document = changes_json(
        changed: {"1" => {"id" => "1", "question" => "New", "price" => nil, "kind" => "a"}},
        added: [{"id" => "n1", "question" => "Added", "after" => "1"}, {"id" => "n2", "question" => "Top", "after" => nil}],
        removed: ["3"],
        order: ["2", "1"]
      )
      changes = Sheet.parse_changes(document, columns: columns)

      assert_equal %w[question price kind], changes.columns.map(&:key)
      assert_equal({"1" => {"id" => "1", "question" => "New", "price" => nil, "kind" => "a"}}, changes.changed)
      assert_equal [{"id" => "n1", "question" => "Added", "after" => "1"}, {"id" => "n2", "question" => "Top", "after" => nil}], changes.added
      assert_equal ["3"], changes.removed
      assert_equal %w[2 1], changes.order
    end

    test "parse_changes takes JSON, and missing parts are empty" do
      changes = Sheet.parse_changes({"columns" => base_columns}.to_json, columns: columns)
      assert_equal({}, changes.changed)
      assert_equal [], changes.added
      assert_equal [], changes.removed
      assert_nil changes.order
    end

    test "parse_changes checks the columns as parse does" do
      assert_raises(Sheet::Invalid) { Sheet.parse_changes(changes_json(columns: base_columns.first(2)), columns: columns) }
      extra = changes_json(columns: base_columns + [{"key" => "notes", "type" => "text"}])
      assert_raises(Sheet::Invalid) { Sheet.parse_changes(extra, columns: columns) }
      assert_equal "notes", Sheet.parse_changes(extra, columns: columns, extra_columns: true).columns.last.key
      assert_raises(Sheet::Invalid) { Sheet.parse_changes("{", columns: columns) }
      assert_raises(Sheet::Invalid) { Sheet.parse_changes([], columns: columns) }
    end

    test "parse_changes: an unknown key in a changed row is invalid" do
      document = changes_json(changed: {"1" => {"id" => "1", "bogus" => "x"}})
      assert_raises(Sheet::Invalid) { Sheet.parse_changes(document, columns: columns) }
    end

    test "parse_changes: changed is an object of rows" do
      [[], {"1" => "x"}, {"1" => {"question" => "no id"}}, {"1" => {"id" => "2", "question" => "x"}}].each do |changed|
        assert_raises(Sheet::Invalid, changed.inspect) { Sheet.parse_changes(changes_json(changed: changed), columns: columns) }
      end
    end

    test "parse_changes: an added row needs an id and an after key" do
      [[{"id" => "n1", "question" => "x"}], [{"question" => "x", "after" => nil}], ["x"], {}].each do |added|
        assert_raises(Sheet::Invalid, added.inspect) { Sheet.parse_changes(changes_json(added: added), columns: columns) }
      end
      assert_raises(Sheet::Invalid) do
        Sheet.parse_changes(changes_json(added: [{"id" => "n1", "after" => 1}]), columns: columns)
      end
    end

    test "parse_changes: removed is an array of strings" do
      [["1", 2], "1", {"1" => true}, [nil]].each do |removed|
        assert_raises(Sheet::Invalid, removed.inspect) { Sheet.parse_changes(changes_json(removed: removed), columns: columns) }
      end
    end

    test "parse_changes: order is null or an array of strings" do
      ["1", {}, [1], [nil]].each do |order|
        assert_raises(Sheet::Invalid, order.inspect) { Sheet.parse_changes(changes_json(order: order), columns: columns) }
      end
    end
  end
end
