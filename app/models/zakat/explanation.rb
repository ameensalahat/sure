module Zakat
  # Plain-language explanation of one breakdown row (Zakat::Calculator::Row):
  # what happens to it, why, the user's share, whether its value is old, and
  # the rule's source. For the check page and the real interface alike.
  class Explanation
    attr_reader :row

    def initialize(row)
      @row = row
    end

    def treatment
      I18n.t("zakat.explanation.treatments.#{line.treatment}")
    end

    def reason
      return nil unless line.reason

      I18n.t("zakat.explanation.reasons.#{line.reason}", default: line.reason.to_s.humanize)
    end

    def share
      return nil if row.percent >= 100

      I18n.t("zakat.explanation.share", percent: row.percent.to_s("F").delete_suffix(".0"))
    end

    def stale_value
      return nil unless row.stale_value

      I18n.t("zakat.explanation.stale_value", date: I18n.l(row.value_date, format: :long), days: Zakat::Config.stale_value_days)
    end

    def evidence
      line.evidence.presence && I18n.t("zakat.explanation.evidence", evidence: line.evidence)
    end

    def to_s
      [ treatment, reason, share, stale_value, evidence ].compact.join(" ")
    end

    private
      def line
        row.line
      end
  end
end
