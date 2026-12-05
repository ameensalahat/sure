require "test_helper"

class Zakat::CalculationStepsTest < ActiveSupport::TestCase
  test "the Hanafi steps: rate, nisab, hawl, the year breaking only at zero and debts deducted, each with its sources" do
    steps = Zakat::CalculationSteps.new(result).to_a

    assert_equal %i[rate nisab hawl hawl_drop debts], steps.map(&:key)
    assert_equal "Zakat is 2.5% of your net zakatable wealth.", steps.first.text
    assert_empty steps.first.sources
    assert_includes steps.second.text, Money.new(10_000, "USD").format
    assert_includes steps.second.text, I18n.t("zakat.show.bases.gold_85g")
    assert_equal %i[ibn_baz_5774 islamqa_370380], steps.second.sources.map(&:key)
    assert_includes steps.third.text, "354"
    assert_equal I18n.t("zakat.calculation_steps.hawl_drop.kept"), steps.fourth.text
    assert_equal I18n.t("zakat.calculation_steps.debts.deducted"), steps.fifth.text
    assert_equal %i[dar_alifta_15928], steps.fifth.sources.map(&:key)
  end

  test "zakat paid this year and interest each add a step; adding back cites nothing" do
    steps = Zakat::CalculationSteps.new(result(add_back: Money.new(300, "USD"), purify_total: Money.new(50, "USD"))).to_a

    add_back = steps.find { |step| step.key == :add_back }
    interest = steps.find { |step| step.key == :interest }
    assert_empty add_back.sources
    assert_includes add_back.text, "not a ruling"
    assert_equal %i[iifa_10], interest.sources.map(&:key)
  end

  test "no nisab step without a nisab" do
    steps = Zakat::CalculationSteps.new(result(nisab: nil, nisab_detail: nil)).to_a

    assert_not_includes steps.map(&:key), :nisab
  end

  private
    def result(**attrs)
      Zakat::Result.new(status: :due, madhhab: "hanafi", net: Money.new(40_000, "USD"), nisab: Money.new(10_000, "USD"),
        nisab_detail: { basis: "gold_85g" }, add_back: Money.new(0, "USD"), purify_total: Money.new(0, "USD"), **attrs)
    end
end
