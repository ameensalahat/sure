module ZakatHelper
  # Preview-gated, and only for users who turned zakat on. Reads the user's
  # already-loaded preferences, so it adds no query for anyone. Desktop-only,
  # like Portfolio: the mobile bar has no room left.
  def zakat_nav_item
    return nil unless Current.user && Zakat::Settings.new(Current.user).enabled?

    preview_gated_nav_item(
      {
        name: t("zakat.nav"),
        path: zakat_path,
        icon: "hand-heart",
        icon_custom: false,
        active: page_active?(zakat_path),
        desktop_only: true
      }
    )
  end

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
