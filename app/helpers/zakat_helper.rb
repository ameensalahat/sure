module ZakatHelper
  def zakat_money(money)
    money ? money.format : t("zakat.shared.none")
  end

  def zakat_value(value)
    value.presence&.to_s || t("zakat.shared.none")
  end

  # Sum of the converted amounts of one treatment, as the result counts them.
  def zakat_total(result, treatment, currency)
    result.lines
      .select { |row| row.line.treatment == treatment && row.converted_amount }
      .sum(Money.new(0, currency)) { |row| row.converted_amount }
  end
end
