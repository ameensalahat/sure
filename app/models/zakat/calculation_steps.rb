module Zakat
  # The steps behind a result's figures, for "Why this amount?" on the zakat
  # page: one sentence each and the sources behind it (config/zakat/sources.yml).
  # Adding back zakat already paid is a calculation step, not a ruling, so it
  # cites nothing.
  class CalculationSteps
    Step = Data.define(:key, :text, :sources)

    attr_reader :result

    def initialize(result)
      @result = result
    end

    def to_a
      [
        step(:rate, percent: (Zakat::Config.rate * 100).to_s("F").delete_suffix(".0")),
        nisab_step,
        step(:hawl, days: Zakat::Config.lunar_year_days),
        step(:hawl_drop, variant: rule_set.hawl_breaks_below_nisab? ? :breaks : :kept),
        step(:debts, variant: rule_set.deduct_debts? ? :deducted : :not_deducted),
        (step(:add_back) if result.add_back&.positive?),
        (step(:interest) if result.purify_total&.positive?)
      ].compact
    end

    private
      def rule_set
        @rule_set ||= Zakat::Madhhab.for(result.madhhab)
      end

      def nisab_step
        return nil unless result.nisab && result.nisab_detail

        basis = I18n.t("zakat.show.bases.#{result.nisab_detail[:basis]}", default: result.nisab_detail[:basis].to_s)
        step(:nisab, basis: basis, amount: result.nisab.format)
      end

      def step(key, variant: nil, **values)
        text_key = [ "zakat.calculation_steps", key, variant ].compact.join(".")
        Step.new(key: key, text: I18n.t(text_key, **values), sources: Zakat::Sources.for_step(key))
      end
  end
end
