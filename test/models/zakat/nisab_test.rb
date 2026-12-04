require "test_helper"

class Zakat::NisabTest < ActiveSupport::TestCase
  setup do
    ExchangeRate.stubs(:provider).returns(nil)
    @date = Date.new(2026, 6, 1)
  end

  test "gold basis prices 85 grams of gold" do
    rate!("XAU", "9331.05")

    nisab = Zakat::Nisab.new(basis: "gold_85g", currency: "ILS", date: @date)

    assert_equal Money.new(300, "ILS"), nisab.gold_per_gram
    assert_equal Money.new(25_500, "ILS"), nisab.threshold
    assert_equal :rates, nisab.source
  end

  test "silver basis prices 595 grams of silver" do
    rate!("XAG", "108.86225")

    nisab = Zakat::Nisab.new(basis: "silver_595g", currency: "ILS", date: @date)

    assert_equal Money.new(BigDecimal("3.5"), "ILS"), nisab.silver_per_gram
    assert_equal Money.new(BigDecimal("2082.5"), "ILS"), nisab.threshold
  end

  test "lower of two picks the smaller threshold" do
    rate!("XAU", "9331.05")
    rate!("XAG", "108.86225")

    nisab = Zakat::Nisab.new(basis: "lower_of_two", currency: "ILS", date: @date)

    assert_equal Money.new(BigDecimal("2082.5"), "ILS"), nisab.threshold
    assert_equal Money.new(300, "ILS"), nisab.detail[:gold_per_gram]
    assert_equal Money.new(BigDecimal("3.5"), "ILS"), nisab.detail[:silver_per_gram]
  end

  test "lower of two needs both prices" do
    rate!("XAU", "9331.05")

    nisab = Zakat::Nisab.new(basis: "lower_of_two", currency: "ILS", date: @date)

    assert_nil nisab.threshold
    assert_equal :missing, nisab.source
  end

  test "missing gold rate is missing, never zero" do
    nisab = Zakat::Nisab.new(basis: "gold_85g", currency: "ILS", date: @date)

    assert_nil nisab.gold_per_gram
    assert_nil nisab.threshold
    assert_equal :missing, nisab.source
  end

  test "detail only prices the metals the basis uses" do
    rate!("XAU", "9331.05")

    detail = Zakat::Nisab.new(basis: "gold_85g", currency: "ILS", date: @date).detail

    assert_equal "gold_85g", detail[:basis]
    assert_equal Money.new(300, "ILS"), detail[:gold_per_gram]
    assert_nil detail[:silver_per_gram]
    assert_equal :rates, detail[:source]
  end

  private
    def rate!(metal, rate)
      ExchangeRate.create!(from_currency: metal, to_currency: "ILS", rate: BigDecimal(rate), date: @date)
    end
end
