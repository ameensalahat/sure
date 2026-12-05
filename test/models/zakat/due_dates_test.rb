require "test_helper"

class Zakat::DueDatesTest < ActiveSupport::TestCase
  setup do
    @anchor = Date.new(2024, 1, 10)
    @year = Zakat::Config.lunar_year_days
  end

  test "a date still ahead is the current one" do
    assert_equal @anchor, dates(today: @anchor - 5).current
  end

  test "on and after the due date the latest past due date is current, until the next one arrives" do
    assert_equal @anchor, dates(today: @anchor).current
    assert_equal @anchor, dates(today: @anchor + @year - 1).current
    assert_equal @anchor + @year, dates(today: @anchor + @year).current
    assert_equal @anchor + 3 * @year, dates(today: @anchor + 3 * @year + 10).current
  end

  test "the following due date is one lunar year later; no anchor gives none" do
    assert_equal @anchor + @year, dates(today: @anchor).following(@anchor)
    assert_nil Zakat::DueDates.new(anchor: nil).current
  end

  private
    def dates(today:)
      Zakat::DueDates.new(anchor: @anchor, today: today)
    end
end
