require "test_helper"

class Zakat::FlowTest < ActiveSupport::TestCase
  setup do
    @cash = accounts(:depository)
    @house = accounts(:property)
    @card = accounts(:credit_card)
  end

  test "account types flow into gross, then into what counts, then into net and debts" do
    result = result_with(
      [ row(@cash, :zakatable, 30_000), row(@house, :exempt, 400_000), row(@card, :deductible, 3_000) ],
      add_back: 500, deductible: 3_000, net: 27_500
    )

    flow = Zakat::Flow.new(result).as_json
    nodes = flow[:nodes].index_by { |node| node[:id] }

    assert_equal 430_000, nodes["zakat_gross"][:value]
    assert_equal 30_000, nodes["zakat_type_depository"][:value]
    assert_equal 400_000, nodes["zakat_type_property"][:value]
    assert_equal 30_000, nodes["zakat_zakatable"][:value]
    assert_equal 400_000, nodes["zakat_exempt"][:value]
    assert_equal 27_500, nodes["zakat_net"][:value]
    assert_equal 3_000, nodes["zakat_debts"][:value]
    assert_equal 500, nodes["zakat_add_back"][:value]

    into_net = flow[:links].select { |link| flow[:nodes][link[:target]][:id] == "zakat_net" }.sum { |link| link[:value] }
    assert_equal 27_500, into_net
  end

  test "debts larger than zakatable wealth leave no net node" do
    result = result_with([ row(@cash, :zakatable, 1_000), row(@card, :deductible, 5_000) ], deductible: 5_000, net: -4_000)

    ids = Zakat::Flow.new(result).as_json[:nodes].map { |node| node[:id] }

    assert_includes ids, "zakat_debts"
    assert_not_includes ids, "zakat_net"
  end

  test "nothing to draw without totals" do
    assert_nil Zakat::Flow.new(Zakat::Result.new(status: :needs_ownership, lines: [ row(@cash, :zakatable, 1_000) ])).as_json
  end

  private
    def row(account, treatment, amount)
      line = Zakat::Line.new(account: account, label: account.name, treatment: treatment,
        amount: Money.new(amount, "USD"), reason: nil, question_key: nil, evidence: "test")
      Zakat::Calculator::Row.new(line: line, converted_amount: Money.new(amount, "USD"), percent: BigDecimal(100), value_date: nil, stale_value: false)
    end

    def result_with(rows, net:, add_back: 0, deductible: 0)
      Zakat::Result.new(status: :due, lines: rows, net: Money.new(net, "USD"),
        add_back: Money.new(add_back, "USD"), deductible_total: Money.new(deductible, "USD"))
    end
end
