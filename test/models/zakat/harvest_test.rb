require "test_helper"

class Zakat::HarvestTest < ActiveSupport::TestCase
  setup do
    @rule = Zakat::Madhhab.for("hanafi").harvest_rule
  end

  test "land watered at no cost owes a tenth of the user's share" do
    harvest = build(harvest_kg: "2000", ownership_percent: "50", irrigation: "natural")

    assert harvest.valid?
    assert_equal BigDecimal("1000"), harvest.share_kg
    assert_equal BigDecimal("100"), harvest.due_kg
  end

  test "land watered at a cost owes half a tenth" do
    assert_equal BigDecimal("50"), build(harvest_kg: "1000", irrigation: "costly").due_kg
  end

  test "the Hanafi school sets no nisab, so a small harvest still owes zakat" do
    harvest = build(harvest_kg: "12.5", irrigation: "natural")

    assert_nil @rule.nisab_kg
    assert_not harvest.below_nisab?
    assert_equal BigDecimal("1.25"), harvest.due_kg
  end

  test "a madhhab with a nisab owes nothing below it" do
    rule = Zakat::Madhhab::HarvestRule.new(rates: { "natural" => BigDecimal("0.1") }, nisab_kg: BigDecimal(653), evidence: "test")
    harvest = Zakat::Harvest.new(rule: rule, harvest_kg: "600", irrigation: "natural")

    assert harvest.below_nisab?
    assert_equal 0, harvest.due_kg
  end

  test "rejects a missing or invalid harvest, share or watering" do
    assert_not build(harvest_kg: "0", irrigation: "natural").valid?
    assert_not build(harvest_kg: "-5", irrigation: "natural").valid?
    assert_not build(harvest_kg: "100", ownership_percent: "0", irrigation: "natural").valid?
    assert_not build(harvest_kg: "100", ownership_percent: "101", irrigation: "natural").valid?
    assert_not build(harvest_kg: "100", irrigation: "flood").valid?
    assert_not build(harvest_kg: "100").valid?
  end

  private
    def build(**attributes) = Zakat::Harvest.new(rule: @rule, **attributes)
end
