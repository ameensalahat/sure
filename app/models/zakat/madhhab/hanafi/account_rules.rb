module Zakat
  module Madhhab
    class Hanafi
      # Which part of an account counts toward zakat under the Hanafi school.
      # RULES are matched top to bottom; the first match wins. Each rule lists
      # the lines it produces. Evidence cites the source or the zakat-rulings.md
      # section it rests on.
      class AccountRules
        # Locked until received: the owner cannot reach it before retirement.
        LOCKED_PENSION_SUBTYPES = %w[pension retirement epf super smsf workplace_pension_uk].freeze
        # Interest-bearing schemes and bonds: the capital is owned, the interest is not.
        INTEREST_SCHEME_SUBTYPES = %w[
          ppf nsc kvp scss pomis fd rd ssy
          g_sec sdl corporate_bond infrastructure_bond tax_free_bond
        ].freeze
        # US / UK / Canada / EU retirement plans: ruling open (zakat-rulings.md, items not calculated).
        RETIREMENT_PLAN_SUBTYPES = %w[
          401k roth_401k 403b 457b tsp ira roth_ira sep_ira simple_ira
          sipp lisa
          rrsp dpsp prpp lira rrif lif lrif prif rlif
          pillar_3a riester
        ].freeze
        # Custodial accounts that legally belong to a child: Sure has no ages.
        CHILD_SUBTYPES = %w[ugma utma].freeze
        # Deposits where conventional interest is removed and purified.
        DEPOSIT_SUBTYPES = [ "checking", "savings", "cd", "money_market", "" ].freeze

        RULES = [
          {
            account_type: "Depository", subtypes: %w[cash],
            lines: [ { treatment: :zakatable, amount: :balance } ],
            evidence: "Account types: Depository cash"
          },
          {
            account_type: "Depository", subtypes: %w[hsa],
            lines: [ { treatment: :needs_answer, question_key: :hsa_ruling } ],
            evidence: "Items not calculated: hsa"
          },
          {
            account_type: "Depository", subtypes: DEPOSIT_SUBTYPES, islamic: true,
            lines: [ { treatment: :zakatable, amount: :balance, reason: :islamic_institution } ],
            evidence: "Account types: Depository at an Islamic bank (profit included)"
          },
          {
            account_type: "Depository", subtypes: DEPOSIT_SUBTYPES, interest: true,
            lines: [
              { treatment: :zakatable, amount: :balance_less_interest },
              { treatment: :purify, amount: :outstanding_interest, part: :interest, reason: :conventional_interest }
            ],
            evidence: "IIFA 10 (10/2): interest is not owned and is given away in full"
          },
          {
            account_type: "Depository",
            lines: [ { treatment: :needs_answer, question_key: :bank_type } ],
            evidence: "Hard rule: no matching rule means needs_answer"
          },
          {
            account_type: "Investment", subtypes: %w[gold],
            lines: [ { treatment: :zakatable, amount: :balance } ],
            evidence: "Account types: Investment gold"
          },
          {
            account_type: "Investment", subtypes: LOCKED_PENSION_SUBTYPES,
            lines: [ { treatment: :exempt, reason: :locked_until_received } ],
            evidence: "IslamQA 252545: locked pension is not zakatable until received"
          },
          {
            account_type: "Investment", subtypes: %w[life_insurance],
            lines: [ { treatment: :exempt, reason: :haram_product } ],
            evidence: "IIFA 9 (9/2): conventional insurance is not permitted"
          },
          {
            account_type: "Investment", subtypes: INTEREST_SCHEME_SUBTYPES, interest: true,
            lines: [
              { treatment: :zakatable, amount: :balance_less_interest },
              { treatment: :purify, amount: :outstanding_interest, part: :interest, reason: :conventional_interest }
            ],
            evidence: "IIFA 10 (10/2); IIFA 62: capital is zakatable, interest is purified"
          },
          {
            account_type: "Investment", subtypes: %w[sgb],
            lines: [ { treatment: :needs_answer, question_key: :sgb_ruling } ],
            evidence: "Items not calculated: SGB"
          },
          {
            account_type: "Investment", subtypes: %w[hsa],
            lines: [ { treatment: :needs_answer, question_key: :hsa_ruling } ],
            evidence: "Items not calculated: hsa"
          },
          {
            account_type: "Investment", subtypes: RETIREMENT_PLAN_SUBTYPES,
            lines: [ { treatment: :needs_answer, question_key: :retirement_plan_ruling } ],
            evidence: "Items not calculated: US/UK/Canada/EU retirement plans"
          },
          {
            account_type: "Investment", subtypes: CHILD_SUBTYPES,
            lines: [ { treatment: :needs_answer, question_key: :child_wealth } ],
            evidence: "Items not calculated: child's wealth (Sure has no ages)"
          },
          {
            account_type: "Investment",
            lines: [
              { treatment: :zakatable, amount: :cash_balance, part: :cash },
              { treatment: :zakatable, amount: :precious_metal_holdings, part: :precious_metal_holdings },
              { treatment: :needs_answer, amount: :remaining_holdings, part: :remaining_holdings, question_key: :holding_intent }
            ],
            evidence: "Securities: cash and precious metal are zakatable; other holdings depend on intention"
          },
          {
            account_type: "Crypto",
            lines: [
              { treatment: :zakatable, amount: :cash_balance, part: :cash },
              { treatment: :needs_answer, amount: :remaining_holdings, part: :remaining_holdings, question_key: :crypto_ruling }
            ],
            evidence: "Account types: Crypto (ruling disputed)"
          },
          {
            account_type: "OtherAsset", metal_marked: true,
            lines: [ { treatment: :zakatable, amount: :balance } ],
            evidence: "IslamQA 221758: Hanafi count all gold and silver, worn or not"
          },
          {
            account_type: "OtherAsset",
            lines: [ { treatment: :needs_answer, question_key: :other_asset_kind } ],
            evidence: "Account types: OtherAsset (kind unknown)"
          },
          {
            account_type: "Property",
            lines: [ { treatment: :exempt, reason: :assumed_personal_use } ],
            evidence: "Bukhari 1464: no zakat on what is kept for personal use"
          },
          {
            account_type: "Vehicle",
            lines: [ { treatment: :exempt, reason: :assumed_personal_use } ],
            evidence: "Bukhari 1464: no zakat on what is kept for personal use"
          },
          {
            account_type: "CreditCard",
            lines: [ { treatment: :deductible, amount: :balance } ],
            evidence: "Debts: Hanafi deduct debts due from zakatable wealth"
          },
          {
            account_type: "OtherLiability",
            lines: [ { treatment: :deductible, amount: :balance } ],
            evidence: "Debts: Hanafi deduct debts due from zakatable wealth"
          },
          {
            account_type: "Loan",
            lines: [ { treatment: :needs_answer, question_key: :loan_deduction } ],
            evidence: "Items not calculated: loan deduction rule open"
          },
          {
            lines: [ { treatment: :needs_answer, question_key: :unknown_account_type } ],
            evidence: "Hard rule: no matching rule means needs_answer"
          }
        ].freeze

        PRECIOUS_METAL = "precious_metal".freeze

        attr_reader :settings, :valuation

        # valuation: values on the zakat date (Zakat::Valuation). Amounts are
        # never read from the account's current balance or holdings.
        def initialize(settings, valuation:)
          @settings = settings
          @valuation = valuation
        end

        def classify(account)
          rule = RULES.find { |candidate| matches?(candidate, account) }

          lines = begin
            rule[:lines].flat_map { |spec| build_lines(account, spec, rule[:evidence]) }
          rescue Money::ConversionError
            [ missing_interest_rate_line(account, rule[:evidence]) ]
          end
          # Being left out of reports is the more surprising fact, so it is
          # named first; the purify line still shows any interest found.
          if account.exclude_from_reports?
            lines = lines.map { |line| line.reason ? line : line.with(reason: :excluded_from_reports) }
          end
          rule[:interest] ? mark_interest_found(lines) : lines
        end

        # Filled in Phase 3: the user questions each rule depends on.
        def questions(_account) = []

        private
          def matches?(rule, account)
            return false if rule[:account_type] && rule[:account_type] != account.accountable_type
            return false if rule[:subtypes] && !rule[:subtypes].include?(account.subtype.to_s)
            return false if rule.key?(:metal_marked) && rule[:metal_marked] != Zakat::Settings::METALS.include?(settings.other_asset_kind(account))
            return false if rule.key?(:islamic) && rule[:islamic] != Zakat::IslamicInstitutions.islamic?(account)

            true
          end

          # Returns the line for this spec, plus a needs_answer line for each
          # holding that has no exchange rate into the account currency.
          # A line whose amount comes out as zero is left out.
          def build_lines(account, spec, evidence)
            amount, unconvertible = spec[:amount] ? amount_for(account, spec[:amount]) : [ nil, [] ]

            lines = []
            unless amount&.zero?
              lines << Zakat::Line.new(
                account: account,
                label: label_for(account, spec[:part]),
                treatment: spec[:treatment],
                amount: amount,
                reason: spec[:reason],
                question_key: spec[:question_key],
                evidence: evidence
              )
            end

            lines + unconvertible.map { |holding| missing_rate_line(account, holding, evidence) }
          end

          def amount_for(account, strategy)
            case strategy
            when :balance then [ valuation.balance(account), [] ]
            when :cash_balance then [ valuation.cash_balance(account), [] ]
            when :precious_metal_holdings then holdings_sum(account, precious_metal_holdings(account))
            when :remaining_holdings then remaining_holdings(account)
            when :outstanding_interest then [ outstanding_interest(account), [] ]
            when :balance_less_interest then [ balance_less_interest(account), [] ]
            end
          end

          def balance_less_interest(account)
            capital = valuation.balance(account) - outstanding_interest(account)
            capital.negative? ? Money.new(0, account.currency) : capital
          end

          # All interest received up to the zakat date and not yet given away.
          def outstanding_interest(account)
            @outstanding_interest ||= {}
            @outstanding_interest[account.id] ||= Zakat::InterestDetector.new(account)
              .outstanding_interest(as_of: valuation.as_of)
          end

          # The zakatable part says whether any interest was taken out of it.
          def mark_interest_found(lines)
            reason = lines.any? { |line| line.treatment == :purify } ? :interest_removed : :no_interest_detected
            lines.map { |line| line.treatment == :zakatable && line.reason.nil? ? line.with(reason: reason) : line }
          end

          # Interest in another currency with no exchange rate: the capital
          # cannot be separated from the interest, so nothing is counted.
          def missing_interest_rate_line(account, evidence)
            Zakat::Line.new(
              account: account,
              label: account.name,
              treatment: :needs_answer,
              amount: valuation.balance(account),
              reason: :missing_exchange_rate,
              question_key: :missing_exchange_rate,
              evidence: evidence
            )
          end

          # An account with no holdings records (e.g. a manually valued crypto
          # wallet) keeps its non-cash value in balance - cash_balance.
          def remaining_holdings(account)
            holdings = holdings_on_zakat_date(account)
            return [ valuation.balance(account) - valuation.cash_balance(account), [] ] if holdings.empty?

            holdings_sum(account, holdings - precious_metal_holdings(account))
          end

          def holdings_sum(account, holdings)
            total = Money.new(0, account.currency)
            unconvertible = []

            holdings.each do |holding|
              total += Money.new(holding.amount, holding.currency).exchange_to(account.currency, date: valuation.as_of)
            rescue Money::ConversionError
              unconvertible << holding
            end

            [ total, unconvertible ]
          end

          def precious_metal_holdings(account)
            holdings_on_zakat_date(account).select { |holding| holding.security&.asset_sub_class == PRECIOUS_METAL }
          end

          def holdings_on_zakat_date(account)
            @holdings ||= {}
            @holdings[account.id] ||= valuation.holdings(account).to_a
          end

          # Amount stays in the holding's own currency: there is no rate to
          # convert it, and this line is not counted.
          def missing_rate_line(account, holding, evidence)
            Zakat::Line.new(
              account: account,
              security: holding.security,
              label: holding.security&.name.presence || holding.security&.ticker || account.name,
              treatment: :needs_answer,
              amount: Money.new(holding.amount, holding.currency),
              reason: :missing_exchange_rate,
              question_key: :missing_exchange_rate,
              evidence: evidence
            )
          end

          def label_for(account, part)
            return account.name unless part

            I18n.t("zakat.line_parts.#{part}", name: account.name, default: "%{name} (#{part.to_s.humanize(capitalize: false)})")
          end
      end
    end
  end
end
