module Zakat
  # A user's zakat settings, stored under users.preferences["zakat"].
  # Zakat is off until the user turns it on; nothing is written until #update!
  # or #answer!. Both raise ArgumentError for an invalid value and write nothing.
  #
  # Answers are per user, because intention belongs to each owner:
  #   "answers" => { "<question_key>" => { "<account_id>[:<security_id>]" => "<value>" } }
  class Settings
    NISAB_BASES = %w[gold_85g silver_595g lower_of_two].freeze
    METALS = %w[gold silver].freeze
    KEY = "zakat".freeze
    QUESTION_KEY_FORMAT = /\A[a-z][a-z0-9_]*\z/
    MAX_ANSWER_LENGTH = 500

    attr_reader :user

    def initialize(user)
      @user = user
    end

    def enabled? = stored["enabled"] == true
    def madhhab = stored["madhhab"].presence || Zakat::Madhhab.available.first
    def nisab_basis = stored["nisab_basis"].presence
    def version = stored["version"] || Zakat::Config.settings_version

    def zakat_date
      value = stored["zakat_date"]
      Date.iso8601(value) if value.present?
    rescue Date::Error
      nil
    end

    # Only an account the user owns can be marked as gold or silver.
    def metal_for(account)
      return nil unless account.owner_id == user.id

      stored.dig("accounts", account.id.to_s, "metal").presence
    end

    def answer_for(question_key, account:, security: nil)
      stored.dig("answers", question_key.to_s, answer_target(account, security))
    end

    # A blank value removes the answer. Only accounts in the user's family can
    # be answered for; who may answer for which account is the caller's check.
    def answer!(question_key, account:, value:, security: nil)
      question_key = question_key.to_s
      raise ArgumentError, "Invalid zakat question: #{question_key.inspect}" unless question_key.match?(QUESTION_KEY_FORMAT)
      raise ArgumentError, "Account is not in this family" unless account.family_id == user.family_id

      value = value.to_s.strip
      raise ArgumentError, "Zakat answer is too long" if value.length > MAX_ANSWER_LENGTH

      target = answer_target(account, security)
      user.with_locked_preferences do |prefs|
        current = prefs[KEY].is_a?(Hash) ? prefs[KEY] : {}
        answers = current["answers"].is_a?(Hash) ? current["answers"].deep_dup : {}
        by_target = answers[question_key].is_a?(Hash) ? answers[question_key] : {}

        value.empty? ? by_target.delete(target) : by_target[target] = value
        by_target.empty? ? answers.delete(question_key) : answers[question_key] = by_target

        prefs[KEY] = current.merge("answers" => answers, "version" => Zakat::Config.settings_version)
      end

      @stored = nil
      self
    end

    # What kind of asset an Other Asset account holds, as the user answered it.
    # A gold or silver mark from the settings page counts as that answer.
    # The kind set on the account wins (shared by all co-owners); then this
    # user's own answer; an unknown legacy subtype counts as "other".
    def other_asset_kind(account)
      subtype = account.subtype.to_s
      return subtype if OtherAsset::SUBTYPES.key?(subtype)

      answer_for(:other_asset_kind, account: account) || metal_for(account) || ("other" if subtype.present?)
    end

    # attrs: any of :enabled, :madhhab, :nisab_basis, :zakat_date and
    # :accounts ({ account_id => { metal: "gold" | "silver" | nil } }).
    # A blank metal unmarks that account; ids the user doesn't own are ignored.
    def update!(attrs)
      changes = normalize(attrs.to_h.stringify_keys)

      user.with_locked_preferences do |prefs|
        current = prefs[KEY].is_a?(Hash) ? prefs[KEY] : {}
        accounts = merge_accounts(current["accounts"], changes.delete("accounts"))
        prefs[KEY] = current.merge(changes).merge("accounts" => accounts, "version" => Zakat::Config.settings_version)
      end

      @stored = nil
      self
    end

    private
      def answer_target(account, security)
        security ? "#{account.id}:#{security.id}" : account.id.to_s
      end

      def stored
        @stored ||= begin
          value = user.preferences&.dig(KEY)
          value.is_a?(Hash) ? value : {}
        end
      end

      def normalize(attrs)
        unknown = attrs.keys - %w[enabled madhhab nisab_basis zakat_date accounts]
        raise ArgumentError, "Unknown zakat settings: #{unknown.join(', ')}" if unknown.any?

        attrs.each_with_object({}) do |(key, value), result|
          result[key] =
            case key
            when "enabled" then ActiveModel::Type::Boolean.new.cast(value) == true
            when "madhhab" then validate_inclusion(key, value, Zakat::Madhhab.available)
            when "nisab_basis" then value.blank? ? nil : validate_inclusion(key, value, NISAB_BASES)
            when "zakat_date" then normalize_date(value)
            when "accounts" then normalize_accounts(value)
            end
        end
      end

      def validate_inclusion(key, value, allowed)
        value = value.to_s
        raise ArgumentError, "Invalid zakat #{key}: #{value.inspect}" unless allowed.include?(value)

        value
      end

      def normalize_date(value)
        return nil if value.blank?
        return value.iso8601 if value.is_a?(Date)

        Date.iso8601(value.to_s).iso8601
      rescue Date::Error
        raise ArgumentError, "Invalid zakat zakat_date: #{value.inspect}"
      end

      def normalize_accounts(value)
        raise ArgumentError, "Invalid zakat accounts: #{value.inspect}" unless value.respond_to?(:to_h)

        owned_ids = user.family.accounts.where(owner_id: user.id).pluck(:id).map(&:to_s)

        value.to_h.each_with_object({}) do |(account_id, options), result|
          next unless owned_ids.include?(account_id.to_s)

          metal = options.to_h.stringify_keys["metal"]
          result[account_id.to_s] = metal.blank? ? nil : validate_inclusion("metal", metal, METALS)
        end
      end

      def merge_accounts(existing, changes)
        accounts = existing.is_a?(Hash) ? existing.deep_dup : {}

        (changes || {}).each do |account_id, metal|
          metal ? accounts[account_id] = { "metal" => metal } : accounts.delete(account_id)
        end

        accounts
      end
  end
end
