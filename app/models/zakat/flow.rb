# Sankey data for the zakat page, in the shape the sankey-chart controller
# reads: account types -> gross assets -> what each line counts as -> net
# eligible wealth and debts. Built from the result's own rows and totals, so
# every node adds up to the figures the calculator used. nil when there is
# nothing to draw (no totals yet, or no asset lines).
class Zakat::Flow
  OUTCOME_COLORS = {
    zakatable: "var(--color-success)",
    exempt: "var(--color-gray-500)",
    purify: "var(--color-gray-400)",
    needs_answer: "var(--color-gray-400)"
  }.freeze
  DEBT_COLOR = "var(--color-destructive)".freeze

  def initialize(result)
    @result = result
  end

  def as_json(*)
    return nil if @result.net.nil?

    rows = @result.lines.select { |row| row.line.treatment != :deductible && row.converted_amount&.positive? }
    return nil if rows.empty?

    @nodes, @links = [], []
    @gross_total = amount(rows)
    gross = add_node("zakat_gross", I18n.t("zakat.flow.gross"), @gross_total, OUTCOME_COLORS[:zakatable])

    rows.group_by { |row| row.line.account.accountable_class }.each do |klass, group|
      value = amount(group)
      index = add_node("zakat_type_#{klass.name.underscore}", klass.display_name, value, klass.color)
      add_link(index, gross, value)
    end

    outcomes = rows.group_by { |row| row.line.treatment }
    zakatable = nil
    OUTCOME_COLORS.each_key do |treatment|
      next unless outcomes[treatment]

      value = amount(outcomes[treatment])
      index = add_node("zakat_#{treatment}", I18n.t("zakat.flow.outcomes.#{treatment}"), value, OUTCOME_COLORS[treatment])
      add_link(gross, index, value)
      zakatable = [ index, value ] if treatment == :zakatable
    end

    add_net(*zakatable) if zakatable
    { nodes: @nodes, links: @links, currency_symbol: Money::Currency.new(@result.net.currency).symbol }
  end

  private
    # Zakatable wealth plus zakat already paid this hawl, less debts. Debts
    # never take the net below zero, as in the calculator's result.
    def add_net(zakatable_index, zakatable_value)
      add_back = @result.add_back&.amount.to_d
      deductible = @result.deductible_total&.amount.to_d
      debts = [ deductible, zakatable_value + add_back ].min
      net_value = zakatable_value + add_back - debts

      net = add_node("zakat_net", I18n.t("zakat.flow.net"), net_value, OUTCOME_COLORS[:zakatable]) if net_value.positive?
      debt = add_node("zakat_debts", I18n.t("zakat.flow.debts"), debts, DEBT_COLOR) if debts.positive?

      from_zakatable_to_debts = [ debts, zakatable_value ].min
      add_link(zakatable_index, debt, from_zakatable_to_debts) if debt && from_zakatable_to_debts.positive?
      add_link(zakatable_index, net, zakatable_value - from_zakatable_to_debts) if net && zakatable_value > from_zakatable_to_debts

      return unless add_back.positive?

      paid = add_node("zakat_add_back", I18n.t("zakat.flow.add_back"), add_back, OUTCOME_COLORS[:zakatable])
      from_add_back_to_debts = debts - from_zakatable_to_debts
      add_link(paid, debt, from_add_back_to_debts) if debt && from_add_back_to_debts.positive?
      add_link(paid, net, add_back - from_add_back_to_debts) if net && add_back > from_add_back_to_debts
    end

    def amount(rows)
      rows.sum { |row| row.converted_amount.amount.to_d }
    end

    def add_node(id, name, value, color)
      @nodes << { id: id, name: name, value: value.to_f.round(2), percentage: percentage(value), color: color }
      @nodes.size - 1
    end

    def add_link(source, target, value)
      @links << { source: source, target: target, value: value.to_f.round(2), percentage: percentage(value), color: @nodes[source][:color] }
    end

    def percentage(value)
      @gross_total.zero? ? 0 : (value / @gross_total * 100).to_f.round(1)
    end
end
