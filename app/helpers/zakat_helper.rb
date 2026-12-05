module ZakatHelper
  # Preview-gated, and only for users who set their religion to Islam; the page
  # itself asks them to turn zakat on. Reads the user's already-loaded
  # preferences, so it adds no query. Desktop-only, like Portfolio: the mobile
  # bar has no room left.
  def zakat_nav_item
    return nil unless Current.user&.religion_islam?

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

  ZAKAT_STATUS_STYLES = {
    due: { tone: :info, icon: "circle-dollar-sign" },
    paid: { tone: :success, icon: "circle-check" },
    not_due: { tone: :neutral, icon: "hourglass" },
    missing_prices: { tone: :warning, icon: "triangle-alert" },
    missing_settings: { tone: :warning, icon: "circle-dashed" },
    needs_ownership: { tone: :warning, icon: "pie-chart" },
    waiting_for_owner: { tone: :neutral, icon: "hourglass" }
  }.freeze

  # :paid once recorded payments cover the zakat due; the result's status
  # otherwise.
  def zakat_status_key(result)
    return :paid if result.status == :due && result.zakat_due&.positive? && result.remaining&.zero?

    result.status
  end

  def zakat_status_pill(result)
    key = zakat_status_key(result)
    style = ZAKAT_STATUS_STYLES.fetch(key, ZAKAT_STATUS_STYLES[:not_due])
    render DS::Pill.new(label: t("zakat.show.pills.#{key}"), tone: style[:tone], icon: style[:icon], marker: false, size: :md)
  end

  ZAKAT_TREATMENT_TONES = { zakatable: :success, exempt: :neutral, deductible: :destructive, needs_answer: :warning, purify: :violet }.freeze

  def zakat_treatment_pill(treatment)
    render DS::Pill.new(label: t("zakat.show.treatments.#{treatment}", default: treatment.to_s),
      tone: ZAKAT_TREATMENT_TONES.fetch(treatment, :neutral), marker: false)
  end

  # Share of paid toward due, 0..100.
  def zakat_paid_percent(result)
    return 0 unless result.zakat_due&.positive? && result.already_paid

    [ (result.already_paid.amount / result.zakat_due.amount * 100).round, 100 ].min.to_i
  end

  # Where a date falls between from and to, as a CSS percentage.
  def zakat_timeline_position(date, from, to)
    span = (to - from).to_f
    return "0%" unless span.positive?

    "#{((date - from) / span * 100).clamp(0, 100).round(2)}%"
  end

  # A Sure account type a suggestion points to, e.g. "Checking" or "Vehicle".
  def zakat_destination_name(destination)
    type = Accountable::TYPES.include?(destination[:account_type]) ? destination[:account_type].constantize : nil
    return destination[:account_type] unless type

    subtypes = type.const_defined?(:SUBTYPES, false) ? type::SUBTYPES : {}
    subtypes.dig(destination[:subtype], :long) || type.singular_display_name
  end

  def zakat_kg(amount)
    number_with_precision(amount, precision: 3, strip_insignificant_zeros: true, delimiter: ",")
  end
end
