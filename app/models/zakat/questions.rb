module Zakat
  # The questions a user can answer for their accounts, taken from what the
  # madhhab's rules depend on. Answers are the user's own (Zakat::Settings).
  class Questions
    OPTIONS = {
      other_asset_kind: OtherAsset::SUBTYPES.keys,
      repayment_expected: %w[yes no],
      hold_to_sell: %w[yes no],
      metal_intent: %w[wear save sell],
      share_intent: %w[trading long_term]
    }.freeze
    # Free text kept for an Other Asset of kind "other".
    DESCRIPTION_KEY = :other_asset_other
    # Review order: the kind first, since its follow-ups depend on it.
    ORDER = %i[other_asset_kind other_asset_other hold_to_sell repayment_expected share_intent].freeze
    # Phase 3 answers for metals, read as the one gold-or-silver kind.
    LEGACY_KINDS = { "gold" => "gold_silver", "silver" => "gold_silver" }.freeze

    def self.key_for(value)
      (OPTIONS.keys + [ DESCRIPTION_KEY ]).find { |key| key.to_s == value.to_s }
    end

    def self.valid_answer?(key, value)
      return value.to_s.length <= Zakat::Settings::MAX_ANSWER_LENGTH if key == DESCRIPTION_KEY

      OPTIONS.fetch(key, []).include?(value.to_s)
    end

    def self.target(account, security = nil)
      [ account.id, security&.id ].compact.join(":")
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

    # Every question for accounts that existed on the zakat date, answered or not.
    def all
      @all ||= begin
        questions = accounts.select { |account| valuation.existed?(account) }.flat_map do |account|
          rule_set.questions(account, settings: settings, valuation: valuation).filter_map do |key, security|
            next if key == :other_asset_kind && kind_set_on_account?(account)

            build(key, account, security) if OPTIONS.key?(key) || key == DESCRIPTION_KEY
          end
        end
        questions = questions.uniq { |question| [ question.key, question.account.id, question.security&.id ] }
        # The kind question carries the description itself.
        kind_asked = questions.select { |question| question.key == :other_asset_kind }.map { |question| question.account.id }
        questions = questions.reject { |question| question.key == DESCRIPTION_KEY && kind_asked.include?(question.account.id) }
        questions.each_with_index.sort_by { |question, index| [ ORDER.index(question.key) || ORDER.size, index ] }.map(&:first)
      end
    end

    # Every question whose answer can change the result, prefilled with the
    # saved answer, or a suggestion when never answered.
    def review
      all.select { |question| question.key == DESCRIPTION_KEY || rule_set.relevant_question_keys.include?(question.key) }
    end

    def pending
      review.reject { |question| question.answered? || question.key == DESCRIPTION_KEY }
    end

    # Saves a whole review in one call:
    # { "<question_key>" => { "<account_id>[:<security_id>]" => "<value>" } }.
    # Only questions in the review are accepted; nothing is saved unless every
    # answer is valid. A blank value clears the answer.
    def save!(answers)
      writes = answers.to_h.flat_map do |key, by_target|
        key = self.class.key_for(key) or raise ArgumentError, "unknown question"
        raise ArgumentError, "invalid answers" unless by_target.respond_to?(:to_h)

        by_target.to_h.map do |target, value|
          question = answerable(key, target.to_s) or raise ArgumentError, "unknown question"
          value = value.to_s.strip
          raise ArgumentError, "invalid answer" unless value.empty? || self.class.valid_answer?(key, value)

          [ key, question, value ]
        end
      end

      User.transaction do
        writes.each do |key, question, value|
          settings.answer!(key, account: question.account, security: question.security, value: value)
          write_subtype(question.account, value) if key == :other_asset_kind && value.present?
        end
      end
      @all = nil
      true
    end

    private
      def settings
        @settings ||= Zakat::Settings.new(user)
      end

      # The same date Zakat::Calculator values the accounts on: the current due date, not the
      # first one in the settings, so the review asks about the accounts the result counts.
      def valuation
        due_date = Zakat::DueDates.new(anchor: settings.zakat_date).current
        @valuation ||= Zakat::Valuation.new(as_of: due_date || Date.current, accounts: accounts)
      end

      def rule_set
        @rule_set ||= Zakat::Madhhab.for(settings.madhhab)
      end

      def kind_set_on_account?(account)
        OtherAsset::SUBTYPES.key?(account.subtype.to_s)
      end

      # The description is answered beside the kind question, or on its own.
      def answerable(key, target)
        lookup = key == DESCRIPTION_KEY ? [ :other_asset_kind, DESCRIPTION_KEY ] : [ key ]
        review.find { |question| lookup.include?(question.key) && self.class.target(question.account, question.security) == target }
      end

      # The kind is also stored on the account when the user may edit it, so
      # Sure's form shows it and co-owners share it.
      def write_subtype(account, value)
        return unless AccountPolicy.new(user, account).permits?(:write)

        account.accountable.update!(subtype: value)
      end

      def build(key, account, security)
        answer = answer_for(key, account, security)
        Zakat::Question.new(
          key: key,
          account: account,
          security: security,
          options: OPTIONS.fetch(key, []).map { |value| { value: value, label_key: "zakat.answers.questions.#{key}.options.#{value}" } },
          answer: answer,
          note: (settings.answer_for(DESCRIPTION_KEY, account: account) if key == :other_asset_kind),
          suggested: (suggestion(key, account) if answer.nil?)
        )
      end

      def answer_for(key, account, security)
        return settings.answer_for(key, account: account) if key == DESCRIPTION_KEY

        if key == :other_asset_kind
          kind = settings.other_asset_kind(account)
          return LEGACY_KINDS.fetch(kind, kind)
        end

        settings.answer_for(key, account: account, security: security)
      end

      # Homes, cars and work equipment are usually kept for use.
      def suggestion(key, account)
        return unless key == :hold_to_sell
        return "no" if account.accountable_type.in?(%w[Property Vehicle])

        "no" if settings.other_asset_kind(account) == "work_equipment"
      end
  end
end
