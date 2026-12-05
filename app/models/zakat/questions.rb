module Zakat
  # The questions a user can answer for their accounts, taken from what the
  # madhhab's rules depend on. Answers are the user's own (Zakat::Settings).
  class Questions
    OPTIONS = {
      other_asset_kind: %w[receivable cheque deposit trade_goods gold silver belongings work_equipment store_credit other],
      repayment_expected: %w[yes no],
      hold_to_sell: %w[yes no],
      metal_intent: %w[wear save sell],
      share_intent: %w[trading long_term]
    }.freeze
    # Free text kept beside an Other Asset answered "other".
    DESCRIPTION_KEY = :other_asset_description

    def self.key_for(value)
      OPTIONS.keys.find { |key| key.to_s == value.to_s }
    end

    def self.valid_answer?(key, value)
      OPTIONS.fetch(key, []).include?(value.to_s)
    end

    attr_reader :user, :family, :accounts

    # accounts: the ones the user owns or co-owns (Zakat::Ownership#accounts).
    def initialize(user:, family:, accounts:, settings: nil, valuation: nil)
      @user = user
      @family = family
      @accounts = accounts.to_a
      @settings = settings
      @valuation = valuation
    end

    def all
      @all ||= accounts.flat_map do |account|
        rule_set.questions(account, settings: settings, valuation: valuation).filter_map do |key, security|
          build(key, account, security) if OPTIONS.key?(key)
        end
      end.uniq { |question| [ question.key, question.account.id, question.security&.id ] }
    end

    def pending
      all.reject(&:answered?)
    end

    # Every question whose answer can change the result, answered or not,
    # prefilled with the saved answer (or a suggestion). Built in zakat-r4.
    def review
      all.select { |question| rule_set.relevant_question_keys.include?(question.key) }
    end

    # Saves a whole review in one call:
    # { "<question_key>" => { "<account_id>[:<security_id>]" => "<value>" } }.
    def save!(answers)
      raise NotImplementedError, "built in zakat-r4"
    end

    private
      def settings
        @settings ||= Zakat::Settings.new(user)
      end

      def valuation
        @valuation ||= Zakat::Valuation.new(as_of: settings.zakat_date || Date.current, accounts: accounts)
      end

      def rule_set
        @rule_set ||= Zakat::Madhhab.for(settings.madhhab)
      end

      def build(key, account, security)
        Zakat::Question.new(
          key: key,
          account: account,
          security: security,
          options: OPTIONS.fetch(key).map { |value| { value: value, label_key: "zakat.answers.questions.#{key}.options.#{value}" } },
          answer: answer_for(key, account, security),
          note: (settings.answer_for(DESCRIPTION_KEY, account: account) if key == :other_asset_kind)
        )
      end

      def answer_for(key, account, security)
        return settings.other_asset_kind(account) if key == :other_asset_kind

        settings.answer_for(key, account: account, security: security)
      end
  end
end
